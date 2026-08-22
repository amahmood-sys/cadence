import Foundation

enum AIError: LocalizedError {
    case notConfigured
    case http(Int, String)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Add an API key in Settings to turn on the AI layer."
        case .http(let code, let message):
            switch code {
            case 401: "The API key was rejected. Check it in Settings."
            case 402: "Your DeepSeek account is out of credit — add balance to use the AI layer."
            case 429: "Rate limited by DeepSeek. Try again shortly."
            default: "The AI service returned \(code). \(message)"
            }
        case .malformedResponse:
            "The AI response could not be read."
        }
    }
}

/// DeepSeek chat-completions client.
///
/// DeepSeek's JSON mode guarantees syntactically valid JSON but does not enforce a schema,
/// so the shape is stated in the prompt and every field is re-validated by the caller before
/// it reaches the database.
struct AIClient {
    private static let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!
    private static let model = "deepseek-chat"

    var apiKey: String
    var session: URLSession = .shared

    func structured<T: Decodable>(
        system: String,
        user: String,
        schema: [String: Any],
        maxTokens: Int = 1024,
        as type: T.Type
    ) async throws -> T {
        guard !apiKey.isEmpty else { throw AIError.notConfigured }

        let body: [String: Any] = [
            "model": Self.model,
            "max_tokens": maxTokens,
            "temperature": 0,
            "response_format": ["type": "json_object"],
            "messages": [
                ["role": "system", "content": system + "\n\n" + Self.contract(for: schema)],
                ["role": "user", "content": user],
            ],
        ]

        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw AIError.malformedResponse }
        guard (200...299).contains(http.statusCode) else {
            throw AIError.http(http.statusCode, Self.errorMessage(from: data))
        }

        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        guard let content = envelope.choices.first?.message.content,
              let payload = Self.stripFences(content).data(using: .utf8)
        else { throw AIError.malformedResponse }

        return try JSONDecoder().decode(T.self, from: payload)
    }

    /// JSON mode still lets the model choose its own keys, so the exact contract goes in the prompt.
    private static func contract(for schema: [String: Any]) -> String {
        let serialized = (try? JSONSerialization.data(withJSONObject: schema, options: [.prettyPrinted, .sortedKeys]))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return """
        Reply with a single json object and nothing else. No prose, no markdown fences.
        It must match this json schema exactly — every listed key present, no extra keys:

        \(serialized)
        """
    }

    /// Models in JSON mode still occasionally wrap the object in a fenced block.
    private static func stripFences(_ text: String) -> String {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") else { return trimmed }
        if let firstNewline = trimmed.firstIndex(of: "\n") {
            trimmed = String(trimmed[trimmed.index(after: firstNewline)...])
        }
        if let fenceRange = trimmed.range(of: "```", options: .backwards) {
            trimmed = String(trimmed[..<fenceRange.lowerBound])
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func errorMessage(from data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = object["error"] as? [String: Any],
              let message = error["message"] as? String
        else { return "" }
        return message
    }

    private struct Envelope: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message
        }
        let choices: [Choice]
    }
}
