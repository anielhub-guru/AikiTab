import Cocoa

// Chrome can expose a valid selection as text markers even when integer
// offsets omit paragraph breaks. Keep both ends inside the same editor.
extension Cursor {
    static func supportsPage(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.isFileURL || (["http", "https"].contains(url.scheme) && url.host != nil)
    }

    static func isComposer(_ field: AXUIElement) -> Bool {
        func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
            var result: CFTypeRef?
            AXUIElementCopyAttributeValue(element, key as CFString, &result)
            return result
        }
        guard let role = value(field, "AXRole") as? String,
              ["AXTextArea", "AXTextField", "AXComboBox"].contains(role),
              value(field, "AXSubrole") as? String != "AXSecureTextField",
              value(field, "AXProtectedContent") as? Bool != true else { return false }
        var node = field
        for _ in 0..<32 {
            if value(node, "AXRole") as? String == "AXWebArea" {
                let raw = value(node, "AXURL")
                let url = (raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
                return supportsPage(url)
            }
            guard let parent = value(node, "AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            node = parent as! AXUIElement
        }
        return false
    }

    // Ace moves a transparent textarea directly underneath its rendered caret.
    // Its 1px frame is an anchor, not the width or height of the editor.
    static func aceCaret(frame: CGRect, fontSize: CGFloat) -> CGRect? {
        guard (0...5).contains(frame.width), (0...4).contains(frame.height),
              frame.minX.isFinite, frame.minY.isFinite, frame.origin != .zero else { return nil }
        let height = (max(9, min(40, fontSize)) * 1.3).rounded()
        return CGRect(x: frame.maxX, y: frame.minY-height, width: 0, height: height)
    }

    static func chromeCursor(_ field: AXUIElement, pid: pid_t, markers: CFTypeRef?,
                             value: String?, selection: CFRange?) -> Cursor? {
        func query(_ name: String, _ argument: CFTypeRef) -> CFTypeRef? {
            var result: CFTypeRef?
            AXUIElementCopyParameterizedAttributeValue(field, name as CFString, argument, &result)
            return result
        }
        func bounds(_ range: AXTextMarkerRange) -> CGRect? {
            var box = CGRect.zero
            guard let result = query("AXBoundsForTextMarkerRange", range),
                  CFGetTypeID(result) == AXValueGetTypeID(),
                  AXValueGetValue(result as! AXValue, .cgRect, &box),
                  (6...90).contains(box.height), (0...90).contains(box.width),
                  box.minX.isFinite, box.minY.isFinite else { return nil }
            return box
        }
        guard let markers, CFGetTypeID(markers) == AXTextMarkerRangeGetTypeID(),
              selection?.length ?? 0 == 0 else { return nil }
        let selected = markers as! AXTextMarkerRange
        let anchor = AXTextMarkerRangeCopyStartMarker(selected)
        let end = AXTextMarkerRangeCopyEndMarker(selected)
        guard CFEqual(anchor, end) || (query("AXStringForTextMarkerRange", selected) as? String) == "" else { return nil }

        var context: (String, String)?
        if let all = query("AXTextMarkerRangeForUIElement", field),
           CFGetTypeID(all) == AXTextMarkerRangeGetTypeID() {
            let range = all as! AXTextMarkerRange
            let left = AXTextMarkerRangeCreate(nil, AXTextMarkerRangeCopyStartMarker(range), anchor)
            let right = AXTextMarkerRangeCreate(nil, end, AXTextMarkerRangeCopyEndMarker(range))
            if let before = query("AXStringForTextMarkerRange", left) as? String,
               let after = query("AXStringForTextMarkerRange", right) as? String,
               !before.isEmpty {
                context = chromeText(before, after)
                if context == nil { return nil }
            }
        }
        if context == nil, let value, let pos = selection?.location, pos > 0, pos <= value.utf16.count {
            let text = value as NSString
            context = chromeText(text.substring(to: pos), text.substring(from: pos))
        }
        guard let (before, after) = context else { return nil }
        var caret = bounds(selected)
        if (caret?.width ?? 6) > 5, before.last?.isNewline == false,
           let previous = query("AXPreviousTextMarkerForTextMarker", anchor),
           CFGetTypeID(previous) == AXTextMarkerGetTypeID(),
           let glyph = bounds(AXTextMarkerRangeCreate(nil, previous as! AXTextMarker, anchor)) {
            caret = CGRect(x: glyph.maxX, y: glyph.minY, width: 0, height: glyph.height)
        }
        guard let caret, caret.width < 6 else { return nil }
        return Cursor(element: field, pid: pid, offset: selection?.location ?? before.utf16.count,
                      rect: caret, before: before, after: after, composer: true)
    }

    static func chromeText(_ prefix: String, _ suffix: String) -> (String, String)? {
        func clean(_ string: String) -> String {
            string.replacingOccurrences(of: "\u{00a0}", with: " ")
                .replacingOccurrences(of: "\u{200b}", with: "")
                .replacingOccurrences(of: "\u{feff}", with: "")
        }
        let before = clean(String(prefix.suffix(512)))
        let after = clean(String(suffix.prefix(128)))
        return webText(before + after, at: before.utf16.count)
    }
}
