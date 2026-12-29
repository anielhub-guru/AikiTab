import Cocoa

@main
final class Setup: NSObject, NSApplicationDelegate {
    private let target: URL = {
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        let shared = URL(fileURLWithPath: "/Applications")
        if FileManager.default.fileExists(atPath: home.appendingPathComponent("AikiTab.app").path) { return home }
        return FileManager.default.isWritableFile(atPath: shared.path) ? shared : home
    }()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 174),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let label = NSTextField(wrappingLabelWithString: "Checking your Mac…")

    static func main() {
        let app = NSApplication.shared
        let delegate = Setup()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "Install AikiTab"
        let heading = NSTextField(labelWithString: "Setting up AikiTab")
        heading.font = .systemFont(ofSize: 22, weight: .semibold)
        heading.frame = NSRect(x: 26, y: 112, width: 405, height: 35)
        label.frame = NSRect(x: 26, y: 48, width: 405, height: 54)
        let progress = NSProgressIndicator(frame: NSRect(x: 28, y: 24, width: 404, height: 14))
        progress.startAnimation(nil)
        for view in [heading, label, progress] { window.contentView?.addSubview(view) }
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [Bundle.main.resourceURL!.appendingPathComponent("setup.sh").path, self.target.path]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            var last = "Could not start setup."
            do {
                try process.run()
                while true {
                    let data = pipe.fileHandleForReading.availableData
                    if data.isEmpty { break }
                    if let line = String(decoding: data, as: UTF8.self).split(separator: "\n").last {
                        let message = String(line)
                        last = message
                        DispatchQueue.main.async { self.label.stringValue = message }
                    }
                }
                process.waitUntilExit()
                let error = process.terminationStatus == 0 ? nil : last
                DispatchQueue.main.async { self.finish(error) }
            } catch { DispatchQueue.main.async { self.finish(error.localizedDescription) } }
        }
    }

    func finish(_ error: String?) {
        window.orderOut(nil)
        if let error {
            let alert = NSAlert()
            alert.messageText = "AikiTab setup stopped"
            alert.informativeText = error
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let old = NSRunningApplication.runningApplications(withBundleIdentifier: "local.aikitab.desktop")
        old.forEach { _ = $0.terminate() }
        launch(old, attempts: 30)
    }

    func launch(_ old: [NSRunningApplication], attempts: Int) {
        if old.contains(where: { !$0.isTerminated }) {
            guard attempts > 0 else { finish("Quit AikiTab and reopen the installer."); return }
            DispatchQueue.main.asyncAfter(deadline: .now()+0.2) { self.launch(old, attempts: attempts-1) }
            return
        }
        let url = target.appendingPathComponent("AikiTab.app")
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, error in
            DispatchQueue.main.async {
                if let error { self.finish(error.localizedDescription); return }
                let alert = NSAlert()
                alert.messageText = "AikiTab is installed"
                alert.informativeText = "Look for AikiTab in your menu bar. If prompted, allow AikiTab under System Settings → Privacy & Security → Accessibility. AikiTab uses nearby text to generate suggestions locally."
                alert.addButton(withTitle: "Done")
                alert.addButton(withTitle: "Open Accessibility")
                if alert.runModal() == .alertSecondButtonReturn {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                NSApp.terminate(nil)
            }
        }
    }
}
