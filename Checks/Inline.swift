import Cocoa

@main
struct Inline {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 465, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let field = NSTextView(frame: window.contentView!.bounds)
        field.font = .monospacedSystemFont(ofSize: 16, weight: .regular)
        let prefix = "def average(numbers):"
        field.string = prefix
        window.contentView?.addSubview(field)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(field)
        field.setSelectedRange(NSRange(location: prefix.utf16.count, length: 0))
        app.activate(ignoringOtherApps: true)
        let overlay = GhostOverlay()
        DispatchQueue.main.asyncAfter(deadline: .now()+0.5) {
            guard let cursor = Cursor.read(pid: getpid()) else { print("Missing caret"); app.terminate(nil); return }
            let m = cursor.metrics()
            print("Metrics", m, "caret", cursor.rect)
            let block = "\n    if not numbers:\n        return 0\n    return sum(numbers) / len(numbers)"
            let shown = overlay.show(block, at: cursor.rect, metrics: m)
            print("Block visible", shown == block)
            if let panel = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible }),
               let ink = panel.contentView, let bitmap = ink.bitmapImageRepForCachingDisplay(in: ink.bounds) {
                ink.cacheDisplay(in: ink.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "inline.png"))
            }
            DispatchQueue.main.asyncAfter(deadline: .now()+0.5) {
                overlay.hide()
                print("Exact insertion", shown == block && cursor.replaceSelection(block) && field.string == prefix+block)
                let many = "one\ntwo\nthree\nfour\nfive\nsix"
                print("Five lines", overlay.show(many, at: cursor.rect, metrics: m) == "one\ntwo\nthree\nfour\nfive")
                let prose = "This sentence continues to the right margin and then wraps naturally onto another line."
                print("Wrap", overlay.show(prose, at: cursor.rect, metrics: m) == prose)
                var limited = m
                limited.multiline = false
                print("Single line", overlay.show(many, at: cursor.rect, metrics: limited) == "one")
                print("Normalisation", CompletionEngine.clean("a\r\n\tb\n") == "a\n\tb")
                print("Controls excluded", CompletionEngine.clean("a\u{001B}b").isEmpty)
                field.string = prefix + "\n"
                field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
                let next = Cursor.read(pid: getpid())
                print("New line aligned", next?.rect.minY == cursor.rect.maxY)
                app.terminate(nil)
            }
        }
        app.run()
    }
}
