import AppKit
import StelafenCore
import SwiftUI

@MainActor
final class StelafenAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var reopenMainWindowAction: (() -> Void)?
    private var firstOpenedWindowTitles: Set<String> = []
    private var isApplyingSavedFrame: Bool = false

    func applicationWillTerminate(_ notification: Notification) {
        for window in NSApp.windows {
            persistWindowFrame(window)
        }
        UserDefaults.standard.synchronize()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        applyBundleAppIcon()
        NSApp.activate(ignoringOtherApps: true)
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                self?.configureWindowSizing(window)
            }
        }
        DispatchQueue.main.async {
            self.sortTopLevelMenuBarAlphabetically()
            self.configureAllWindowsSizing()
        }
    }

    private func applyBundleAppIcon() {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL) {
            NSApp.applicationIconImage = iconImage
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        sortTopLevelMenuBarAlphabetically()
        configureAllWindowsSizing()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            reopenMainWindowAction?()
        }
        return true
    }

    /// Ensures every resizable Stelafen window (Main, Settings, Match Reports, Generated Pieces, Help)
    /// can shrink freely vertically, never sits behind the Dock, and fits cleanly above the Dock
    /// top ledge when zooming (double-clicking the title bar).
    func configureAllWindowsSizing() {
        for window in NSApp.windows {
            configureWindowSizing(window)
        }
    }

    func configureWindowSizing(_ window: NSWindow) {
        guard window.styleMask.contains(.resizable), window.title != "About Stelafen", !window.title.isEmpty else { return }
        let isBestMoveWindow = (window.title == "Best Move Recommendations")
        let minH: CGFloat = (window.title == "Stelafen") ? 480 : (isBestMoveWindow ? 420 : 360)
        let minW: CGFloat = (window.title == "Stelafen") ? 420 : (isBestMoveWindow ? 320 : 620)
        window.minSize = NSSize(width: minW, height: minH)
        window.delegate = self

        // Restore previously saved user window size & monitor position across restarts/reboots
        if !firstOpenedWindowTitles.contains(window.title) {
            firstOpenedWindowTitles.insert(window.title)
            if let saved = WindowFrameStore.load(for: window.title) {
                let targetScreen = screenForSavedFrame(saved) ?? window.screen ?? NSScreen.main
                let visible = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
                let clamped = WindowFrameStore.clampedFrame(
                    saved,
                    visibleMinX: visible.minX,
                    visibleMinY: visible.minY,
                    visibleWidth: visible.width,
                    visibleHeight: visible.height,
                    minWidth: minW,
                    minHeight: minH
                )
                isApplyingSavedFrame = true
                window.setFrame(
                    NSRect(x: clamped.x, y: clamped.y, width: clamped.width, height: clamped.height),
                    display: true
                )
                isApplyingSavedFrame = false
                return
            }

            // No saved frame yet (first install): match main homepage window size (or sidebar size for Best Move Recommendations)
            if window.title != "Stelafen",
               let mainWindow = NSApp.windows.first(where: { $0.title == "Stelafen" }) {
                var targetFrame = window.frame
                if isBestMoveWindow {
                    targetFrame.size = NSSize(width: 360, height: mainWindow.frame.height)
                    targetFrame.origin = NSPoint(
                        x: mainWindow.frame.maxX - 360,
                        y: mainWindow.frame.origin.y
                    )
                } else {
                    targetFrame.size = mainWindow.frame.size
                    targetFrame.origin = mainWindow.frame.origin
                }
                isApplyingSavedFrame = true
                window.setFrame(targetFrame, display: true)
                isApplyingSavedFrame = false
            }
        }

        if let screen = window.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            var frame = window.frame
            var changed = false
            if frame.height > visible.height {
                frame.size.height = visible.height
                changed = true
            }
            if frame.minY < visible.minY {
                frame.origin.y = visible.minY
                changed = true
            }
            if frame.maxY > visible.maxY {
                frame.origin.y = visible.maxY - frame.height
                changed = true
            }
            if changed {
                isApplyingSavedFrame = true
                window.setFrame(frame, display: true)
                isApplyingSavedFrame = false
            }
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !isApplyingSavedFrame, let window = notification.object as? NSWindow else { return }
        persistWindowFrame(window)
    }

    func windowDidResize(_ notification: Notification) {
        guard !isApplyingSavedFrame, let window = notification.object as? NSWindow else { return }
        persistWindowFrame(window)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        persistWindowFrame(window)
        firstOpenedWindowTitles.remove(window.title)
    }

    private func persistWindowFrame(_ window: NSWindow) {
        guard window.styleMask.contains(.resizable),
              window.title != "About Stelafen",
              !window.title.isEmpty,
              window.frame.width >= 200,
              window.frame.height >= 200 else { return }
        let displayID = (window.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        let saved = PersistedWindowFrame(
            x: window.frame.origin.x,
            y: window.frame.origin.y,
            width: window.frame.size.width,
            height: window.frame.size.height,
            displayID: displayID
        )
        WindowFrameStore.save(saved, for: window.title)
    }

    private func screenForSavedFrame(_ saved: PersistedWindowFrame) -> NSScreen? {
        if let targetID = saved.displayID {
            if let match = NSScreen.screens.first(where: { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == targetID
            }) {
                return match
            }
        }
        let center = NSPoint(x: saved.x + saved.width / 2.0, y: saved.y + saved.height / 2.0)
        return NSScreen.screens.first(where: { $0.frame.contains(center) })
    }

    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? newFrame
        return visible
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
        .defaultSize(width: 960, height: 640)

        Window("Match Reports", id: "match-report") {
            MatchReportReaderView(appState: appState)
        }
        .defaultSize(width: 960, height: 640)

        Window("Best Move Recommendations", id: "best-move-recommendation") {
            BestMoveRecommendationView(appState: appState)
        }
        .defaultSize(width: 360, height: 640)

        Window("Generated Chess Pieces", id: "generated-pieces") {
            GeneratedPiecesLibraryView(appState: appState)
        }
        .defaultSize(width: 960, height: 640)

        Window("Search Help", id: "help-search") {
            SearchHelpView()
        }
        .defaultSize(width: 960, height: 640)

        Window("Features and Usage guide", id: HelpTopicID.featuresAndUsage.windowIdentifier) {
            HelpTopicWindowView(topic: .featuresAndUsage)
        }
        .defaultSize(width: 960, height: 640)

        Window("Legal & Licenses", id: HelpTopicID.legalAndLicenses.windowIdentifier) {
            HelpTopicWindowView(topic: .legalAndLicenses)
        }
        .defaultSize(width: 960, height: 640)

        Window("Privacy & Security", id: HelpTopicID.privacyAndSecurity.windowIdentifier) {
            HelpTopicWindowView(topic: .privacyAndSecurity)
        }
        .defaultSize(width: 960, height: 640)

        Window("Report a Concern", id: HelpTopicID.reportAConcern.windowIdentifier) {
            HelpTopicWindowView(topic: .reportAConcern)
        }
        .defaultSize(width: 960, height: 640)

        Window("Third Party Notices & Consent", id: HelpTopicID.thirdPartyNotices.windowIdentifier) {
            HelpTopicWindowView(topic: .thirdPartyNotices)
        }
        .defaultSize(width: 960, height: 640)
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

        // Route standard Settings... to our dedicated Settings window (all shortcuts unassigned by default)
        CommandGroup(replacing: .appSettings) {
            Button("Settings...") {
                openWindow(id: "settings")
            }
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .openSettings))
        }

        // Reopen main window from File -> New Window
        CommandGroup(replacing: .newItem) {
            Button("Show Main Window") {
                openWindow(id: "main")
            }
        }

        // View -> Hide/Show Sidebar toggle synced with titlebar sidebar button
        CommandGroup(replacing: .sidebar) {
            Button(appState.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar") {
                appState.toggleSidebar()
            }
        }

        // Game menu (alphabetized alongside Edit, File, Help, Settings, View, Window)
        CommandMenu("Game") {
            Button("New Match") {
                appState.startNewMatch()
                openWindow(id: "main")
            }
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .newMatch))

            Button(MonochromeButtonLabel.formatted("Flip Chessboard", isActive: appState.isBoardFlipped)) {
                appState.flipBoard()
            }
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .flipBoard))

            Button("Undo Last Move") {
                appState.undoLastMove()
            }
            .disabled(appState.board.turnRecords.isEmpty)
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .undoMove))

            Divider()

            Button("Best Move") {
                _ = appState.highlightBestMove()
            }
            .disabled(appState.board.status.isGameOver)
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .bestMove))

            Button("Make Best Move") {
                appState.makeBestMove()
            }
            .disabled(appState.board.status.isGameOver)
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .makeBestMove))

            Button("Best Move Recommendation") {
                openWindow(id: "best-move-recommendation")
                Task {
                    await appState.generateAndSaveBestMoveRecommendation()
                }
            }
            .disabled(appState.board.status.isGameOver || appState.isGeneratingBestMoveReport)
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .bestMoveRecommendation))

            Divider()

            Button("Generate Historical Pieces") {
                openWindow(id: "main")
                Task { await appState.generateHistoricalPieces() }
            }
            .disabled(appState.isGeneratingPieces)
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .generatePieces))

            Divider()

            Button("Open Match Reports...") {
                openWindow(id: "match-report")
            }
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .openMatchReport))

            Button("Generated Chess Pieces...") {
                appState.refreshSavedPieceSets()
                openWindow(id: "generated-pieces")
            }

            Button("Resign Match") {
                appState.resignCurrentSide()
            }
            .disabled(appState.board.status.isGameOver)
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .resignMatch))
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
            .optionalKeyboardShortcut(appState.keyboardShortcut(for: .searchHelp))

            Divider()

            ForEach(HelpTopicID.alphabeticalMenuItems) { topic in
                Button(topic.menuTitle) {
                    openWindow(id: topic.windowIdentifier)
                }
            }
        }
    }
}

private extension View {
    @ViewBuilder
    func optionalKeyboardShortcut(_ shortcut: KeyboardShortcut?) -> some View {
        if let shortcut {
            self.keyboardShortcut(shortcut)
        } else {
            self
        }
    }
}
