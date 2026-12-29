import Cocoa
import Carbon.HIToolbox
import OSLog

@main
final class AikiTabApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let toggle = NSMenuItem(title: "Autocomplete", action: #selector(switchMode), keyEquivalent: "")
    private let info = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private let overlay = GhostOverlay()
    private let reader = DispatchQueue(label: "AikiTab.caret")
    private var tap: CFMachPort?
    private var generation = 0
    private var pending: DispatchWorkItem?
    private var request: URLSessionDataTask?
    private var shown: (Cursor, String)?
    private var enabled = true
    private var checking = false
    private var modelUnavailable = false
    private var warmup: URLSessionDataTask?
    private var lastModelUse = Date.distantPast

    private let modelMenu = NSMenu(title: "Model")
    private var model = UserDefaults.standard.string(forKey: "selectedLocalModel") ?? CompletionEngine.defaultModel
    private var models: [String] = []
    private var chromeObserver: AXObserver?
    private var ignoreChromeEditsUntil: TimeInterval = 0
    private let log = Logger(subsystem: "local.aikitab.desktop", category: "Chrome")
    private var front: pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0 }

    static func main() {
        let app = NSApplication.shared
        let delegate = AikiTabApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(withTitle: "Model", action: nil, keyEquivalent: "").submenu = modelMenu
        menu.delegate = self
        reloadModels()
        menu.addItem(info)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit AikiTab", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(activateEditor),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        refresh()
        log.debug("Accessibility enabled: \(AXIsProcessTrusted(), privacy: .public)")
        if !AXIsProcessTrusted() {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.verify() }
    }

    @objc private func activateEditor() {
        cancel()
        stopChromeObserver()
        scheduleCaretCheck()
        guard enabled, tap != nil, let app = NSWorkspace.shared.frontmostApplication,
              let url = app.bundleURL, Cursor.usesWebEditor(app.bundleIdentifier) || FileManager.default.fileExists(atPath:
                url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
        else { return }
        let pid = app.processIdentifier
        if app.bundleIdentifier == "com.google.Chrome" { watchChrome(pid) }
        reader.async {
            let target = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(target, 0.2)
            if app.bundleIdentifier == "com.google.Chrome" {
                AXUIElementSetAttributeValue(target, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
            AXUIElementSetAttributeValue(target, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
    }

    private func stopChromeObserver() {
        if let chromeObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(chromeObserver), .commonModes)
            self.chromeObserver = nil
        }
    }

    private func watchChrome(_ pid: pid_t) {
        var observer: AXObserver?
        guard AXObserverCreate(pid, { _, field, _, ref in
            guard let ref else { return }
            let owner = Unmanaged<AikiTabApp>.fromOpaque(ref).takeUnretainedValue()
            owner.chromeEdited(field)
        }, &observer) == .success, let observer else { return }
        guard AXObserverAddNotification(observer, AXUIElementCreateApplication(pid),
            kAXValueChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success else { return }
        log.debug("Watching Chrome edits")
        chromeObserver = observer
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }

    private func chromeEdited(_ field: AXUIElement) {
        guard enabled, tap != nil, chromeObserver != nil,
              ProcessInfo.processInfo.systemUptime >= ignoreChromeEditsUntil else { return }
        let token = generation
        reader.async {
            guard Cursor.isComposer(field) else { return }
            DispatchQueue.main.async {
                guard self.generation == token, self.chromeObserver != nil else { return }
                self.cancel()
                self.log.debug("Chrome composer edited")
                self.scheduleSuggestion(changed: field)
            }
        }
    }

    func menuWillOpen(_ menu: NSMenu) { reloadModels() }

    private func warmIfNeeded() {
        guard enabled, tap != nil, models.contains(model),
              Date().timeIntervalSince(lastModelUse) >= 600 else { return }
        lastModelUse = Date()
        warmup = URLSession.shared.dataTask(with: CompletionEngine.warmupRequest(model))
        warmup?.resume()
    }

    private func reloadModels() {
        CompletionEngine.installed { [weak self] names in
            guard let self else { return }
            self.models = names
            self.warmIfNeeded()
            self.populateModels()
        }
    }

    private func populateModels() {
        modelMenu.removeAllItems()
        for name in models {
            let item = modelMenu.addItem(withTitle: name, action: #selector(selectModel(_:)), keyEquivalent: "")
            item.target = self
            item.state = name == model ? .on : .off
        }
        if models.isEmpty {
            modelMenu.addItem(withTitle: "No local models available", action: nil, keyEquivalent: "")
        }
    }

    @objc private func selectModel(_ item: NSMenuItem) {
        guard models.contains(item.title), model != item.title else { return }
        cancel()
        warmup?.cancel()
        lastModelUse = .distantPast
        model = item.title
        warmIfNeeded()
        UserDefaults.standard.set(model, forKey: "selectedLocalModel")
        modelUnavailable = false
        populateModels()
        scheduleCaretCheck()
    }

    @objc private func switchMode() {
        enabled.toggle()
        cancel()
        refresh()
    }

    private func refresh() {
        toggle.state = enabled ? .on : .off
        if !enabled || !AXIsProcessTrusted() {
            stopChromeObserver()
            if let tap {
                warmup?.cancel()
                lastModelUse = .distantPast
                CFMachPortInvalidate(tap); self.tap = nil; cancel()
            }
            status.button?.title = enabled ? "AikiTab !" : "AikiTab ○"
            info.title = enabled ? "Allow Accessibility in System Settings" : "Off"
            return
        }
        guard tap == nil else { return }
        let types: [CGEventType] = [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .leftMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, ref in
                let owner = Unmanaged<AikiTabApp>.fromOpaque(ref!).takeUnretainedValue()
                return owner.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            status.button?.title = "AikiTab !"
            info.title = "Keyboard access unavailable"
            return
        }
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        status.button?.title = "AikiTab"
        info.title = "Ready"
        warmIfNeeded()
        activateEditor()
    }

    private func updateCaret(_ eligible: Bool) {
        guard enabled, tap != nil else { return }
        let title = modelUnavailable ? "AikiTab !" : (eligible ? "AikiTab" : "AikiTab ~")
        if status.button?.title != title { status.button?.title = title }
        info.title = modelUnavailable ? "Check Ollama and \(model)"
            : (eligible ? "Ready" : "No eligible caret at line end")
    }

    // Navigation updates the indicator without requesting a completion.
    private func scheduleCaretCheck() {
        guard enabled, tap != nil else { return }
        let token = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == token else { return }
            let pid = self.front
            guard pid > 0 else { self.updateCaret(false); return }
            self.read(pid, token) { cursor in
                if cursor != nil { self.warmIfNeeded() }
                self.updateCaret(cursor != nil)
            }
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func cancel() {
        generation &+= 1
        pending?.cancel()
        pending = nil
        request?.cancel()
        request = nil
        if shown != nil { overlay.hide(); shown = nil }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            cancel()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard event.getIntegerValueField(.eventSourceUserData) != 0x41494B49 else { return false }
        let previous = shown
        cancel()
        guard type == .keyDown, enabled, event.flags.intersection([.maskCommand,.maskControl,.maskAlternate]).isEmpty else {
            scheduleCaretCheck()
            return false
        }
        let key = Int(event.getIntegerValueField(.keyboardEventKeycode))
        if key == kVK_Escape {
            if previous?.0.composer == true { ignoreChromeEditsUntil = ProcessInfo.processInfo.systemUptime + 0.35 }
            return previous != nil
        }
        if key == kVK_Tab {
            guard !event.flags.contains(.maskShift), let (cursor, text) = previous, front == cursor.pid else {
                scheduleCaretCheck()
                return false
            }
            let token = generation
            read(cursor.pid, token, retryMissing: cursor.composer) { current in
                guard cursor.matches(current, accepting: true) else { self.updateCaret(current != nil); return }
                if cursor.composer { self.ignoreChromeEditsUntil = ProcessInfo.processInfo.systemUptime + 0.5 }
                if !cursor.composer && (text.contains("\n") || text.contains("\t")) {
                    // Preserve native editors' existing block insertion.
                    if !cursor.replaceSelection(text) { self.info.title = "Editor declined text insertion" }
                } else {
                    self.insert(text, pid: cursor.pid)
                }
            }
            return true
        }
        guard key < 48 || key == kVK_Space || key == kVK_Delete || key == kVK_Return else {
            scheduleCaretCheck()
            return false
        }
        ignoreChromeEditsUntil = 0
        scheduleSuggestion()
        return false
    }

    private func scheduleSuggestion(changed: AXUIElement? = nil) {
        let token = generation
        let work = DispatchWorkItem { [weak self] in self?.suggest(token, changed: changed) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10, execute: work)
    }

    private func read(_ pid: pid_t, _ token: Int, retryMissing: Bool = false, _ done: @escaping (Cursor?) -> Void) {
        reader.async {
            let value = Cursor.read(pid: pid)
            DispatchQueue.main.async {
                guard self.generation == token else { return }
                if retryMissing, value == nil, self.front == pid {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        guard self.generation == token, self.front == pid else { return }
                        self.read(pid, token, done)
                    }
                    return
                }
                done(self.front == pid ? value : nil)
            }
        }
    }

    private func suggest(_ token: Int, changed: AXUIElement?, retry: Bool = true) {
        guard generation == token, front > 0 else { return }
        read(front, token) { cursor in
            guard let cursor else {
                if retry, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.google.Chrome" {
                    DispatchQueue.main.asyncAfter(deadline: .now()+0.12) {
                        self.suggest(token, changed: changed, retry: false)
                    }
                } else { self.updateCaret(false) }
                return
            }
            self.updateCaret(true)
            if let changed, !cursor.composer || !CFEqual(changed, cursor.element) { return }
            if cursor.composer { self.log.debug("Composer caret located") }
            guard self.model == CompletionEngine.defaultModel || self.models.contains(self.model) else {
                self.modelUnavailable = true
                self.updateCaret(true)
                self.reloadModels()
                return
            }
            if cursor.aceSize != nil { self.log.debug("Ace caret located") }
            self.lastModelUse = Date()
            self.request = CompletionEngine.complete(cursor.before, cursor.after, model: self.model) { text in
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.modelUnavailable = text == nil
                    self.updateCaret(true)
                    guard let text, !text.isEmpty else { return }
                    self.reader.async {
                        let metrics = cursor.metrics()
                        let latest = Cursor.read(pid: cursor.pid)
                        DispatchQueue.main.async {
                            guard token == self.generation, self.front == cursor.pid, cursor.matches(latest),
                                  let visible = self.overlay.show(text, at: cursor.rect, metrics: metrics) else { return }
                            self.shown = (cursor, visible)
                            if cursor.aceSize != nil { self.log.debug("Ace suggestion visible") }
                            else if cursor.composer { self.log.debug("Composer suggestion visible") }
                        }
                    }
                }
            }
        }
    }

    private func verify() {
        guard let (cursor, _) = shown, !checking else { return }
        checking = true
        let token = generation
        reader.async {
            let same = cursor.matches(Cursor.read(pid: cursor.pid))
            DispatchQueue.main.async {
                self.checking = false
                if token == self.generation && (!same || self.front != cursor.pid) { self.cancel(); self.scheduleCaretCheck() }
            }
        }
    }

    private func insert(_ text: String, pid: pid_t) {
        guard front == pid, let source = CGEventSource(stateID: .privateState) else { return }
        for part in TextKeys.parts(text) {
            guard front == pid else { return }
            for down in [true, false] {
                guard let event = TextKeys.event(part, source: source, down: down) else { return }
                event.postToPid(pid)
            }
        }
    }
}
