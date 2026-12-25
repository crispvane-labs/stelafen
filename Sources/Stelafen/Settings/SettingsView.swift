import AppKit
import StelafenCore
import SwiftUI

public struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState

    @State private var recordingAction: AppShortcutAction?
    @State private var conflictMessage: String?
    @State private var eventMonitor: Any?
    @State private var opponentDelayText: String = ""

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Settings")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(palette.primaryText)

                // 1. Switch Light/Dark modes (including Auto mode)
                sectionCard(title: "Switch Light/Dark modes", palette: palette) {
                    Text("Choose how Stelafen renders its pure monochrome interface. Auto mode follows macOS appearance live.")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)

                    HStack(spacing: 10) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            MonochromeActionButton(
                                mode.displayTitle,
                                isSelected: appState.appearanceMode == mode
                            ) {
                                appState.appearanceMode = mode
                            }
                        }
                    }
                }

                // 2. Board Display & Visual Aids
                sectionCard(title: "Board Display & Visual Aids", palette: palette) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Show Legal Move Dots")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("Show or hide the dots and capture rings on board squares indicating where the selected chess piece can legally move.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                        }
                        Spacer()
                        MonochromeActionButton(
                            appState.showLegalMoveDots ? "Move Dots Shown" : "Move Dots Hidden",
                            isSelected: appState.showLegalMoveDots
                        ) {
                            appState.showLegalMoveDots.toggle()
                        }
                    }

                    Divider()
                        .overlay(palette.border)

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Show Move Dotted Borders")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(palette.primaryText)
                            Text("Show or hide the four dotted borders around previous and next move squares for both players.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                        }
                        Spacer()
                        MonochromeActionButton(
                            appState.showMoveDottedBorders ? "Move Borders Shown" : "Move Borders Hidden",
                            isSelected: appState.showMoveDottedBorders
                        ) {
                            appState.showMoveDottedBorders.toggle()
                        }
                    }

                    Divider()
                        .overlay(palette.border)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Opponent Next Move as Blue")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(palette.primaryText)
                                Text("Turns the opponent's piece contrasting blue (keeping its monochrome outline) before it moves, and keeps it blue after moving.")
                                    .font(.system(size: 12))
                                    .foregroundStyle(palette.primaryText)
                            }
                            Spacer()
                            MonochromeActionButton(
                                "Opponent Next Move as Blue",
                                isSelected: appState.opponentNextMoveAsBlue
                            ) {
                                appState.opponentNextMoveAsBlue.toggle()
                            }
                        }

                        HStack(spacing: 8) {
                            Text("Wait before moving:")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.primaryText)

                            TextField("2", text: $opponentDelayText)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .frame(width: 68)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(palette.border, lineWidth: 1.5)
                                )
                                .onChange(of: opponentDelayText) { _, newValue in
                                    let sanitized = BoardVisualPreferences.sanitizeNumericDelayInput(newValue)
                                    if sanitized != newValue {
                                        opponentDelayText = sanitized
                                    }
                                    if let parsed = Double(sanitized) {
                                        appState.opponentBlueDelaySeconds = parsed
                                    }
                                }

                            Text("seconds")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.primaryText)

                            Spacer()
                        }
                    }
                }

                // 3. Launch app at Login
                sectionCard(title: "Launch app at Login", palette: palette) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Start Stelafen automatically when you sign in to macOS.")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.primaryText)
                            Text("Status: \(appState.launchAtLogin.statusNote)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(palette.primaryText)
                        }
                        Spacer()
                        MonochromeActionButton(
                            "Launch app at Login",
                            isSelected: appState.launchAtLogin.isEnabled
                        ) {
                            appState.launchAtLogin.toggle()
                        }
                    }
                }

                // 3. Shortcut Mapping (all unassigned by default)
                sectionCard(title: "Shortcut Mapping", palette: palette) {
                    Text("All shortcut keys are unassigned by default. Click any action button below, then press your preferred key combination to assign it.")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)

                    if let conflictMessage {
                        Text(conflictMessage)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.primaryText)
                            .padding(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(palette.border, lineWidth: 1)
                            )
                    }

                    let _ = appState.shortcutRevision
                    VStack(spacing: 8) {
                        ForEach(AppShortcutAction.allCases) { action in
                            HStack(spacing: 10) {
                                Text(action.title)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                Spacer()

                                let currentBinding = appState.shortcutStore.binding(for: action)
                                let isRecordingThis = recordingAction == action
                                let buttonLabel: String = {
                                    if isRecordingThis {
                                        return "Press keys... (Esc to cancel)"
                                    }
                                    return currentBinding?.displayString ?? "Unassigned — Click to Assign"
                                }()

                                MonochromeActionButton(
                                    buttonLabel,
                                    isSelected: isRecordingThis || currentBinding != nil
                                ) {
                                    startRecording(for: action)
                                }

                                if currentBinding != nil {
                                    MonochromeActionButton("Clear", isSelected: false) {
                                        appState.clearShortcut(for: action)
                                        conflictMessage = nil
                                    }
                                }
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        MonochromeActionButton("Reset All to Unassigned", isSelected: false) {
                            stopRecording()
                            appState.clearAllShortcuts()
                            conflictMessage = nil
                        }
                    }
                }

                // 4. Third-Party AI Consent (Guideline 5.1.2(i))
                sectionCard(title: "Third-Party AI Data Consent", palette: palette) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Off by default. When enabled, Stelafen sends only chess positions (FEN), move notation/durations/quality, and Country/Year prompts to whichever provider you configure below (Google Gemini, OpenAI, Anthropic, Groq, or OpenRouter).")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.primaryText)
                            Text("Calendar dates, wall-clock timestamps, and city/timezone codes stay local. Stelafen remains playable offline when disabled.")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                        }
                        Spacer()
                        MonochromeActionButton(
                            appState.aiDataConsentGranted ? "AI Sharing Enabled" : "Enable AI Sharing",
                            isSelected: appState.aiDataConsentGranted
                        ) {
                            appState.aiDataConsentGranted.toggle()
                        }
                    }
                }

                // 5. AI API Keys (Top-Down Fallback List)
                sectionCard(title: "AI API Keys (Top-Down Fallback)", palette: palette) {
                    APIKeyListView(appState: appState)
                }

                // 6. Match Report Save Folder (Documents / iCloud Drive / Google Drive / OneDrive)
                sectionCard(title: "Match Report Save Folder", palette: palette) {
                    Text("Timestamped Markdown match reports auto-save here when a match finishes. Choose Documents, iCloud Drive, Google Drive, OneDrive, or any folder.")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)

                    Text(appState.reportFolderManager.displayFolderPath)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .textSelection(.enabled)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1)
                        )

                    HStack(spacing: 10) {
                        MonochromeActionButton("Choose Report Folder...") {
                            appState.reportFolderManager.chooseCustomFolder()
                            appState.refreshSavedPieceSets()
                        }
                        if appState.reportFolderManager.isUsingCustomFolder {
                            MonochromeActionButton("Reset to Documents") {
                                appState.reportFolderManager.resetToDefaultFolder()
                                appState.refreshSavedPieceSets()
                            }
                        }
                        MonochromeActionButton("Open Folder in Finder") {
                            appState.reportFolderManager.revealActiveFolderInFinder()
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(palette.windowBackground)
        .frame(minWidth: 680, minHeight: 360)
        .onAppear {
            let val = appState.opponentBlueDelaySeconds
            opponentDelayText = (val.rounded() == val) ? String(Int(val)) : String(val)
        }
        .onDisappear {
            if opponentDelayText.trimmingCharacters(in: .whitespaces).isEmpty {
                appState.opponentBlueDelaySeconds = BoardVisualPreferences.defaultOpponentBlueDelaySeconds
                opponentDelayText = "2"
            }
            stopRecording()
        }
    }

    @ViewBuilder
    private func sectionCard<Content: View>(
        title: String,
        palette: MonochromeColors,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(palette.primaryText)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.windowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1.5)
        )
    }

    private func startRecording(for action: AppShortcutAction) {
        stopRecording()
        recordingAction = action
        conflictMessage = nil

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape
                stopRecording()
                return nil
            }
            guard let chars = event.charactersIgnoringModifiers?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !chars.isEmpty else {
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            let binding = ShortcutBinding(
                key: chars,
                command: flags.contains(.command),
                shift: flags.contains(.shift),
                option: flags.contains(.option),
                control: flags.contains(.control)
            )
            let result = appState.assignShortcut(binding, to: action)
            switch result {
            case .assigned:
                conflictMessage = nil
            case .conflict(let existing):
                conflictMessage = "\(binding.displayString) is already assigned to \(existing.title). Clear it first or choose another shortcut."
            case .invalid(let reason):
                conflictMessage = reason
            }
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
        recordingAction = nil
    }
}
