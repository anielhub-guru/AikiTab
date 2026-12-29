import Foundation

enum CompletionEngine {
    static let defaultModel = "qwen2.5-coder:0.5b-base"

    static func localNames(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["models"] as? [[String: Any]] else { return [] }
        return rows.compactMap { row -> String? in
            guard let name = row["name"] as? String, !name.isEmpty,
                  !name.lowercased().hasSuffix("cloud"),
                  (row["remote_host"] as? String ?? "").isEmpty,
                  (row["remote_model"] as? String ?? "").isEmpty else { return nil }
            return name
        }.sorted()
    }

    static func installed(_ done: @escaping ([String]) -> Void) {
        let request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/tags")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3)
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let names = data.map(localNames) ?? []
            DispatchQueue.main.async { done(names) }
        }.resume()
    }

    // No prompt or editor text. Match the context used for real completions.
    static func warmupRequest(_ model: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: [
            "model": model, "stream": false, "keep_alive": "10m", "options": ["num_ctx": 2048]
        ])
        return request
    }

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

    static func filtered(_ raw: String, prefix: String) -> String {
        var text = clean(raw)
        // Stop before a model starts copying the prompt or an earlier sentence.
        let prompt = String(prefix.split(separator: "\n", omittingEmptySubsequences: false).last ?? "").trimmingCharacters(in: .whitespaces)
        if prompt.count >= 12, prompt.split(separator: " ").count >= 3,
           let echo = text.range(of: prompt, options: .caseInsensitive) {
            if echo.lowerBound == text.startIndex {
                text.removeSubrange(echo)
                if prefix.last?.isWhitespace == true { text = String(text.drop(while: { $0 == " " })) }
            } else if text[..<echo.lowerBound].last?.isWhitespace == true {
                text = String(text[..<echo.lowerBound])
            }
        }
        // Cut at the first repeated boundary. Leave braces and indentation alone.
        let patterns = [
            #"(?i)\b([\p{L}][^.!?\n]{2,}[.!?])(\s+\1)(?=\s|$)"#,
            #"(?i)\b([\p{L}']+(?: +[\p{L}']+){0,5})((?: +\1){2,})\b"#,
            #"(?im)^([ \t]*[\p{L}][^\n]{5,})(\n\1)$"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let hit = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let duplicate = Range(hit.range(at: 2), in: text) else { continue }
            text = String(text[..<duplicate.lowerBound])
        }
        if let run = text.range(of: #"\b\w*([\p{L}\d])\1{15,}"#, options: .regularExpression) {
            text = String(text[..<run.lowerBound])
            // Drop a dangling JSON key along with its looping value.
            if let key = text.range(of: #"(?:^|,)\s*"[^"\n]+"\s*:\s*$"#, options: .regularExpression) {
                text = String(text[..<key.lowerBound])
            }
        }
        // A short prose completion can restart the same sentence with a new topic.
        let opening = prompt.split(separator: " ").prefix(3).joined(separator: " ")
        if opening.count >= 10, opening.split(separator: " ").count == 3,
           opening.allSatisfy({ $0.isLetter || $0 == " " }),
           let restart = text.range(of: ". " + opening + " ", options: .caseInsensitive) {
            text = String(text[...restart.lowerBound])
        }
        while text.last?.isWhitespace == true { text.removeLast() }
        return text
    }

    static func complete(_ prefix: String, _ suffix: String, model: String = defaultModel, done: @escaping (String?) -> Void) -> URLSessionDataTask {
        let trimmed = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        let block = trimmed.hasSuffix(":") || trimmed.hasSuffix("{") ||
            prefix.contains("\n") || prefix.contains("=>")
        var body: [String: Any] = [
            "model": model, "prompt": prefix,
            "suffix": suffix.isEmpty ? (block ? "\n\n" : "\n") : suffix, "stream": false, "keep_alive": "10m",
            "options": ["temperature": 0, "num_ctx": 2048, "num_predict": block ? 64 : 24, "stop": ["\n\n"]]
        ]
        // General-purpose models often lack a fill-in-the-middle template.
        if !model.lowercased().contains("qwen2.5-coder") {
            body.removeValue(forKey: "suffix")
            body["raw"] = true
        }
        var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
        request.httpMethod = "POST"
        request.timeoutInterval = model == defaultModel ? 8 : 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        let task = URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let text = json["response"] as? String else { done(nil); return }
            done(filtered(text, prefix: prefix))
        }
        task.resume()
        return task
    }
}
