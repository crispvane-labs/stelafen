import Foundation

public struct AIRequestPrompt: Sendable {
    public let systemPrompt: String
    public let userPrompt: String
    public let expectJSON: Bool
    public let maxTokens: Int

    public init(
        systemPrompt: String,
        userPrompt: String,
        expectJSON: Bool = false,
        maxTokens: Int = 1200
    ) {
        self.systemPrompt = systemPrompt
        self.userPrompt = userPrompt
        self.expectJSON = expectJSON
        self.maxTokens = maxTokens
    }
}

public struct AIFallbackAttempt: Equatable, Sendable {
    public let keyLabel: String
    public let provider: AIProvider
    public let statusCode: Int?
    public let errorSummary: String

    public init(keyLabel: String, provider: AIProvider, statusCode: Int?, errorSummary: String) {
        self.keyLabel = keyLabel
        self.provider = provider
        self.statusCode = statusCode
        self.errorSummary = errorSummary
    }
}

public struct AICompletionResult: Equatable, Sendable {
    public let text: String
    public let usedKeyLabel: String
    public let usedProvider: AIProvider
    public let fallbackAttempts: [AIFallbackAttempt]

    public init(
        text: String,
        usedKeyLabel: String,
        usedProvider: AIProvider,
        fallbackAttempts: [AIFallbackAttempt]
    ) {
        self.text = text
        self.usedKeyLabel = usedKeyLabel
        self.usedProvider = usedProvider
        self.fallbackAttempts = fallbackAttempts
    }
}

public enum AIFallbackError: Error, LocalizedError, Equatable, Sendable {
    case consentNotGranted
    case noAPIKeysConfigured
    case insecureEndpoint
    case responseTooLarge
    case allKeysFailed([AIFallbackAttempt])

    public var errorDescription: String? {
        switch self {
        case .consentNotGranted:
            return "Third-party AI data sharing consent is disabled. Enable it in Settings to use your AI API keys."
        case .noAPIKeysConfigured:
            return "No AI API keys are configured. Stelafen will continue using its local offline engine."
        case .insecureEndpoint:
            return "Refused non-HTTPS AI provider request."
        case .responseTooLarge:
            return "AI provider response exceeded the 2 MB safety limit."
        case .allKeysFailed(let attempts):
            let summary = attempts
                .map { "\($0.keyLabel) (\($0.provider.displayName)): \($0.errorSummary)" }
                .joined(separator: " | ")
            return "All configured AI API keys failed in top-down fallback order: \(summary)"
        }
    }
}

public protocol AITransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, Int)
}

/// Refuses HTTP redirects so API-key headers (`Authorization`, `x-api-key`, `x-goog-api-key`) are never replayed to another host.
private final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

public final class URLSessionAITransport: AITransport, @unchecked Sendable {
    public static let maxResponseBytes = 2 * 1024 * 1024 // 2 MB

    private let session: URLSession
    private let timeoutSeconds: TimeInterval

    public init(timeoutSeconds: TimeInterval = 45.0) {
        self.timeoutSeconds = timeoutSeconds
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = timeoutSeconds
        self.session = URLSession(configuration: config, delegate: NoRedirectSessionDelegate(), delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> (Data, Int) {
        guard request.url?.scheme?.lowercased() == "https" else {
            throw AIFallbackError.insecureEndpoint
        }
        var req = request
        req.timeoutInterval = timeoutSeconds
        let (data, response) = try await session.data(for: req)
        if data.count > Self.maxResponseBytes {
            throw AIFallbackError.responseTooLarge
        }
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (data, statusCode)
    }
}

public final class AIFallbackClient: Sendable {
    private let transport: any AITransport

    public init(transport: any AITransport = URLSessionAITransport()) {
        self.transport = transport
    }

    public func complete(
        prompt: AIRequestPrompt,
        keys: [ResolvedAPIKey],
        consentGranted: Bool
    ) async throws -> AICompletionResult {
        guard consentGranted else {
            throw AIFallbackError.consentNotGranted
        }
        guard !keys.isEmpty else {
            throw AIFallbackError.noAPIKeysConfigured
        }

        var attempts: [AIFallbackAttempt] = []

        for key in keys {
            try Task.checkCancellation()
            var lastKeyAttempt: AIFallbackAttempt?

            for model in key.provider.candidateModels {
                try Task.checkCancellation()
                do {
                    let request = try Self.buildURLRequest(for: key, model: model, prompt: prompt)
                    let (data, statusCode) = try await transport.send(request)

                    guard (200..<300).contains(statusCode) else {
                        let detail = Self.extractErrorMessage(from: data, secretToRedact: key.secret)
                        let summary = detail.map { "HTTP \(statusCode) [\(model)]: \($0)" } ?? "HTTP \(statusCode) [\(model)]"
                        lastKeyAttempt = AIFallbackAttempt(
                            keyLabel: key.label,
                            provider: key.provider,
                            statusCode: statusCode,
                            errorSummary: summary
                        )

                        if statusCode == 401 || statusCode == 403 {
                            break
                        }
                        continue
                    }

                    if let parsed = Self.extractText(from: data, provider: key.provider),
                       !parsed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return AICompletionResult(
                            text: parsed,
                            usedKeyLabel: key.label,
                            usedProvider: key.provider,
                            fallbackAttempts: attempts
                        )
                    } else {
                        lastKeyAttempt = AIFallbackAttempt(
                            keyLabel: key.label,
                            provider: key.provider,
                            statusCode: statusCode,
                            errorSummary: "Empty or unparseable response body [\(model)]"
                        )
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch let urlErr as URLError where urlErr.code == .cancelled {
                    throw CancellationError()
                } catch {
                    let safeError = Self.redactSecrets(error.localizedDescription, secret: key.secret)
                    lastKeyAttempt = AIFallbackAttempt(
                        keyLabel: key.label,
                        provider: key.provider,
                        statusCode: nil,
                        errorSummary: safeError
                    )
                    break
                }
            }

            if let lastKeyAttempt {
                attempts.append(lastKeyAttempt)
            }
        }

        throw AIFallbackError.allKeysFailed(attempts)
    }

    public static func buildURLRequest(
        for key: ResolvedAPIKey,
        model: String? = nil,
        prompt: AIRequestPrompt
    ) throws -> URLRequest {
        let resolvedModel = model ?? key.provider.defaultModel

        switch key.provider {
        case .gemini:
            let encodedModel = resolvedModel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? resolvedModel
            let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent")!
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(key.secret, forHTTPHeaderField: "x-goog-api-key")
            var generationConfig: [String: Any] = ["maxOutputTokens": prompt.maxTokens]
            if prompt.expectJSON {
                generationConfig["responseMimeType"] = "application/json"
            }
            if resolvedModel.contains("2.5") {
                generationConfig["thinkingConfig"] = ["thinkingBudget": 0]
            }
            let body: [String: Any] = [
                "systemInstruction": [
                    "parts": [["text": prompt.systemPrompt]]
                ],
                "contents": [
                    ["role": "user", "parts": [["text": prompt.userPrompt]]]
                ],
                "generationConfig": generationConfig
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .openAI, .groq, .openRouter:
            let urlString: String
            switch key.provider {
            case .openAI: urlString = "https://api.openai.com/v1/chat/completions"
            case .groq: urlString = "https://api.groq.com/openai/v1/chat/completions"
            case .openRouter: urlString = "https://openrouter.ai/api/v1/chat/completions"
            default: urlString = "https://api.openai.com/v1/chat/completions"
            }
            var req = URLRequest(url: URL(string: urlString)!)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(key.secret)", forHTTPHeaderField: "Authorization")
            if key.provider == .openRouter {
                req.setValue("https://crispvanelabs.com", forHTTPHeaderField: "HTTP-Referer")
                req.setValue("Stelafen", forHTTPHeaderField: "X-Title")
            }
            var body: [String: Any] = [
                "model": resolvedModel,
                "max_tokens": prompt.maxTokens,
                "messages": [
                    ["role": "system", "content": prompt.systemPrompt],
                    ["role": "user", "content": prompt.userPrompt]
                ]
            ]
            if prompt.expectJSON && key.provider != .openRouter {
                body["response_format"] = ["type": "json_object"]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req

        case .anthropic:
            var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(key.secret, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            let body: [String: Any] = [
                "model": resolvedModel,
                "max_tokens": prompt.maxTokens,
                "system": prompt.systemPrompt,
                "messages": [
                    ["role": "user", "content": prompt.userPrompt]
                ]
            ]
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            return req
        }
    }

    public static func redactSecrets(_ text: String, secret: String) -> String {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !secret.isEmpty {
            cleaned = cleaned.replacingOccurrences(of: secret, with: "[REDACTED]")
        }
        if cleaned.count > 180 {
            cleaned = String(cleaned.prefix(180)) + "..."
        }
        return cleaned
    }

    public static func extractErrorMessage(from data: Data, secretToRedact: String) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        var rawMessage: String?
        if let errObj = json["error"] as? [String: Any], let msg = errObj["message"] as? String {
            rawMessage = msg
        } else if let msg = json["message"] as? String {
            rawMessage = msg
        }
        guard let raw = rawMessage?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return redactSecrets(raw, secret: secretToRedact)
    }

    public static func extractText(from data: Data, provider: AIProvider) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        switch provider {
        case .gemini:
            guard let candidates = json["candidates"] as? [[String: Any]],
                  let first = candidates.first,
                  let content = first["content"] as? [String: Any],
                  let parts = content["parts"] as? [[String: Any]] else {
                return nil
            }
            let outputParts = parts.filter { ($0["thought"] as? Bool) != true }
            let combined = outputParts.compactMap { $0["text"] as? String }.joined()
            if !combined.isEmpty { return combined }
            let fallback = parts.compactMap { $0["text"] as? String }.joined()
            return fallback.isEmpty ? nil : fallback

        case .openAI, .groq, .openRouter:
            guard let choices = json["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let message = first["message"] as? [String: Any],
                  let text = message["content"] as? String else {
                return nil
            }
            return text

        case .anthropic:
            guard let content = json["content"] as? [[String: Any]] else { return nil }
            let combined = content.compactMap { $0["text"] as? String }.joined()
            return combined.isEmpty ? nil : combined
        }
    }
}
