import Cocoa

@main
struct BrowserChecks {
    static func main() {
        precondition(Cursor.usesWebEditor("com.google.Chrome"))
        precondition(Cursor.usesWebEditor("com.openai.codex"))
        precondition(!Cursor.usesWebEditor("com.apple.TextEdit"))
        precondition(Cursor.composerHost("chatgpt.com"))
        precondition(Cursor.composerHost("mail.google.com"))
        precondition(!Cursor.composerHost("mail.google.com.invalid"))
        precondition(!Cursor.composerHost(nil))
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
