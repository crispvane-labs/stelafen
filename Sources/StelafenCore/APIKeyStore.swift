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

/// Internal seam allowing unit tests to verify Keychain-first / zero-duplication policy without touching real Keychain.
internal protocol KeychainBackend: Sendable {
    func copyMatching(service: String, account: String) -> (OSStatus, Data?)
    func update(service: String, account: String, data: Data) -> OSStatus
    func add(service: String, account: String, data: Data) -> OSStatus
    func delete(service: String, account: String) -> OSStatus
}

internal struct SystemKeychainBackend: KeychainBackend {
    func copyMatching(service: String, account: String) -> (OSStatus, Data?) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return (status, item as? Data)
    }

    func update(service: String, account: String, data: Data) -> OSStatus {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        return SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    }

    func add(service: String, account: String, data: Data) -> OSStatus {
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        return SecItemAdd(addQuery as CFDictionary, nil)
    }

    func delete(service: String, account: String) -> OSStatus {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        return SecItemDelete(query as CFDictionary)
    }
}

/// Keychain-first secret store with zero duplication:
/// - When macOS Keychain succeeds, any fallback vault copy for that key is immediately deleted.
/// - Only when Keychain is unavailable (e.g. ad-hoc signed local sandboxed builds returning
///   `errSecMissingEntitlement`, `errSecAuthFailed`, or `errSecInteractionNotAllowed`) does it
///   fall back to an owner-only (`0600`) AES-GCM encrypted sandbox vault.
public final class MacOSKeychainSecretStore: APIKeySecretStore {
    private let service: String
    private let backend: any KeychainBackend
    private let fallbackVault: SandboxedEncryptedSecretVault

    public convenience init(service: String = "com.crispvanelabs.stelafen.apikeys") {
        self.init(service: service, backend: SystemKeychainBackend(), vaultDirectory: nil)
    }

    internal init(
        service: String = "com.crispvanelabs.stelafen.apikeys",
        backend: any KeychainBackend,
        vaultDirectory: URL?
    ) {
        self.service = service
        self.backend = backend
        self.fallbackVault = SandboxedEncryptedSecretVault(directory: vaultDirectory)
    }

    private static func isKeychainUnavailable(_ status: OSStatus) -> Bool {
        status == errSecMissingEntitlement
            || status == errSecAuthFailed
            || status == errSecInteractionNotAllowed
    }

    public func readSecret(for id: UUID) -> String? {
        let (status, data) = backend.copyMatching(service: service, account: id.uuidString)
        if status == errSecSuccess, let data, let value = String(data: data, encoding: .utf8) {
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
        let updateStatus = backend.update(service: service, account: id.uuidString, data: data)
        if updateStatus == errSecSuccess {
            // Zero duplication: remove any prior fallback vault copy once Keychain succeeds.
            fallbackVault.deleteSecret(for: id)
            return
        }

        if updateStatus == errSecItemNotFound {
            let addStatus = backend.add(service: service, account: id.uuidString, data: data)
            if addStatus == errSecSuccess {
                fallbackVault.deleteSecret(for: id)
                return
            }
            if Self.isKeychainUnavailable(addStatus) {
                try fallbackVault.writeSecret(trimmed, for: id)
                return
            }
            throw KeychainStoreError.osStatus(addStatus)
        }

        if Self.isKeychainUnavailable(updateStatus) {
            try fallbackVault.writeSecret(trimmed, for: id)
            return
        }

        throw KeychainStoreError.osStatus(updateStatus)
    }

    public func deleteSecret(for id: UUID) {
        _ = backend.delete(service: service, account: id.uuidString)
        fallbackVault.deleteSecret(for: id)
    }
}

/// Owner-only (`0600` files, `0700` dir) app-sandboxed AES-GCM fallback vault used ONLY when
/// ad-hoc signed local builds lack a Keychain Team ID entitlement.
internal final class SandboxedEncryptedSecretVault: APIKeySecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private let dirURL: URL
    private let vaultURL: URL
    private let keyURL: URL

    init(directory: URL? = nil) {
        if let directory {
            self.dirURL = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.dirURL = appSupport.appendingPathComponent("Stelafen", isDirectory: true)
        }
        self.vaultURL = dirURL.appendingPathComponent(".apikeys.gcm")
        self.keyURL = dirURL.appendingPathComponent(".vault.key")
    }

    func readSecret(for id: UUID) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: vaultURL.path),
              FileManager.default.fileExists(atPath: keyURL.path) else {
            return nil
        }
        return loadMapIfReadable()?[id.uuidString]
    }

    func writeSecret(_ secret: String, for id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }

        var map: [String: String]
        if FileManager.default.fileExists(atPath: vaultURL.path) {
            if let existing = loadMapIfReadable() {
                map = existing
            } else {
                // Never silently destroy an unreadable vault; set it aside first
                let backupURL = dirURL.appendingPathComponent(".apikeys.gcm.corrupt.\(Int(Date().timeIntervalSince1970))")
                try? FileManager.default.moveItem(at: vaultURL, to: backupURL)
                map = [:]
            }
        } else {
            map = [:]
        }

        if secret.isEmpty {
            map.removeValue(forKey: id.uuidString)
        } else {
            map[id.uuidString] = secret
        }

        if map.isEmpty {
            try? FileManager.default.removeItem(at: vaultURL)
            try? FileManager.default.removeItem(at: keyURL)
            return
        }

        try saveMap(map)
    }

    func deleteSecret(for id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: vaultURL.path),
              var map = loadMapIfReadable() else {
            return
        }
        map.removeValue(forKey: id.uuidString)
        if map.isEmpty {
            try? FileManager.default.removeItem(at: vaultURL)
            try? FileManager.default.removeItem(at: keyURL)
        } else {
            try? saveMap(map)
        }
    }

    private func ensureOwnerOnlyDirectory() throws {
        try FileManager.default.createDirectory(
            at: dirURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
    }

    private func loadExistingKey() -> SymmetricKey? {
        guard let existing = try? Data(contentsOf: keyURL), existing.count == 32 else {
            return nil
        }
        return SymmetricKey(data: existing)
    }

    private func loadOrCreateKey() throws -> SymmetricKey {
        try ensureOwnerOnlyDirectory()
        if let existing = loadExistingKey() {
            return existing
        }
        let key = SymmetricKey(size: .bits256)
        let raw = key.withUnsafeBytes { Data($0) }
        try writeOwnerOnlyAtomically(raw, to: keyURL)
        return key
    }

    private func loadMapIfReadable() -> [String: String]? {
        guard let key = loadExistingKey(),
              let sealedData = try? Data(contentsOf: vaultURL),
              let box = try? AES.GCM.SealedBox(combined: sealedData),
              let plain = try? AES.GCM.open(box, using: key),
              let decoded = try? JSONDecoder().decode([String: String].self, from: plain) else {
            return nil
        }
        return decoded
    }

    private func saveMap(_ map: [String: String]) throws {
        let key = try loadOrCreateKey()
        let plain = try JSONEncoder().encode(map)
        let sealed = try AES.GCM.seal(plain, using: key)
        guard let combined = sealed.combined else { return }
        try writeOwnerOnlyAtomically(combined, to: vaultURL)
    }

    /// Creates temp file with 0600 permissions from the very first byte, writes data, then atomically replaces target.
    private func writeOwnerOnlyAtomically(_ data: Data, to destination: URL) throws {
        try ensureOwnerOnlyDirectory()
        let tmpURL = dirURL.appendingPathComponent(".tmp.\(UUID().uuidString)")
        let fd = open(tmpURL.path, O_WRONLY | O_CREAT | O_TRUNC, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { close(fd) }
        try data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var remaining = rawBuf.count
            var offset = 0
            while remaining > 0 {
                let written = write(fd, base.advanced(by: offset), remaining)
                if written < 0 {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                offset += written
                remaining -= written
            }
        }
        if rename(tmpURL.path, destination.path) != 0 {
            let err = errno
            try? FileManager.default.removeItem(at: tmpURL)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(err))
        }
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

/// Thread-safe manager for the ordered top-down fallback list of labeled API keys.
/// Only non-secret metadata (id, plain-text label, provider, priority order) is stored in UserDefaults;
/// secret API keys live strictly in the injected `APIKeySecretStore`.
public final class APIKeyManager: @unchecked Sendable {
    public static let metadataStorageKey = "stelafen.apiKeyMetadataList"

    private let lock = NSLock()
    private let defaults: UserDefaults
    private let secretStore: any APIKeySecretStore
    private var _entries: [APIKeyEntryMetadata]

    public var entries: [APIKeyEntryMetadata] {
        lock.lock()
        defer { lock.unlock() }
        return _entries
    }

    public init(
        defaults: UserDefaults = .standard,
        secretStore: any APIKeySecretStore = MacOSKeychainSecretStore()
    ) {
        self.defaults = defaults
        self.secretStore = secretStore
        if let data = defaults.data(forKey: Self.metadataStorageKey),
           let decoded = try? JSONDecoder().decode([APIKeyEntryMetadata].self, from: data),
           !decoded.isEmpty {
            self._entries = decoded
        } else {
            self._entries = [APIKeyEntryMetadata(label: "Primary AI Key", provider: .gemini)]
        }
    }

    @discardableResult
    public func addEntry(label: String = "", provider: AIProvider = .gemini) -> APIKeyEntryMetadata {
        lock.lock()
        defer { lock.unlock() }
        let nextIndex = _entries.count + 1
        let resolvedLabel = label.isEmpty ? "Fallback AI Key \(nextIndex)" : label
        let entry = APIKeyEntryMetadata(label: resolvedLabel, provider: provider)
        _entries.append(entry)
        persistMetadataLocked()
        return entry
    }

    public func updateLabel(_ label: String, for id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = _entries.firstIndex(where: { $0.id == id }) else { return }
        _entries[idx].label = label
        persistMetadataLocked()
    }

    public func updateProvider(_ provider: AIProvider, for id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = _entries.firstIndex(where: { $0.id == id }) else { return }
        _entries[idx].provider = provider
        persistMetadataLocked()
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
        lock.lock()
        defer { lock.unlock() }
        secretStore.deleteSecret(for: id)
        _entries.removeAll { $0.id == id }
        if _entries.isEmpty {
            _entries = [APIKeyEntryMetadata(label: "Primary AI Key", provider: .gemini)]
        }
        persistMetadataLocked()
    }

    public func moveUp(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = _entries.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        _entries.swapAt(idx, idx - 1)
        persistMetadataLocked()
    }

    public func moveDown(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let idx = _entries.firstIndex(where: { $0.id == id }), idx < _entries.count - 1 else { return }
        _entries.swapAt(idx, idx + 1)
        persistMetadataLocked()
    }

    public func resolvedFallbackChain() -> [ResolvedAPIKey] {
        let snapshot = entries
        return snapshot.compactMap { meta in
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

    private func persistMetadataLocked() {
        if let data = try? JSONEncoder().encode(_entries) {
            defaults.set(data, forKey: Self.metadataStorageKey)
        }
    }
}
