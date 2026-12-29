import Cocoa

struct Cursor {
    let element: AXUIElement
    let pid: pid_t
    let offset: Int
    let rect: CGRect
    let before: String
    let after: String
    var composer = false
    var aceSize: CGFloat?

    struct Metrics {
        var field: CGRect?
        var lineStart: CGFloat?
        var name: String?
        var size: CGFloat?
        var multiline = false
        var replace = false
        var typeLines = false
    }

    // Only measure the field when a suggestion is ready, off the event-tap thread.
    func metrics() -> Metrics {
        func read(_ key: String, _ range: CFRange? = nil) -> CFTypeRef? {
            var result: CFTypeRef?
            if var range, let param = AXValueCreate(.cfRange, &range) {
                AXUIElementCopyParameterizedAttributeValue(element, key as CFString, param, &result)
            } else {
                AXUIElementCopyAttributeValue(element, key as CFString, &result)
            }
            return result
        }
        var m = Metrics()
        if let aceSize {
            m.name = "Menlo"
            m.size = aceSize
            return m
        }
        var origin = CGPoint.zero, size = CGSize.zero
        if let a = read("AXPosition"), let b = read("AXSize"),
           CFGetTypeID(a) == AXValueGetTypeID(), CFGetTypeID(b) == AXValueGetTypeID(),
           AXValueGetValue(a as! AXValue, .cgPoint, &origin),
           AXValueGetValue(b as! AXValue, .cgSize, &size) {
            let frame = CGRect(origin: origin, size: size)
            if frame.insetBy(dx: -2, dy: -2).contains(CGPoint(x: rect.minX, y: rect.midY)) { m.field = frame }
        }
        let length = before.utf16.count
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: { $0.isNewline }).last ?? ""
        let count = line.utf16.count
        var start = CGRect.zero
        if count == 0 { m.lineStart = rect.minX }
        else if (count < length || length == offset),
                let value = read("AXBoundsForRange", CFRange(location: offset-count, length: 1)),
                CFGetTypeID(value) == AXValueGetTypeID(),
                AXValueGetValue(value as! AXValue, .cgRect, &start),
                start.height > 0, start.minX <= rect.minX { m.lineStart = start.minX }
        if let sample = read("AXAttributedStringForRange", CFRange(location: offset-1, length: 1)) as? NSAttributedString,
           sample.length > 0, let font = sample.attribute(NSAttributedString.Key("AXFont"), at: 0, effectiveRange: nil) as? NSDictionary {
            m.name = font["AXFontName"] as? String
            m.size = (font["AXFontSize"] as? NSNumber).map { CGFloat($0.doubleValue) }
        }
        m.multiline = read("AXRole") as? String == "AXTextArea" && after.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var writable = DarwinBoolean(false)
        m.replace = !composer && AXUIElementIsAttributeSettable(element, "AXSelectedText" as CFString, &writable) == .success && writable.boolValue
        m.typeLines = composer && m.multiline
        return m
    }

    func replaceSelection(_ text: String) -> Bool {
        AXUIElementSetAttributeValue(element, "AXSelectedText" as CFString, text as CFString) == .success
    }

    func matches(_ other: Cursor?, accepting: Bool = false) -> Bool {
        guard let other, pid == other.pid, CFEqual(element, other.element),
              offset == other.offset, before == other.before, after == other.after,
              composer == other.composer else { return false }
        guard composer else { return rect == other.rect }
        // Chrome can reflow the same insertion point after the preview appears.
        return accepting || (abs(rect.minX-other.rect.minX) <= 2 && abs(rect.midY-other.rect.midY) <= 2)
    }

    static func usesWebEditor(_ id: String?) -> Bool {
        id == "com.google.Chrome" || id == "com.openai.codex"
    }

    static func webText(_ value: String, at pos: Int) -> (String, String)? {
        let text = value as NSString
        guard pos > 0, pos <= text.length else { return nil }
        let start = max(0, pos - 512)
        let before = text.substring(with: NSRange(location: start, length: pos-start))
        let after = text.substring(with: NSRange(location: pos, length: min(128, text.length-pos)))
        guard !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              after.prefix(while: { !$0.isNewline }).allSatisfy({ $0.isWhitespace }) else { return nil }
        return (before, after)
    }

    static func read(pid: pid_t) -> Cursor? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        func attribute(_ key: String, of target: AXUIElement) -> CFTypeRef? {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(target, key as CFString, &value)
            return value
        }
        guard let focus = attribute("AXFocusedUIElement", of: app),
              CFGetTypeID(focus) == AXUIElementGetTypeID() else { return nil }
        let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        let web = usesWebEditor(bundle)
        var field = focus as! AXUIElement
        if web {
            guard attribute("AXSubrole", of: field) as? String != "AXSecureTextField",
                  attribute("AXProtectedContent", of: field) as? Bool != true else { return nil }
            if let editor = attribute("AXEditableAncestor", of: field),
               CFGetTypeID(editor) == AXUIElementGetTypeID() {
                field = editor as! AXUIElement
            }
        }
        AXUIElementSetMessagingTimeout(field, 0.12)
        guard let role = attribute("AXRole", of: field) as? String,
              ["AXTextArea", "AXTextField", "AXComboBox"].contains(role),
              attribute("AXSubrole", of: field) as? String != "AXSecureTextField",
              attribute("AXProtectedContent", of: field) as? Bool != true,
              attribute("AXEnabled", of: field) as? Bool != false else { return nil }
        var selectionRange: CFRange?
        if let selection = attribute("AXSelectedTextRange", of: field),
           CFGetTypeID(selection) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(selection as! AXValue, .cfRange, &range) {
                guard range.length == 0 else { return nil }
                selectionRange = range
            }
        }
        let composer = bundle == "com.google.Chrome" && isComposer(field)
        if composer, role == "AXTextArea", let pos = selectionRange?.location, pos > 0,
           let frameValue = attribute("AXFrame", of: field), CFGetTypeID(frameValue) == AXValueGetTypeID() {
            var frame = CGRect.zero
            if AXValueGetValue(frameValue as! AXValue, .cgRect, &frame), frame.height <= 4, frame.width <= 5,
               let value = attribute("AXValue", of: field) as? String, pos <= value.utf16.count,
               let (prefix, suffix) = chromeText((value as NSString).substring(to: pos), (value as NSString).substring(from: pos)) {
                let classes = attribute("AXDOMClassList", of: field) as? [String] ?? []
                let label = attribute("AXDescription", of: field) as? String ?? ""
                if classes.contains("ace_text-input") || label.hasPrefix("Cursor at row") {
                    var size: CGFloat = 16
                    var sample = CFRange(location: pos-1, length: 1)
                    var result: CFTypeRef?
                    if let param = AXValueCreate(.cfRange, &sample),
                       AXUIElementCopyParameterizedAttributeValue(field, "AXAttributedStringForRange" as CFString, param, &result) == .success,
                       let run = result as? NSAttributedString, run.length > 0,
                       let font = run.attribute(NSAttributedString.Key("AXFont"), at: 0, effectiveRange: nil) as? NSDictionary,
                       let points = font["AXFontSize"] as? NSNumber, (9...40).contains(points.intValue) {
                        size = CGFloat(points.doubleValue)
                    }
                    if let anchor = aceCaret(frame: frame, fontSize: size) {
                        return Cursor(element: field, pid: pid, offset: pos, rect: anchor, before: prefix,
                                      after: suffix, composer: true, aceSize: size)
                    }
                }
            }
        }
        if composer, let cursor = chromeCursor(field, pid: pid,
            markers: attribute("AXSelectedTextMarkerRange", of: field),
            value: attribute("AXValue", of: field) as? String, selection: selectionRange) {
            return cursor
        }
        guard let range = selectionRange, range.location > 0 else { return nil }
        let pos = range.location
        func query(_ key: String, _ start: Int, _ length: Int) -> CFTypeRef? {
            var r = CFRange(location: start, length: length)
            guard let parameter = AXValueCreate(.cfRange, &r) else { return nil }
            var result: CFTypeRef?
            AXUIElementCopyParameterizedAttributeValue(field, key as CFString, parameter, &result)
            return result
        }
        func bounds(_ start: Int, _ length: Int, maxWidth: CGFloat = 80) -> CGRect? {
            var rect = CGRect.zero
            guard let value = query("AXBoundsForRange", start, length),
                  CFGetTypeID(value) == AXValueGetTypeID(),
                  AXValueGetValue(value as! AXValue, .cgRect, &rect),
                  (6...90).contains(rect.height), rect.width <= maxWidth else { return nil }
            return rect
        }
        // A contenteditable root can expose a selection but no integer-range bounds.
        if web, let value = attribute("AXValue", of: field) as? String, !value.isEmpty {
            let normalized = composer ? value.replacingOccurrences(of: "\u{200b}", with: " ").replacingOccurrences(of: "\u{00a0}", with: " ") : value
            guard let (prefix, suffix) = webText(normalized, at: pos) else { return nil }
            var caret: CGRect?
            if let markers = attribute("AXSelectedTextMarkerRange", of: field) {
                var result: CFTypeRef?
                AXUIElementCopyParameterizedAttributeValue(field, "AXBoundsForTextMarkerRange" as CFString, markers, &result)
                var box = CGRect.zero
                if let result, CFGetTypeID(result) == AXValueGetTypeID(),
                   AXValueGetValue(result as! AXValue, .cgRect, &box),
                   (6...90).contains(box.height), (0..<6).contains(box.width), !box.isNull {
                    caret = box
                }
            }
            if caret == nil { caret = bounds(pos, 0) }
            if caret == nil, prefix.last?.isNewline == false, let prev = bounds(pos-1, 1) {
                caret = CGRect(x: prev.maxX, y: prev.minY, width: 0, height: prev.height)
            }
            guard let caret, caret.width < 6 else { return nil }
            return Cursor(element: field, pid: pid, offset: pos, rect: caret, before: prefix, after: suffix, composer: composer)
        }
        let start = max(0, pos - 512)
        guard let before = query("AXStringForRange", start, pos-start) as? String,
              !before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let total = attribute("AXNumberOfCharacters", of: field) as? Int, total >= pos,
              let after = (total == pos ? "" : query("AXStringForRange", pos, min(128,total-pos)) as? String),
              after.prefix(while: { !$0.isNewline }).allSatisfy({ $0.isWhitespace }) else { return nil }
        var rect = bounds(pos, 0)
        if before.last?.isNewline == true, let empty = rect,
           let newline = bounds(pos-1, 1, maxWidth: .greatestFiniteMagnitude),
           abs(newline.minY-empty.minY) < 1 {
            rect = CGRect(x: empty.minX, y: newline.maxY, width: 0, height: empty.height)
        }
        // AppKit can report an empty range one line above the last glyph.
        if before.last?.isNewline == false, let prev = bounds(pos-1, 1),
           rect == nil || abs((rect?.minX ?? 0) - prev.maxX) < 2 {
            rect = CGRect(x: prev.maxX, y: prev.minY, width: 0, height: prev.height)
        }
        guard let rect, rect.width < 6 else { return nil }
        return Cursor(element: field, pid: pid, offset: pos, rect: rect, before: before, after: after, composer: composer)
    }
}
