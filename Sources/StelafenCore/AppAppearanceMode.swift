import Foundation

public enum AppAppearanceMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case light = "light"
    case dark = "dark"
    case auto = "auto"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .light: return "Light mode"
        case .dark: return "Dark mode"
        case .auto: return "Auto mode"
        }
    }

    public func isDarkEffective(systemIsDark: Bool) -> Bool {
        switch self {
        case .light: return false
        case .dark: return true
        case .auto: return systemIsDark
        }
    }
}

public struct MonochromeColorSpec: Equatable, Sendable {
    public let hex: String

    public static let pureBlack = MonochromeColorSpec(hex: "#000000")
    public static let pureWhite = MonochromeColorSpec(hex: "#FFFFFF")

    public init(hex: String) {
        self.hex = hex
    }
}

public struct MonochromeButtonStyleSpec: Equatable, Sendable {
    public let background: MonochromeColorSpec
    public let foreground: MonochromeColorSpec
    public let outline: MonochromeColorSpec?
    public let showsTickPrefix: Bool
    public let cornerRadius: Double

    public static func resolve(isDarkMode: Bool, isSelectedOrActive: Bool) -> MonochromeButtonStyleSpec {
        if isDarkMode {
            if isSelectedOrActive {
                return MonochromeButtonStyleSpec(
                    background: .pureBlack,
                    foreground: .pureWhite,
                    outline: .pureWhite,
                    showsTickPrefix: true,
                    cornerRadius: 8.0
                )
            } else {
                return MonochromeButtonStyleSpec(
                    background: .pureWhite,
                    foreground: .pureBlack,
                    outline: nil,
                    showsTickPrefix: false,
                    cornerRadius: 8.0
                )
            }
        } else {
            if isSelectedOrActive {
                return MonochromeButtonStyleSpec(
                    background: .pureWhite,
                    foreground: .pureBlack,
                    outline: .pureBlack,
                    showsTickPrefix: true,
                    cornerRadius: 8.0
                )
            } else {
                return MonochromeButtonStyleSpec(
                    background: .pureBlack,
                    foreground: .pureWhite,
                    outline: nil,
                    showsTickPrefix: false,
                    cornerRadius: 8.0
                )
            }
        }
    }
}

public enum MonochromeButtonLabel {
    public static func formatted(_ title: String, isActive: Bool) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        if !isActive {
            return trimmed
        }
        if trimmed.hasPrefix("✓") {
            return trimmed
        }
        return "✓ \(trimmed)"
    }
}

public enum AppearancePreferences {
    public static let storageKey = "stelafen.appearanceMode"

    public static func load(from defaults: UserDefaults = .standard) -> AppAppearanceMode {
        guard let raw = defaults.string(forKey: storageKey),
              let mode = AppAppearanceMode(rawValue: raw) else {
            return .auto
        }
        return mode
    }

    public static func save(_ mode: AppAppearanceMode, to defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: storageKey)
    }
}

public enum SidebarPreferences {
    public static let storageKey = "stelafen.isSidebarVisible"

    public static func load(from defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: storageKey) == nil {
            return true
        }
        return defaults.bool(forKey: storageKey)
    }

    public static func save(_ isVisible: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(isVisible, forKey: storageKey)
    }
}

public enum BoardVisualPreferences {
    public static let showLegalMoveDotsKey = "stelafen.showLegalMoveDots"
    public static let showMoveDottedBordersKey = "stelafen.showMoveDottedBorders"
    public static let opponentNextMoveAsBlueKey = "stelafen.opponentNextMoveAsBlue"
    public static let opponentBlueDelaySecondsKey = "stelafen.opponentBlueDelaySeconds"
    public static let defaultOpponentBlueDelaySeconds: Double = 2.0

    public static func loadShowLegalMoveDots(from defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: showLegalMoveDotsKey) == nil {
            return true
        }
        return defaults.bool(forKey: showLegalMoveDotsKey)
    }

    public static func saveShowLegalMoveDots(_ show: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(show, forKey: showLegalMoveDotsKey)
    }

    public static func loadShowMoveDottedBorders(from defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: showMoveDottedBordersKey) == nil {
            return true
        }
        return defaults.bool(forKey: showMoveDottedBordersKey)
    }

    public static func saveShowMoveDottedBorders(_ show: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(show, forKey: showMoveDottedBordersKey)
    }

    public static func loadOpponentNextMoveAsBlue(from defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: opponentNextMoveAsBlueKey) == nil {
            return false
        }
        return defaults.bool(forKey: opponentNextMoveAsBlueKey)
    }

    public static func saveOpponentNextMoveAsBlue(_ enabled: Bool, to defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: opponentNextMoveAsBlueKey)
    }

    public static func loadOpponentBlueDelaySeconds(from defaults: UserDefaults = .standard) -> Double {
        guard defaults.object(forKey: opponentBlueDelaySecondsKey) != nil else {
            return defaultOpponentBlueDelaySeconds
        }
        let val = defaults.double(forKey: opponentBlueDelaySecondsKey)
        guard val.isFinite else { return defaultOpponentBlueDelaySeconds }
        return min(60.0, max(0.0, val))
    }

    public static func saveOpponentBlueDelaySeconds(_ seconds: Double, to defaults: UserDefaults = .standard) {
        let clamped = seconds.isFinite ? min(60.0, max(0.0, seconds)) : defaultOpponentBlueDelaySeconds
        defaults.set(clamped, forKey: opponentBlueDelaySecondsKey)
    }

    /// Strips any non-numeric characters while permitting digits `0-9` and at most one decimal point.
    public static func sanitizeNumericDelayInput(_ raw: String) -> String {
        var result = ""
        var hasDecimal = false
        for ch in raw {
            if ch.isASCII && ch.isNumber {
                result.append(ch)
            } else if ch == "." && !hasDecimal {
                hasDecimal = true
                result.append(ch)
            }
        }
        return result
    }
}

public struct PersistedWindowFrame: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double
    public let displayID: UInt32?

    public init(x: Double, y: Double, width: Double, height: Double, displayID: UInt32? = nil) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.displayID = displayID
    }
}

public enum WindowFrameStore {
    public static let storageKey = "stelafen.savedWindowFrames"

    public static func loadAll(from defaults: UserDefaults = .standard) -> [String: PersistedWindowFrame] {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: PersistedWindowFrame].self, from: data) else {
            return [:]
        }
        return decoded
    }

    public static func load(for windowKey: String, from defaults: UserDefaults = .standard) -> PersistedWindowFrame? {
        loadAll(from: defaults)[windowKey]
    }

    public static func save(_ frame: PersistedWindowFrame, for windowKey: String, to defaults: UserDefaults = .standard) {
        guard !windowKey.isEmpty, frame.width >= 100, frame.height >= 100 else { return }
        var all = loadAll(from: defaults)
        all[windowKey] = frame
        if let encoded = try? JSONEncoder().encode(all) {
            defaults.set(encoded, forKey: storageKey)
        }
    }

    /// Clamps a restored frame safely inside a display's visible area (above the Dock and below the menu bar)
    /// while respecting minimum dimensions.
    public static func clampedFrame(
        _ saved: PersistedWindowFrame,
        visibleMinX: Double,
        visibleMinY: Double,
        visibleWidth: Double,
        visibleHeight: Double,
        minWidth: Double,
        minHeight: Double
    ) -> PersistedWindowFrame {
        let clampedW = min(max(saved.width, minWidth), max(minWidth, visibleWidth))
        let clampedH = min(max(saved.height, minHeight), max(minHeight, visibleHeight))
        let maxX = visibleMinX + max(0, visibleWidth - clampedW)
        let maxY = visibleMinY + max(0, visibleHeight - clampedH)
        let clampedX = min(max(saved.x, visibleMinX), maxX)
        let clampedY = min(max(saved.y, visibleMinY), maxY)
        return PersistedWindowFrame(
            x: clampedX,
            y: clampedY,
            width: clampedW,
            height: clampedH,
            displayID: saved.displayID
        )
    }
}
