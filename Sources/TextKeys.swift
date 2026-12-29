import Cocoa

enum TextKeys {
    // Attach line feeds to printable text so they never become standalone commands.
    static func parts(_ text: String) -> [String] {
        var result = [String]()
        var breaks = ""
        for char in text.replacingOccurrences(of: "\t", with: "    ") {
            if char.isNewline { breaks += "\n"; continue }
            result.append(breaks + String(char))
            breaks = ""
        }
        return result
    }

    static func event(_ part: String, source: CGEventSource?, down: Bool) -> CGEvent? {
        // Virtual key 0 carries Unicode text, never Return, keypad Enter or Tab.
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { return nil }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: 0x41494B49)
        let units = Array(part.utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        return event
    }
}
