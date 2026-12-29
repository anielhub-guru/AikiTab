import Cocoa

@main
struct Smoke {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 580, height: 180),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let field = NSTextView(frame: window.contentView!.bounds)
        field.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        field.string = "def average(numbers):\n    if not numbers:\n        return 0\n    return "
        window.contentView?.addSubview(field)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
        app.activate(ignoringOtherApps: true)
        let overlay = GhostOverlay()
        DispatchQueue.main.asyncAfter(deadline: .now()+0.6) {
            let cursor = Cursor.read(pid: getpid())
            print("Caret", cursor?.rect.debugDescription ?? "unavailable")
            let begin = Date()
            _ = CompletionEngine.complete(field.string, "") { response in
                DispatchQueue.main.async {
                    print("Elapsed ms", Int(-begin.timeIntervalSinceNow*1000), "completion", response ?? "unavailable")
                    if let cursor, let response {
                        print("Overlay", overlay.show(response, at: cursor.rect, metrics: cursor.metrics()) != nil)
                        field.setSelectedRange(NSRange(location: 0, length: 1))
                        print("Selection excluded", Cursor.read(pid: getpid()) == nil)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now()+1) { app.terminate(nil) }
                }
            }
        }
        app.run()
    }
}
