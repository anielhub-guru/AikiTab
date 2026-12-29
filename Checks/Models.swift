import Foundation

@main
struct ModelCheck {
    static func main() {
        let tags = Data(#"{"models":[{"name":"test:cloud"},{"name":"remote","remote_host":"https://example.com"},{"name":"a:1b"},{"name":"b:3b-cloud"},{"name":"foo","remote_model":"other"}]}"#.utf8)
        precondition(CompletionEngine.localNames(tags) == ["a:1b"])
        precondition(CompletionEngine.localNames(Data()).isEmpty)
        let warmup = CompletionEngine.warmupRequest("a:1b")
        precondition(warmup.url?.absoluteString == "http://127.0.0.1:11434/api/generate")
        precondition(warmup.httpMethod == "POST")
        let body = try! JSONSerialization.jsonObject(with: warmup.httpBody!) as! [String: Any]
        precondition(body["model"] as? String == "a:1b" && body["keep_alive"] as? String == "10m")
        precondition(body["prompt"] == nil && body["suffix"] == nil)
        precondition((body["options"] as? [String: Int])?["num_ctx"] == 2048)
        func check(_ input: String, _ expected: String, prefix: String = "") {
            precondition(CompletionEngine.filtered(input, prefix: prefix) == expected)
        }
        check("Paris. The capital of Germany is Berlin.", "Paris.", prefix: "The capital of France is ")
        check("some text\nsome text", "some text")
        check("Paris. Paris. Paris.", "Paris.")
        check(" works best for you.\nI can meet on Tuesday or Thursday. Let me know which day works best for you.",
              " works best for you.", prefix: "I can meet on Tuesday or Thursday. Let me know which day ")
        check("The capital of France is Paris.", "Paris.", prefix: "The capital of France is ")
        check(" the same the same the same", " the same")
        check("0000000000000000000000000000", "")
        check("1000000000000000000000000", "")
        check("    return x\n    }\n    }", "    return x\n    }\n    }")
        check("n % 2 == 0", "n % 2 == 0")
        check(#""Paris","population": 100000000000000000000"#, #""Paris""#)
        check("1000000", "1000000")
        check(" very, very good.", " very, very good.")
        for model in CommandLine.arguments.dropFirst() {
            let semaphore = DispatchSemaphore(value: 0)
            let start = Date()
            _ = CompletionEngine.complete("def average(numbers):\n    return ", "", model: model) { result in
                print(model, Int(-start.timeIntervalSinceNow * 1000), result?.prefix(60) ?? "no response")
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now()+32)
        }
    }
}
