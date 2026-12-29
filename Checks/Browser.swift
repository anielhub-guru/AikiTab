import Cocoa

@main
struct BrowserChecks {
    static func main() {
        precondition(Cursor.usesWebEditor("com.google.Chrome"))
        precondition(Cursor.usesWebEditor("com.openai.codex"))
        precondition(!Cursor.usesWebEditor("com.apple.TextEdit"))
        for page in ["https://chatgpt.com", "https://mail.google.com", "https://jsonformatter.org/", "http://localhost:8080", "file:///tmp/check.html"] {
            precondition(Cursor.supportsPage(URL(string: page)))
        }
        precondition(!Cursor.supportsPage(URL(string: "chrome://settings")))
        precondition(!Cursor.supportsPage(nil))
        let field = AXUIElementCreateApplication(getpid())
        func caret(_ x: CGFloat, _ offset: Int = 5, _ prefix: String = "Hello",
                   _ suffix: String = "", web: Bool = true) -> Cursor {
            Cursor(element: field, pid: getpid(), offset: offset,
                   rect: CGRect(x: x, y: 100, width: 0, height: 16),
                   before: prefix, after: suffix, composer: web)
        }
        let shown = caret(20)
        precondition(!shown.matches(caret(28)))
        precondition(shown.matches(caret(28), accepting: true))
        precondition(!shown.matches(nil, accepting: true))
        precondition(!shown.matches(caret(20, 4), accepting: true))
        precondition(!shown.matches(caret(20, 5, "World"), accepting: true))
        precondition(!shown.matches(caret(20, 5, "Hello", "\nMore"), accepting: true))
        precondition(!shown.matches(caret(20, web: false), accepting: true))
        precondition(!caret(20, web: false).matches(caret(28, web: false), accepting: true))
        let other = Cursor(element: AXUIElementCreateSystemWide(), pid: getpid(), offset: 5,
                           rect: shown.rect, before: "Hello", after: "", composer: true)
        precondition(!shown.matches(other, accepting: true))
        for sample in [" hello", "\n\treturn a + b\n\nprint(add(1, 2))", "👋\nnext", "\n    if n:\n        return n"] {
            var typed = ""
            for part in TextKeys.parts(sample) {
                precondition(part.last?.isNewline == false)
                for down in [true, false] {
                    let event = TextKeys.event(part, source: nil, down: down)!
                    precondition(event.getIntegerValueField(.keyboardEventKeycode) == 0 && event.flags.isEmpty)
                    precondition(event.getIntegerValueField(.eventSourceUserData) == 0x41494B49)
                    var units = [UniChar](repeating: 0, count: 32)
                    var count = 0
                    event.keyboardGetUnicodeString(maxStringLength: 32, actualStringLength: &count, unicodeString: &units)
                    if down { typed += String(decoding: units.prefix(count), as: UTF16.self) }
                }
            }
            precondition(typed == sample.replacingOccurrences(of: "\t", with: "    "))
        }
        let frame = CGRect(x: 248, y: 239, width: 2, height: 1)
        precondition(Cursor.aceCaret(frame: frame, fontSize: 16) == CGRect(x: 250, y: 218, width: 0, height: 21))
        precondition(Cursor.aceCaret(frame: .zero, fontSize: 16) == nil)
        precondition(Cursor.aceCaret(frame: CGRect(x: 30, y: 50, width: 200, height: 32), fontSize: 16) == nil)
        precondition(Cursor.chromeText("Thanks\u{a0}", "\u{200b}\nSignature")?.0 == "Thanks ")
        precondition(Cursor.chromeText("Thanks", "more") == nil)
        precondition(Cursor.chromeText("\u{feff}", "") == nil)
        precondition(Cursor.chromeText("First\nSecond", "\n\nSignature")?.1 == "\n\nSignature")
        let sample = "Thanks 👋 for your "
        let end = sample.utf16.count
        precondition(Cursor.webText(sample, at: end)?.0 == sample)
        precondition(Cursor.webText(sample + "\nRegards", at: end)?.1 == "\nRegards")
        precondition(Cursor.webText(sample + "message", at: end) == nil)
        precondition(Cursor.webText(sample, at: end+1) == nil)
        precondition(Cursor.webText("   ", at: 2) == nil)
        precondition(Cursor.webText(String(repeating: "a", count: 800), at: 800)?.0.count == 512)
    }
}
