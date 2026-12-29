import Cocoa

final class GhostOverlay {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private final class Ink: NSView {
        var lines: [(NSAttributedString, CGPoint)] = []
        override var isFlipped: Bool { true }
        override func draw(_ dirtyRect: NSRect) {
            for (line, origin) in lines { line.draw(at: origin) }
        }
    }
    private let ink = Ink()
    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = ink
    }

    func hide() { panel.orderOut(nil) }

    // Layout stays in Accessibility coordinates until the final screen conversion.
    func show(_ text: String, at rect: CGRect, metrics: Cursor.Metrics) -> String? {
        guard let top = NSScreen.screens.first?.frame.maxY,
              let screen = NSScreen.screens.map({ screen in
                  let f = screen.visibleFrame
                  return CGRect(x: f.minX, y: top-f.maxY, width: f.width, height: f.height)
              }).first(where: { $0.contains(CGPoint(x: rect.minX, y: rect.midY)) }) else { return nil }
        let field = (metrics.field ?? screen).intersection(screen)
        let left = max(field.minX, min(rect.minX, metrics.lineStart ?? (metrics.field == nil ? rect.minX : field.minX+5)))
        let right = field.maxX - 4
        let height = rect.height
        let size = min(height, max(7, metrics.size ?? height * 0.76))
        let font = metrics.name.flatMap { NSFont(name: $0, size: size) }
            ?? (metrics.name?.contains("Mono") == true ? .monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size))
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(white: 0.52, alpha: 0.88)]
        let canWrap = metrics.multiline && metrics.field != nil
        let limit = canWrap ? min(6, max(1, Int((field.maxY-rect.minY+1)/height))) : 1
        var row = 0, accepted = ""
        var lines: [(NSAttributedString, CGPoint)] = []
        let display = metrics.replace ? text : text.replacingOccurrences(of: "\t", with: "    ")
        let parts = display.components(separatedBy: "\n")
        outer: for (index, part) in parts.enumerated() {
            if index > 0 {
                guard metrics.replace || metrics.typeLines, row+1 < limit else { break }
                accepted += "\n"
                row += 1
            }
            let string = NSAttributedString(string: part, attributes: attrs)
            let typesetter = CTTypesetterCreateWithAttributedString(string)
            var offset = 0
            while offset < string.length {
                guard row < limit, lines.count < 5 else { break outer }
                let x = row == 0 ? rect.minX : left
                let width = right - x
                if width < size {
                    if row == 0 { row += 1; continue }
                    break outer
                }
                let count = CTTypesetterSuggestLineBreak(typesetter, offset, Double(width))
                guard count > 0 else { break outer }
                let fragment = string.attributedSubstring(from: NSRange(location: offset, length: count))
                let bounds = fragment.size()
                if row == 0, count < string.length, fragment.string.last?.isWhitespace == false,
                   canWrap, limit > 1, x > left + size {
                    row += 1
                    continue
                }
                guard bounds.width <= width+1 else { break outer }
                lines.append((fragment, CGPoint(x: x-left, y: CGFloat(row)*height+(height-bounds.height)/2)))
                accepted += fragment.string
                offset += count
                if offset < string.length { row += 1 }
            }
        }
        while accepted.last?.isWhitespace == true { accepted.removeLast() }
        guard !accepted.isEmpty, right > left else { return nil }
        let frame = CGRect(x: left, y: top-rect.minY-height*CGFloat(limit),
                           width: right-left, height: height*CGFloat(limit))
        panel.setFrame(frame, display: false)
        ink.lines = lines
        ink.needsDisplay = true
        panel.orderFrontRegardless()
        return accepted
    }
}
