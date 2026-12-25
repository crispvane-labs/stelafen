import Foundation

public enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case gemini
    case openAI
    case anthropic
    case groq
    case openRouter

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .gemini: return "Google Gemini"
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .groq: return "Groq"
        case .openRouter: return "OpenRouter"
        }
    }

    public var defaultModel: String {
        switch self {
        case .gemini: return "gemini-2.5-flash"
        case .openAI: return "gpt-4o-mini"
        case .anthropic: return "claude-3-5-haiku-latest"
        case .groq: return "llama-3.3-70b-versatile"
        case .openRouter: return "google/gemini-2.5-flash"
        }
    }

    /// Auto-detects the likely provider from standard API key prefixes.
    public static func detect(fromAPIKey rawKey: String) -> AIProvider? {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }

        if key.hasPrefix("AIza") {
            return .gemini
        } else if key.hasPrefix("sk-ant-") {
            return .anthropic
        } else if key.hasPrefix("sk-or-") {
            return .openRouter
        } else if key.hasPrefix("gsk_") {
            return .groq
        } else if key.hasPrefix("sk-") {
            return .openAI
        }
        return nil
    }
}

public struct APIKeyEntryMetadata: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var label: String
    public var provider: AIProvider

    public init(id: UUID = UUID(), label: String = "", provider: AIProvider = .gemini) {
        self.id = id
        self.label = label
        self.provider = provider
    }

    public var effectiveDisplayLabel: String {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "\(provider.displayName) Key" : trimmed
    }
}
