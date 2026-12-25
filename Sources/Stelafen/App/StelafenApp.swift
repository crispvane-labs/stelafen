import AppKit
import StelafenCore
import SwiftUI

@MainActor
final class StelafenAppDelegate: NSObject, NSApplicationDelegate {
    var reopenMainWindowAction: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            self.sortTopLevelMenuBarAlphabetically()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        sortTopLevelMenuBarAlphabetically()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            reopenMainWindowAction?()
        }
        return true
    }

    /// Enforces alphabetical ordering of all top-level menu bar headers immediately after the
    /// OS-mandatory application menu ("Stelafen"), e.g.: Edit, File, Game, Help, Settings, View, Window.
    func sortTopLevelMenuBarAlphabetically() {
        guard let mainMenu = NSApp.mainMenu, mainMenu.items.count > 2 else { return }
        let appMenuItem = mainMenu.items[0]
        let sortableItems = Array(mainMenu.items.dropFirst())
        let sorted = sortableItems.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        }

        let currentTitles = sortableItems.map(\.title)
        let sortedTitles = sorted.map(\.title)
        guard currentTitles != sortedTitles else { return }

        mainMenu.removeAllItems()
        mainMenu.addItem(appMenuItem)
        for item in sorted {
            mainMenu.addItem(item)
        }
    }
}

@main
struct StelafenApp: App {
    @NSApplicationDelegateAdaptor(StelafenAppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        Window("Stelafen", id: "main") {
            MainShellView(appState: appState) { reopen in
                appDelegate.reopenMainWindowAction = reopen
            }
            .onAppear {
                appState.applyAppearance()
                appDelegate.sortTopLevelMenuBarAlphabetically()
            }
        }
        .defaultSize(width: 960, height: 640)
        .commands {
            StelafenMenuCommands(appState: appState, appDelegate: appDelegate)
        }

        Window("About Stelafen", id: "about") {
            AboutStelafenView()
        }
        .windowResizability(.contentSize)

        Window("Settings", id: "settings") {
            SettingsView(appState: appState)
        }
        .defaultSize(width: 840, height: 680)

        Window("Match Reports", id: "match-report") {
            MatchReportReaderView(appState: appState)
        }
        .defaultSize(width: 920, height: 600)

        Window("Generated Chess Pieces", id: "generated-pieces") {
            GeneratedPiecesLibraryView(appState: appState)
        }
        .defaultSize(width: 780, height: 560)

        Window("Search Help", id: "help-search") {
            SearchHelpView()
        }
        .defaultSize(width: 720, height: 500)

        Window("Features and Usage guide", id: HelpTopicID.featuresAndUsage.windowIdentifier) {
            HelpTopicWindowView(topic: .featuresAndUsage)
        }
        .defaultSize(width: 580, height: 420)

        Window("Legal & Licenses", id: HelpTopicID.legalAndLicenses.windowIdentifier) {
            HelpTopicWindowView(topic: .legalAndLicenses)
        }
        .defaultSize(width: 580, height: 420)

        Window("Privacy & Security", id: HelpTopicID.privacyAndSecurity.windowIdentifier) {
            HelpTopicWindowView(topic: .privacyAndSecurity)
        }
        .defaultSize(width: 580, height: 420)

        Window("Report a Concern", id: HelpTopicID.reportAConcern.windowIdentifier) {
            HelpTopicWindowView(topic: .reportAConcern)
        }
        .defaultSize(width: 580, height: 420)

        Window("Third Party Notices & Consent", id: HelpTopicID.thirdPartyNotices.windowIdentifier) {
            HelpTopicWindowView(topic: .thirdPartyNotices)
        }
        .defaultSize(width: 580, height: 420)
    }
}

struct StelafenMenuCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Bindable var appState: AppState
    let appDelegate: StelafenAppDelegate

    var body: some Commands {
        // Place "About Stelafen" under the <Stelafen> app menu (never inside Help on macOS)
        CommandGroup(replacing: .appInfo) {
            Button("About Stelafen") {
                openWindow(id: "about")
            }
        }

        // Route standard Settings... to our dedicated Settings window (no default shortcut assigned)
        CommandGroup(replacing: .appSettings) {
            Button("Settings...") {
                openWindow(id: "settings")
            }
        }

        // Reopen main window from File -> New Window
        CommandGroup(replacing: .newItem) {
            Button("Show Main Window") {
                openWindow(id: "main")
            }
        }

        // Game menu (alphabetized alongside Edit, File, Help, Settings, View, Window)
        CommandMenu("Game") {
            Button("New Match") {
                appState.startNewMatch()
                openWindow(id: "main")
            }

            Button(MonochromeButtonLabel.formatted("Flip Chessboard", isActive: appState.isBoardFlipped)) {
                appState.flipBoard()
            }

            Button("Undo Last Move") {
                appState.undoLastMove()
            }
            .disabled(appState.board.turnRecords.isEmpty)

            Divider()

            Button("Open Match Reports...") {
                openWindow(id: "match-report")
            }

            Button("Generated Chess Pieces...") {
                appState.refreshSavedPieceSets()
                openWindow(id: "generated-pieces")
            }

            Button("Resign Match") {
                appState.resignCurrentSide()
            }
            .disabled(appState.board.status.isGameOver)
        }

        // Single-instance Settings menu on the same menu bar row as Help
        CommandMenu("Settings") {
            Menu("Switch Light/Dark modes") {
                ForEach(AppAppearanceMode.allCases) { mode in
                    Button(MonochromeButtonLabel.formatted(mode.displayTitle, isActive: appState.appearanceMode == mode)) {
                        appState.appearanceMode = mode
                    }
                }
            }

            Button(MonochromeButtonLabel.formatted("Launch app at Login", isActive: appState.launchAtLogin.isEnabled)) {
                appState.launchAtLogin.toggle()
            }

            Button("Shortcut Mapping...") {
                openWindow(id: "settings")
            }

            Divider()

            Button("Open Settings Window...") {
                openWindow(id: "settings")
            }
        }

        // Standardized Help menu: Search Help fixed at top, followed alphabetically by required topics
        // Never includes "About", "Insert Search Operator", or "Search Operator & Command Reference"
        CommandGroup(replacing: .help) {
            Button("Search Help") {
                openWindow(id: "help-search")
            }

            Divider()

            ForEach(HelpTopicID.alphabeticalMenuItems) { topic in
                Button(topic.menuTitle) {
                    openWindow(id: topic.windowIdentifier)
                }
            }
        }
    }
}
