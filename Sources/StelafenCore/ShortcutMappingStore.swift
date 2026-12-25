import Foundation

public enum AppShortcutAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case newMatch
    case flipBoard
    case undoMove
    case resignMatch
    case generatePieces
    case bestMove
    case makeBestMove
    case bestMoveRecommendation
    case openMatchReport
    case openSettings
    case searchHelp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .newMatch: return "New Match"
        case .flipBoard: return "Flip Chessboard"
        case .undoMove: return "Undo Last Move"
        case .resignMatch: return "Resign Match"
        case .generatePieces: return "Generate Historical Pieces"
        case .bestMove: return "Best Move"
        case .makeBestMove: return "Make Best Move"
        case .bestMoveRecommendation: return "Best Move Recommendation"
        case .openMatchReport: return "Open Match Report"
        case .openSettings: return "Open Settings"
        case .searchHelp: return "Search Help"
        }
    }
}

public struct ShortcutBinding: Codable, Equatable, Hashable, Sendable {
    public let key: String
    public let command: Bool
    public let shift: Bool
    public let option: Bool
    public let control: Bool

    public init(
        key: String,
        command: Bool = false,
        shift: Bool = false,
        option: Bool = false,
        control: Bool = false
    ) {
        self.key = key.uppercased()
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    public var displayString: String {
        var parts: [String] = []
        if control { parts.append("⌃") }
        if option { parts.append("⌥") }
        if shift { parts.append("⇧") }
        if command { parts.append("⌘") }
        parts.append(key)
        return parts.joined()
    }
}

public enum ShortcutAssignmentResult: Equatable, Sendable {
    case assigned
    case conflict(existingAction: AppShortcutAction)
    case invalid(reason: String)
}

public final class ShortcutMappingStore: @unchecked Sendable {
    public static let storageKey = "stelafen.shortcutMappings"
    private static let reservedCommandKeys: Set<String> = ["Q", "W", "H", "M", "C", "V", "X", "A", "Z"]

    private let lock = NSLock()
    private let defaults: UserDefaults
    private var bindings: [AppShortcutAction: ShortcutBinding]

    /// All shortcut keys are intentionally unassigned (`[:]`) by default.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([AppShortcutAction: ShortcutBinding].self, from: data) {
            self.bindings = decoded
        } else {
            self.bindings = [:]
        }
    }

    public func binding(for action: AppShortcutAction) -> ShortcutBinding? {
        lock.lock()
        defer { lock.unlock() }
        return bindings[action]
    }

    public var allBindings: [AppShortcutAction: ShortcutBinding] {
        lock.lock()
        defer { lock.unlock() }
        return bindings
    }

    @discardableResult
    public func assign(_ binding: ShortcutBinding, to action: AppShortcutAction) -> ShortcutAssignmentResult {
        guard binding.command || binding.control || binding.option else {
            return .invalid(reason: "Shortcuts must include ⌘, ⌃, or ⌥ so typing in textboxes is never interrupted.")
        }
        guard binding.key.count == 1,
              let scalar = binding.key.unicodeScalars.first,
              scalar.isASCII,
              !CharacterSet.controlCharacters.contains(scalar) else {
            return .invalid(reason: "Please press a single printable key with a modifier.")
        }
        if binding.command && !binding.shift && !binding.option && !binding.control
            && Self.reservedCommandKeys.contains(binding.key) {
            return .invalid(reason: "\(binding.displayString) is reserved by macOS. Choose another combination.")
        }

        lock.lock()
        defer { lock.unlock() }
        if let conflicting = bindings.first(where: { $0.key != action && $0.value == binding }) {
            return .conflict(existingAction: conflicting.key)
        }
        bindings[action] = binding
        persistLocked()
        return .assigned
    }

    public func clear(action: AppShortcutAction) {
        lock.lock()
        defer { lock.unlock() }
        bindings.removeValue(forKey: action)
        persistLocked()
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        bindings.removeAll()
        persistLocked()
    }

    private func persistLocked() {
        if let data = try? JSONEncoder().encode(bindings) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
