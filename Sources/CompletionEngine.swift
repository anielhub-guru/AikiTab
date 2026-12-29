import Foundation

enum CompletionEngine {
    static func clean(_ raw: String) -> String {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var result = normalized.components(separatedBy: "\n").prefix(normalized.hasPrefix("\n") ? 6 : 5).joined(separator: "\n")
        while result.last?.isWhitespace == true { result.removeLast() }
        guard !result.contains("<|"), !result.contains("```"),
              !result.unicodeScalars.contains(where: {
                  $0 != "\n" && $0 != "\t" && CharacterSet.controlCharacters.contains($0)
              }) else { return "" }
        return result
    }

    static func complete(_ prefix: String, _ suffix: String, done: @escaping (String?) -> Void) -> URLSessionDataTask {
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let block = trimmed.hasSuffix(":") || trimmed.hasSuffix("{") ||
            prefix.contains("\n") || prefix.contains("=>")
        let body: [String: Any] = [
            "model": "qwen2.5-coder:0.5b-base", "prompt": prefix,
            "suffix": suffix.isEmpty ? (block ? "\n\n" : "\n") : suffix, "stream": false, "keep_alive": "10m",
            "options": ["temperature": 0, "num_ctx": 2048, "num_predict": block ? 64 : 24, "stop": ["\n\n"]]
        ]
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = json["response"] as? String else { done(nil); return }
            done(clean(text))
        }
        task.resume()
        return task
    }
}
