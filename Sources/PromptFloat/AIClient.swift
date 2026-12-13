import Foundation

struct AIClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func respond(
        provider: AIProvider,
        apiKey: String,
        model: String,
        instructions: String,
        text: String,
        images: [ImageAttachment]
    ) async throws -> String {
        switch provider {
        case .openAI:
            return try await openAIResponse(
                apiKey: apiKey, model: model, instructions: instructions, text: text, images: images
            )
        case .anthropic:
            return try await anthropicResponse(
                apiKey: apiKey, model: model, instructions: instructions, text: text, images: images
            )
        case .groq:
            return try await groqResponse(
                apiKey: apiKey, model: model, instructions: instructions, text: text, images: images
            )
        case .gemini:
            return try await geminiResponse(
                apiKey: apiKey, model: model, instructions: instructions, text: text, images: images
            )
        }
    }

    private func openAIResponse(
        apiKey: String,
        model: String,
        instructions: String,
        text: String,
        images: [ImageAttachment]
    ) async throws -> String {
        var content: [[String: Any]] = []
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            content.append(["type": "input_text", "text": text])
        }
        for image in images {
            content.append([
                "type": "input_image",
                "image_url": dataURL(for: image),
                "detail": "auto"
            ])
        }

        let body: [String: Any] = [
            "model": model,
            "instructions": instructions,
            "input": [["role": "user", "content": content]],
            "text": ["verbosity": "medium"]
        ]
        let data = try await perform(
            provider: .openAI,
            url: URL(string: "https://api.openai.com/v1/responses")!,
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: body
        )
        let response = try JSONDecoder().decode(OpenAIResponse.self, from: data)
        return try finalOutput(response.outputText, provider: .openAI)
    }

    private func anthropicResponse(
        apiKey: String,
        model: String,
        instructions: String,
        text: String,
        images: [ImageAttachment]
    ) async throws -> String {
        var content: [[String: Any]] = images.map { image in
            [
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": "image/png",
                    "data": image.data.base64EncodedString()
                ]
            ]
        }
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanText.isEmpty {
            content.append(["type": "text", "text": text])
        }

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 8192,
            "system": instructions,
            "messages": [["role": "user", "content": content]]
        ]
        let data = try await perform(
            provider: .anthropic,
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            headers: [
                "x-api-key": apiKey,
                "anthropic-version": "2023-06-01"
            ],
            body: body
        )
        let response = try JSONDecoder().decode(AnthropicResponse.self, from: data)
        return try finalOutput(response.outputText, provider: .anthropic)
    }

    private func groqResponse(
        apiKey: String,
        model: String,
        instructions: String,
        text: String,
        images: [ImageAttachment]
    ) async throws -> String {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let userContent: Any
        if images.isEmpty {
            userContent = text
        } else {
            var blocks: [[String: Any]] = []
            if !cleanText.isEmpty {
                blocks.append(["type": "text", "text": text])
            }
            for image in images {
                blocks.append([
                    "type": "image_url",
                    "image_url": ["url": dataURL(for: image)]
                ])
            }
            userContent = blocks
        }

        let body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": instructions],
                ["role": "user", "content": userContent]
            ]
        ]
        let data = try await perform(
            provider: .groq,
            url: URL(string: "https://api.groq.com/openai/v1/chat/completions")!,
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: body
        )
        let response = try JSONDecoder().decode(GroqResponse.self, from: data)
        return try finalOutput(response.outputText, provider: .groq)
    }

    private func geminiResponse(
        apiKey: String,
        model: String,
        instructions: String,
        text: String,
        images: [ImageAttachment]
    ) async throws -> String {
        var parts: [[String: Any]] = []
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(["text": text])
        }
        for image in images {
            parts.append([
                "inlineData": [
                    "mimeType": "image/png",
                    "data": image.data.base64EncodedString()
                ]
            ])
        }

        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": instructions]]],
            "contents": [["role": "user", "parts": parts]],
            "generationConfig": ["maxOutputTokens": 8192]
        ]
        let data = try await perform(
            provider: .gemini,
            url: URL(string: "https://gemini.wetek.dev/v1beta/models/\(model):generateContent")!,
            headers: ["x-goog-api-key": apiKey],
            body: body
        )
        let response = try JSONDecoder().decode(GeminiResponse.self, from: data)
        return try finalOutput(response.outputText, provider: .gemini)
    }

    private func perform(
        provider: AIProvider,
        url: URL,
        headers: [String: String],
        body: [String: Any]
    ) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIClientError.invalidResponse(provider: provider)
        }
        guard (200..<300).contains(http.statusCode) else {
            let apiError = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data)
            throw AIClientError.api(
                provider: provider,
                status: http.statusCode,
                message: apiError?.error.message ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            )
        }
        return data
    }

    private func finalOutput(_ value: String?, provider: AIProvider) throws -> String {
        guard let value else { throw AIClientError.missingOutput(provider: provider) }
        let cleaned = AIOutputSanitizer.clean(value)
        guard !cleaned.isEmpty else { throw AIClientError.missingOutput(provider: provider) }
        return cleaned
    }

    private func dataURL(for image: ImageAttachment) -> String {
        "data:image/png;base64,\(image.data.base64EncodedString())"
    }
}

enum AIOutputSanitizer {
    static func clean(_ raw: String) -> String {
        var result = raw
        for tag in ["think", "analysis", "reasoning"] {
            result = replace(pattern: "(?is)<\\s*\(tag)\\s*>.*?<\\s*/\\s*\(tag)\\s*>", in: result)
            result = replace(pattern: "(?is)<\\s*\(tag)\\s*>.*$", in: result)
        }
        result = replace(
            pattern: "(?i)^\\s*(?:final answer|answer|translation)\\s*:\\s*",
            in: result
        )
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(pattern: String, in value: String) -> String {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return value }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.stringByReplacingMatches(in: value, range: range, withTemplate: "")
    }
}

struct OpenAIResponse: Decodable {
    struct OutputItem: Decodable {
        struct ContentItem: Decodable {
            let type: String?
            let text: String?
        }
        let type: String?
        let content: [ContentItem]?
    }
    let output: [OutputItem]?

    var outputText: String? {
        guard let output else { return nil }
        var pieces: [String] = []
        for item in output where item.type == nil || item.type == "message" {
            for content in item.content ?? [] where content.type == nil || content.type == "output_text" {
                if let text = content.text { pieces.append(text) }
            }
        }
        return pieces.joined(separator: "\n")
    }
}

struct AnthropicResponse: Decodable {
    struct ContentItem: Decodable {
        let type: String?
        let text: String?
    }
    let content: [ContentItem]
    var outputText: String? {
        content.filter { $0.type == nil || $0.type == "text" }.compactMap(\.text).joined(separator: "\n")
    }
}

struct GroqResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable { let content: String? }
        let message: Message
    }
    let choices: [Choice]
    var outputText: String? { choices.first?.message.content }
}

struct GeminiResponse: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable {
                let text: String?
                let thought: Bool?
            }
            let parts: [Part]
        }
        let content: Content?
    }
    let candidates: [Candidate]?

    var outputText: String? {
        candidates?.first?.content?.parts
            .filter { $0.thought != true }
            .compactMap(\.text)
            .joined(separator: "\n")
    }
}

private struct APIErrorEnvelope: Decodable {
    struct Body: Decodable { let message: String }
    let error: Body
}

enum AIClientError: LocalizedError {
    case invalidResponse(provider: AIProvider)
    case missingOutput(provider: AIProvider)
    case api(provider: AIProvider, status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse(let provider):
            return "\(provider.title) returned an invalid response."
        case .missingOutput(let provider):
            return "\(provider.title) returned no text."
        case .api(let provider, let status, let message):
            return "\(provider.title) error \(status): \(message)"
        }
    }
}
