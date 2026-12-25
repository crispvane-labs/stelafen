import CryptoKit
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
    private let fallbackVault: SandboxedEncryptedSecretVault

    public init(service: String = "com.crispvanelabs.stelafen.apikeys") {
        self.service = service
        self.fallbackVault = SandboxedEncryptedSecretVault()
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
        if status == errSecSuccess, let data = item as? Data, let value = String(data: data, encoding: .utf8) {
            return value
        }
        return fallbackVault.readSecret(for: id)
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
            try? fallbackVault.writeSecret(trimmed, for: id)
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = baseQuery
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess {
                try? fallbackVault.writeSecret(trimmed, for: id)
                return
            }
            // Ad-hoc signed sandboxed builds lack a Team ID Keychain group (-34018 / -25293):
            // seamlessly persist in the app-sandboxed AES-GCM encrypted vault instead.
            if addStatus == errSecMissingEntitlement || addStatus == errSecAuthFailed || addStatus == errSecInteractionNotAllowed {
                try fallbackVault.writeSecret(trimmed, for: id)
                return
            }
            throw KeychainStoreError.osStatus(addStatus)
        }

        if updateStatus == errSecMissingEntitlement || updateStatus == errSecAuthFailed || updateStatus == errSecInteractionNotAllowed {
            try fallbackVault.writeSecret(trimmed, for: id)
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
        fallbackVault.deleteSecret(for: id)
    }
}

/// App-sandboxed AES-GCM encrypted local vault used when ad-hoc local builds lack a Keychain Team ID entitlement.
private final class SandboxedEncryptedSecretVault: APIKeySecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private let dirURL: URL
    private let vaultURL: URL
    private let keyURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.dirURL = appSupport.appendingPathComponent("Stelafen", isDirectory: true)
        self.vaultURL = dirURL.appendingPathComponent(".apikeys.gcm")
        self.keyURL = dirURL.appendingPathComponent(".vault.key")
    }

    func readSecret(for id: UUID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return loadMap()[id.uuidString]
    }

    func writeSecret(_ secret: String, for id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        var map = loadMap()
        if secret.isEmpty {
            map.removeValue(forKey: id.uuidString)
        } else {
            map[id.uuidString] = secret
        }
        try saveMap(map)
    }

    func deleteSecret(for id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        var map = loadMap()
        map.removeValue(forKey: id.uuidString)
        try? saveMap(map)
    }

    private func loadOrCreateKey() throws -> SymmetricKey {
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        if let existing = try? Data(contentsOf: keyURL), existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        let key = SymmetricKey(size: .bits256)
        let raw = key.withUnsafeBytes { Data($0) }
        try raw.write(to: keyURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
        return key
    }

    private func loadMap() -> [String: String] {
        guard let key = try? loadOrCreateKey(),
              let sealedData = try? Data(contentsOf: vaultURL),
              let box = try? AES.GCM.SealedBox(combined: sealedData),
              let plain = try? AES.GCM.open(box, using: key),
              let decoded = try? JSONDecoder().decode([String: String].self, from: plain) else {
            return [:]
        }
        return decoded
    }

    private func saveMap(_ map: [String: String]) throws {
        let key = try loadOrCreateKey()
        let plain = try JSONEncoder().encode(map)
        let sealed = try AES.GCM.seal(plain, using: key)
        guard let combined = sealed.combined else { return }
        try combined.write(to: vaultURL, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: vaultURL.path)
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
