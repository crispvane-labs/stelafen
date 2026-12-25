import Foundation
import Security

public protocol APIKeySecretStore: Sendable {
    func readSecret(for id: UUID) -> String?
    func writeSecret(_ secret: String, for id: UUID) throws
    func deleteSecret(for id: UUID)
}

public enum KeychainStoreError: Error, LocalizedError, Equatable, Sendable {
    case osStatus(Int32)

    public var errorDescription: String? {
        switch self {
        case .osStatus(let code):
            return "macOS Keychain operation failed (status \(code))."
        }
    }
}

public final class MacOSKeychainSecretStore: APIKeySecretStore {
    private let service: String

    public init(service: String = "com.crispvanelabs.stelafen.apikeys") {
        self.service = service
    }

    public func readSecret(for id: UUID) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    public func writeSecret(_ secret: String, for id: UUID) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            deleteSecret(for: id)
            return
        }

        let data = Data(trimmed.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]

        let updateAttrs: [String: Any] = [
            kSecValueData as String: data
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, updateAttrs as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw KeychainStoreError.osStatus(addStatus)
            }
            return
        }

        throw KeychainStoreError.osStatus(updateStatus)
    }

    public func deleteSecret(for id: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public final class InMemorySecretStore: APIKeySecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var secrets: [UUID: String] = [:]

    public init() {}

    public func readSecret(for id: UUID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return secrets[id]
    }

    public func writeSecret(_ secret: String, for id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            secrets.removeValue(forKey: id)
        } else {
            secrets[id] = trimmed
        }
    }

    public func deleteSecret(for id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        secrets.removeValue(forKey: id)
    }
}

public struct ResolvedAPIKey: Equatable, Sendable {
    public let id: UUID
    public let label: String
    public let provider: AIProvider
    public let secret: String

    public init(id: UUID, label: String, provider: AIProvider, secret: String) {
        self.id = id
        self.label = label
        self.provider = provider
        self.secret = secret
    }
}

/// Manages the ordered top-down fallback list of labeled API keys.
/// Only non-secret metadata (id, plain-text label, provider, priority order) is stored in UserDefaults;
/// secret API keys live strictly in the injected `APIKeySecretStore` (macOS Keychain in production).
public final class APIKeyManager: @unchecked Sendable {
    public static let metadataStorageKey = "stelafen.apiKeyMetadataList"

    private let defaults: UserDefaults
    private let secretStore: any APIKeySecretStore
    public private(set) var entries: [APIKeyEntryMetadata]

    public init(
        defaults: UserDefaults = .standard,
        secretStore: any APIKeySecretStore = MacOSKeychainSecretStore()
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        if let data = defaults.data(forKey: Self.metadataStorageKey),
           let decoded = try? JSONDecoder().decode([APIKeyEntryMetadata].self, from: data),
           !decoded.isEmpty {
            self.entries = decoded
        } else {
            // Start with one ready-to-fill row so the user immediately sees Label + API Key textboxes
            self.entries = [APIKeyEntryMetadata(label: "Primary AI Key", provider: .gemini)]
        }
    }

    @discardableResult
    public func addEntry(label: String = "", provider: AIProvider = .gemini) -> APIKeyEntryMetadata {
        let nextIndex = entries.count + 1
        let resolvedLabel = label.isEmpty ? "Fallback AI Key \(nextIndex)" : label
        let entry = APIKeyEntryMetadata(label: resolvedLabel, provider: provider)
        entries.append(entry)
        persistMetadata()
        return entry
    }

    public func updateLabel(_ label: String, for id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].label = label
        persistMetadata()
    }

    public func updateProvider(_ provider: AIProvider, for id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].provider = provider
        persistMetadata()
    }

    public func secret(for id: UUID) -> String {
        secretStore.readSecret(for: id) ?? ""
    }

    public func saveSecret(_ rawSecret: String, for id: UUID) throws {
        try secretStore.writeSecret(rawSecret, for: id)
        if let detected = AIProvider.detect(fromAPIKey: rawSecret) {
            updateProvider(detected, for: id)
        }
    }

    public func removeEntry(id: UUID) {
        secretStore.deleteSecret(for: id)
        entries.removeAll { $0.id == id }
        if entries.isEmpty {
            entries = [APIKeyEntryMetadata(label: "Primary AI Key", provider: .gemini)]
        }
        persistMetadata()
    }

    public func moveUp(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        entries.swapAt(idx, idx - 1)
        persistMetadata()
    }

    public func moveDown(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }), idx < entries.count - 1 else { return }
        entries.swapAt(idx, idx + 1)
        persistMetadata()
    }

    /// Returns all entries with non-empty secrets in strict top-down fallback priority order.
    public func resolvedFallbackChain() -> [ResolvedAPIKey] {
        entries.compactMap { meta in
            guard let secret = secretStore.readSecret(for: meta.id),
                  !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return ResolvedAPIKey(
                id: meta.id,
                label: meta.effectiveDisplayLabel,
                provider: meta.provider,
                secret: secret
            )
        }
    }

    private func persistMetadata() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: Self.metadataStorageKey)
        }
    }
}
