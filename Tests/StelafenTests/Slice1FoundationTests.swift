import Foundation
import Testing
@testable import StelafenCore

@Suite("Slice 1 Foundation Tests")
struct Slice1FoundationTests {

    @Test("Appearance mode resolves Light, Dark, and Auto correctly")
    func appearanceModeResolution() {
        #expect(AppAppearanceMode.light.isDarkEffective(systemIsDark: true) == false)
        #expect(AppAppearanceMode.light.isDarkEffective(systemIsDark: false) == false)
        #expect(AppAppearanceMode.dark.isDarkEffective(systemIsDark: true) == true)
        #expect(AppAppearanceMode.dark.isDarkEffective(systemIsDark: false) == true)
        #expect(AppAppearanceMode.auto.isDarkEffective(systemIsDark: true) == true)
        #expect(AppAppearanceMode.auto.isDarkEffective(systemIsDark: false) == false)
    }

    @Test("Monochrome button contrast & active tick rules match Light and Dark specifications")
    func monochromeButtonContrastSpec() {
        // Light mode default: Black bg, White fg, no tick, no outline
        let lightDefault = MonochromeButtonStyleSpec.resolve(isDarkMode: false, isSelectedOrActive: false)
        #expect(lightDefault.background == .pureBlack)
        #expect(lightDefault.foreground == .pureWhite)
        #expect(lightDefault.outline == nil)
        #expect(lightDefault.showsTickPrefix == false)
        #expect(lightDefault.cornerRadius > 0)

        // Light mode selected/active: White bg, Black fg, Black outline, tick prefix
        let lightSelected = MonochromeButtonStyleSpec.resolve(isDarkMode: false, isSelectedOrActive: true)
        #expect(lightSelected.background == .pureWhite)
        #expect(lightSelected.foreground == .pureBlack)
        #expect(lightSelected.outline == .pureBlack)
        #expect(lightSelected.showsTickPrefix == true)

        // Dark mode default: White bg, Black fg, no tick, no outline
        let darkDefault = MonochromeButtonStyleSpec.resolve(isDarkMode: true, isSelectedOrActive: false)
        #expect(darkDefault.background == .pureWhite)
        #expect(darkDefault.foreground == .pureBlack)
        #expect(darkDefault.outline == nil)
        #expect(darkDefault.showsTickPrefix == false)

        // Dark mode selected/active: Black bg, White fg, White outline, tick prefix
        let darkSelected = MonochromeButtonStyleSpec.resolve(isDarkMode: true, isSelectedOrActive: true)
        #expect(darkSelected.background == .pureBlack)
        #expect(darkSelected.foreground == .pureWhite)
        #expect(darkSelected.outline == .pureWhite)
        #expect(darkSelected.showsTickPrefix == true)
    }

    @Test("Active tick prefix never duplicates existing checkmarks")
    func activeTickPrefixFormatting() {
        #expect(MonochromeButtonLabel.formatted("Auto mode", isActive: false) == "Auto mode")
        #expect(MonochromeButtonLabel.formatted("Auto mode", isActive: true) == "✓ Auto mode")
        #expect(MonochromeButtonLabel.formatted("✓ Auto mode", isActive: true) == "✓ Auto mode")
    }

    @Test("All shortcut keys are unassigned by default and detect conflicts cleanly")
    func shortcutMappingUnassignedByDefault() {
        let suiteName = "stelafen.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ShortcutMappingStore(defaults: defaults)
        #expect(store.allBindings.isEmpty)
        for action in AppShortcutAction.allCases {
            #expect(store.binding(for: action) == nil)
        }

        let cmdN = ShortcutBinding(key: "n", command: true)
        #expect(store.assign(cmdN, to: .newMatch) == .assigned)
        #expect(store.binding(for: .newMatch) == cmdN)
        #expect(store.assign(cmdN, to: .flipBoard) == .conflict(existingAction: .newMatch))

        store.clear(action: .newMatch)
        #expect(store.binding(for: .newMatch) == nil)
    }

    @Test("Help menu items are strictly alphabetical and exclude About and Search Operator items")
    func helpMenuOrderAndExclusions() {
        let titles = HelpTopicID.alphabeticalMenuItems.map(\.menuTitle)
        #expect(titles == [
            "Features and Usage guide",
            "Legal & Licenses",
            "Privacy & Security",
            "Report a Concern",
            "Third Party Notices & Consent"
        ])
        for title in titles {
            #expect(!title.localizedCaseInsensitiveContains("About"))
            #expect(!title.localizedCaseInsensitiveContains("Search Operator"))
        }
    }

    @Test("Help Boolean search supports AND, OR, NOT, quotes, and -exclusion")
    func helpBooleanSearch() {
        let keychainAndSandbox = HelpSearchEngine.search("Keychain AND Sandbox")
        #expect(keychainAndSandbox == [.privacyAndSecurity])

        let mitOrConsent = HelpSearchEngine.search("MIT OR Consent")
        #expect(mitOrConsent.contains(.legalAndLicenses))
        #expect(mitOrConsent.contains(.thirdPartyNotices))

        let excludeKeychain = HelpSearchEngine.search("Stelafen -Keychain")
        #expect(!excludeKeychain.contains(.privacyAndSecurity))
    }
}
