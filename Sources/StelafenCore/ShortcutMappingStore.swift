import Foundation

public enum AppShortcutAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case newMatch
    case flipBoard
    case undoMove
    case resignMatch
    case generatePieces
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
}

public final class ShortcutMappingStore: @unchecked Sendable {
    public static let storageKey = "stelafen.shortcutMappings"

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
        bindings[action]
    }

    public var allBindings: [AppShortcutAction: ShortcutBinding] {
        bindings
    }

    @discardableResult
    public func assign(_ binding: ShortcutBinding, to action: AppShortcutAction) -> ShortcutAssignmentResult {
        if let conflicting = bindings.first(where: { $0.key != action && $0.value == binding }) {
            return .conflict(existingAction: conflicting.key)
        }
        bindings[action] = binding
        persist()
        return .assigned
    }

    public func clear(action: AppShortcutAction) {
        bindings.removeValue(forKey: action)
        persist()
    }

    public func clearAll() {
        bindings.removeAll()
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(bindings) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
