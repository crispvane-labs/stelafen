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
