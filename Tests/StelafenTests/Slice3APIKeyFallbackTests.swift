import Foundation
import Testing
@testable import StelafenCore

private struct MockAITransport: AITransport {
    let handler: @Sendable (URLRequest) async throws -> (Data, Int)

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        try await handler(request)
    }
}

@Suite("Slice 3 Multi-Provider API Key & Top-Down Fallback Tests")
struct Slice3APIKeyFallbackTests {

    @Test("Provider prefix auto-detection identifies Gemini, OpenAI, Anthropic, Groq, and OpenRouter")
    func providerAutoDetection() {
        #expect(AIProvider.detect(fromAPIKey: "AIzaSyExampleKey123") == .gemini)
        #expect(AIProvider.detect(fromAPIKey: "sk-ant-api03-example") == .anthropic)
        #expect(AIProvider.detect(fromAPIKey: "sk-or-v1-example") == .openRouter)
        #expect(AIProvider.detect(fromAPIKey: "gsk_exampleGroqKey") == .groq)
        #expect(AIProvider.detect(fromAPIKey: "sk-proj-exampleOpenAI") == .openAI)
        #expect(AIProvider.detect(fromAPIKey: "   ") == nil)
    }

    @Test("APIKeyManager manages labeled rows, priority reordering, and secret isolation")
    func apiKeyManagerOrderingAndSecrets() throws {
        let suiteName = "stelafen.tests.apikeys.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let secretStore = InMemorySecretStore()
        let manager = APIKeyManager(defaults: defaults, secretStore: secretStore)
        #expect(manager.entries.count == 1)

        let first = manager.entries[0]
        manager.updateLabel("Gemini Personal", for: first.id)
        try manager.saveSecret("AIzaTestPrimaryKey", for: first.id)

        let second = manager.addEntry(label: "Groq Backup", provider: .openAI)
        try manager.saveSecret("gsk_TestFallbackKey", for: second.id)
        // Auto-detection should switch provider to .groq
        #expect(manager.entries[1].provider == .groq)

        // Verify top-down order
        let chain1 = manager.resolvedFallbackChain()
        #expect(chain1.map(\.label) == ["Gemini Personal", "Groq Backup"])

        // Move second key up to #1
        manager.moveUp(id: second.id)
        let chain2 = manager.resolvedFallbackChain()
        #expect(chain2.map(\.label) == ["Groq Backup", "Gemini Personal"])

        // Ensure UserDefaults metadata contains ZERO secret strings
        if let rawData = defaults.data(forKey: APIKeyManager.metadataStorageKey),
           let rawJSON = String(data: rawData, encoding: .utf8) {
            #expect(!rawJSON.contains("AIzaTestPrimaryKey"))
            #expect(!rawJSON.contains("gsk_TestFallbackKey"))
        }
    }

    @Test("AIFallbackClient enforces consent gate and offline no-key gate")
    func consentAndNoKeyGates() async {
        let client = AIFallbackClient(transport: MockAITransport { _ in
            (Data(), 200)
        })
        let prompt = AIRequestPrompt(systemPrompt: "Sys", userPrompt: "Hi")
        let key = ResolvedAPIKey(id: UUID(), label: "Primary", provider: .gemini, secret: "AIzaDummy")

        do {
            _ = try await client.complete(prompt: prompt, keys: [key], consentGranted: false)
            Issue.record("Expected consentNotGranted error")
        } catch let err as AIFallbackError {
            #expect(err == .consentNotGranted)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        do {
            _ = try await client.complete(prompt: prompt, keys: [], consentGranted: true)
            Issue.record("Expected noAPIKeysConfigured error")
        } catch let err as AIFallbackError {
            #expect(err == .noAPIKeysConfigured)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("AIFallbackClient falls back strictly top-down across 429 and timeout until a key succeeds")
    func topDownFallbackAcrossThreeKeys() async throws {
        let key1 = ResolvedAPIKey(id: UUID(), label: "Gemini Primary", provider: .gemini, secret: "AIzaPrimary")
        let key2 = ResolvedAPIKey(id: UUID(), label: "OpenAI Secondary", provider: .openAI, secret: "sk-Secondary")
        let key3 = ResolvedAPIKey(id: UUID(), label: "Anthropic Tertiary", provider: .anthropic, secret: "sk-ant-Tertiary")

        let transport = MockAITransport { request in
            let host = request.url?.host ?? ""
            if host.contains("googleapis.com") {
                return (Data("{\"error\":\"quota\"}".utf8), 429)
            }
            if host.contains("openai.com") {
                throw URLError(.timedOut)
            }
            if host.contains("anthropic.com") {
                let body = """
                {"content":[{"type":"text","text":"OK"}]}
                """
                return (Data(body.utf8), 200)
            }
            return (Data(), 500)
        }

        let client = AIFallbackClient(transport: transport)
        let result = try await client.complete(
            prompt: AIRequestPrompt(systemPrompt: "Sys", userPrompt: "Ping"),
            keys: [key1, key2, key3],
            consentGranted: true
        )

        #expect(result.text == "OK")
        #expect(result.usedKeyLabel == "Anthropic Tertiary")
        #expect(result.usedProvider == .anthropic)
        #expect(result.fallbackAttempts.count == 2)
        #expect(result.fallbackAttempts[0].keyLabel == "Gemini Primary")
        #expect(result.fallbackAttempts[0].statusCode == 429)
        #expect(result.fallbackAttempts[1].keyLabel == "OpenAI Secondary")
        #expect(result.fallbackAttempts[1].statusCode == nil)
    }

    @Test("AIFallbackClient automatically fails over across candidate models on HTTP 404 before moving to next key")
    func perProviderModelFallbackOn404() async throws {
        let key = ResolvedAPIKey(id: UUID(), label: "Gemini Primary", provider: .gemini, secret: "AIzaSecret123")
        let transport = MockAITransport { request in
            let path = request.url?.path ?? ""
            if path.contains("gemini-2.5-flash:") {
                let errBody = #"{"error":{"message":"Model gemini-2.5-flash not found for AIzaSecret123"}}"#
                return (Data(errBody.utf8), 404)
            }
            let okBody = #"{"candidates":[{"content":{"parts":[{"text":"MODEL_FALLBACK_OK"}]}}]}"#
            return (Data(okBody.utf8), 200)
        }

        let client = AIFallbackClient(transport: transport)
        let result = try await client.complete(
            prompt: AIRequestPrompt(systemPrompt: "Sys", userPrompt: "Hi"),
            keys: [key],
            consentGranted: true
        )
        #expect(result.text == "MODEL_FALLBACK_OK")
        #expect(result.usedKeyLabel == "Gemini Primary")

        // Verify secret redaction in error message extractor
        let errData = Data(#"{"error":{"message":"Bad key AIzaSecret123"}}"#.utf8)
        let redacted = AIFallbackClient.extractErrorMessage(from: errData, secretToRedact: "AIzaSecret123")
        #expect(redacted == "Bad key [REDACTED]")
    }
}
