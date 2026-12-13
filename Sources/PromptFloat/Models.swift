import Foundation

struct PromptTab: Codable, Identifiable, Equatable, Sendable {
    static let placeholderName = "New prompt"
    static let placeholderSymbol = "sparkle"
    static let placeholderInstructions = "Describe how the AI should handle text in this tab."

    var id: UUID
    var name: String
    var symbol: String
    var prompt: String

    init(id: UUID = UUID(), name: String, symbol: String, prompt: String) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.prompt = prompt
    }

    var isUntouchedPlaceholder: Bool {
        name == Self.placeholderName
            && prompt == Self.placeholderInstructions
    }

    static let defaults: [PromptTab] = [
        PromptTab(
            name: "Ask",
            symbol: "sparkles",
            prompt: "Answer the user's request clearly and directly. Preserve important nuance and state uncertainty when needed."
        ),
        PromptTab(
            name: "Simplify",
            symbol: "wand.and.stars",
            prompt: "Rewrite the supplied text in plain, simple language. Preserve its meaning and important details. Return only the rewritten text."
        ),
        PromptTab(
            name: "Polish",
            symbol: "pencil.and.outline",
            prompt: "Rewrite the supplied text so it is fluent, concise, and natural. Preserve the original meaning and tone. Return only the improved text."
        ),
        PromptTab(
            name: "Summarize",
            symbol: "list.bullet.rectangle",
            prompt: "Summarize the supplied content. Lead with the central point, then include only the details needed to understand it."
        )
    ]
}

struct QuickNoteItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var text: String
    var createdAt: Date

    init(id: UUID = UUID(), text: String, createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.createdAt = createdAt
    }
}

struct ImageAttachment: Identifiable, Equatable {
    let id: UUID
    let data: Data
    let filename: String

    init(id: UUID = UUID(), data: Data, filename: String = "Pasted image.png") {
        self.id = id
        self.data = data
        self.filename = filename
    }
}

enum ChatRole: Equatable, Sendable {
    case user
    case assistant
}

struct ChatMessage: Identifiable {
    let id: UUID
    let role: ChatRole
    let text: String
    let attachments: [ImageAttachment]
    let promptID: UUID?
    let promptName: String?
    let provider: AIProvider?

    init(
        id: UUID = UUID(),
        role: ChatRole,
        text: String,
        attachments: [ImageAttachment] = [],
        promptID: UUID? = nil,
        promptName: String? = nil,
        provider: AIProvider? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.attachments = attachments
        self.promptID = promptID
        self.promptName = promptName
        self.provider = provider
    }
}

struct ModelOption: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let detail: String
}

enum AIResponseLanguage: String, CaseIterable, Codable, Identifiable, Sendable {
    case english
    case persian
    case vietnamese
    case spanish
    case french
    case german
    case arabic
    case chinese
    case japanese
    case korean
    case russian
    case portuguese
    case turkish
    case italian
    case hindi

    var id: String { rawValue }

    var code: String {
        switch self {
        case .english: return "EN"
        case .persian: return "PR"
        case .vietnamese: return "VI"
        case .spanish: return "ES"
        case .french: return "FR"
        case .german: return "DE"
        case .arabic: return "AR"
        case .chinese: return "ZH"
        case .japanese: return "JA"
        case .korean: return "KO"
        case .russian: return "RU"
        case .portuguese: return "PT"
        case .turkish: return "TR"
        case .italian: return "IT"
        case .hindi: return "HI"
        }
    }

    var name: String {
        switch self {
        case .english: return "English"
        case .persian: return "Persian"
        case .vietnamese: return "Vietnamese"
        case .spanish: return "Spanish"
        case .french: return "French"
        case .german: return "German"
        case .arabic: return "Arabic"
        case .chinese: return "Chinese"
        case .japanese: return "Japanese"
        case .korean: return "Korean"
        case .russian: return "Russian"
        case .portuguese: return "Portuguese"
        case .turkish: return "Turkish"
        case .italian: return "Italian"
        case .hindi: return "Hindi"
        }
    }

    var instructionName: String {
        switch self {
        case .persian: return "Persian (Farsi)"
        case .chinese: return "Simplified Chinese"
        default: return name
        }
    }

    var outputInstruction: String {
        "Write the entire final user-facing response in \(instructionName). Preserve code, identifiers, URLs, product names, and other tokens that should not be translated."
    }
}

enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case openAI
    case anthropic
    case groq
    case gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Claude"
        case .groq: return "Groq"
        case .gemini: return "Gemini"
        }
    }

    var companyName: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .groq: return "Groq"
        case .gemini: return "Gemini (Wetek)"
        }
    }

    var symbol: String {
        switch self {
        case .openAI: return "circle.hexagongrid"
        case .anthropic: return "brain.head.profile"
        case .groq: return "bolt.fill"
        case .gemini: return "diamond.fill"
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .openAI: return "sk-…"
        case .anthropic: return "sk-ant-…"
        case .groq: return "gsk_…"
        case .gemini: return "gp_…"
        }
    }

    var endpointHost: String {
        switch self {
        case .openAI: return "api.openai.com"
        case .anthropic: return "api.anthropic.com"
        case .groq: return "api.groq.com"
        case .gemini: return "gemini.wetek.dev"
        }
    }

    var models: [ModelOption] {
        switch self {
        case .openAI:
            return [
                ModelOption(id: "gpt-5.6-sol", title: "GPT-5.6 Sol", detail: "Highest capability"),
                ModelOption(id: "gpt-5.6-terra", title: "GPT-5.6 Terra", detail: "Balanced speed and quality"),
                ModelOption(id: "gpt-5.6-luna", title: "GPT-5.6 Luna", detail: "Fast and efficient")
            ]
        case .anthropic:
            return [
                ModelOption(id: "claude-sonnet-5", title: "Claude Sonnet 5", detail: "Balanced speed and intelligence"),
                ModelOption(id: "claude-opus-5", title: "Claude Opus 5", detail: "Complex, quality-first work"),
                ModelOption(id: "claude-haiku-4-5", title: "Claude Haiku 4.5", detail: "Fastest Claude model")
            ]
        case .groq:
            return [
                ModelOption(id: "qwen/qwen3.6-27b", title: "Qwen 3.6 27B", detail: "Fast text and image understanding"),
                ModelOption(id: "openai/gpt-oss-120b", title: "GPT-OSS 120B", detail: "Strong text reasoning"),
                ModelOption(id: "openai/gpt-oss-20b", title: "GPT-OSS 20B", detail: "Fast, efficient text generation")
            ]
        case .gemini:
            return [
                ModelOption(id: "gemini-2.5-flash", title: "Gemini 2.5 Flash", detail: "Fast multimodal responses through Wetek"),
                ModelOption(id: "gemini-2.5-pro", title: "Gemini 2.5 Pro", detail: "Deep reasoning and complex tasks"),
                ModelOption(id: "gemini-3-flash-preview", title: "Gemini 3 Flash", detail: "Next-generation fast multimodal responses"),
                ModelOption(id: "gemini-3.1-pro-preview", title: "Gemini 3.1 Pro", detail: "Highest capability Gemini reasoning model")
            ]
        }
    }

    var defaultModel: String {
        switch self {
        case .openAI: return "gpt-5.6-terra"
        case .anthropic: return "claude-sonnet-5"
        case .groq: return "qwen/qwen3.6-27b"
        case .gemini: return "gemini-2.5-flash"
        }
    }

    func supportsImages(model: String) -> Bool {
        switch self {
        case .openAI, .anthropic, .gemini:
            return true
        case .groq:
            return model == "qwen/qwen3.6-27b"
        }
    }
}
