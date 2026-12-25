import StelafenCore
import SwiftUI

public struct MainShellView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @Bindable var appState: AppState
    private let onRegisterReopen: ((@escaping () -> Void) -> Void)?

    public init(appState: AppState, onRegisterReopen: ((@escaping () -> Void) -> Void)? = nil) {
        self.appState = appState
        self.onRegisterReopen = onRegisterReopen
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        HStack(spacing: 20) {
            // Left: Interactive Four-Rounded-Corner Pure Monochrome Chessboard
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Stelafen")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text(statusHeadline)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1.5)
                        )
                }

                ChessBoardView(appState: appState)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(minWidth: 320, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right: Scrollable Inspector Sidebar (toggleable from titlebar sidebar button)
            if appState.isSidebarVisible {
                VStack(spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Match Controls")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(palette.primaryText)

                            // Adaptive skill & opponent mode selector
                            let _ = appState.skillProfileRevision
                            let profile = appState.skillManager.profile
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    MonochromeActionButton(
                                        "Play White",
                                        isSelected: appState.isAIOpponentEnabled && appState.userSide == .white,
                                        fullWidth: true
                                    ) {
                                        appState.startNewMatch(userSide: .white, vsAI: true)
                                    }
                                    MonochromeActionButton(
                                        "Play Black",
                                        isSelected: appState.isAIOpponentEnabled && appState.userSide == .black,
                                        fullWidth: true
                                    ) {
                                        appState.startNewMatch(userSide: .black, vsAI: true)
                                    }
                                    MonochromeActionButton(
                                        "2P Local",
                                        isSelected: !appState.isAIOpponentEnabled,
                                        fullWidth: true
                                    ) {
                                        appState.startNewMatch(vsAI: false)
                                    }
                                }

                                if appState.isAIOpponentEnabled {
                                    Text("Adaptive Target: ~\(profile.nextOpponentTargetElo) Elo (Last Match: \(profile.lastMatchEstimatedElo))")
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(palette.primaryText)
                                    if appState.isAIThinking {
                                        Text("AI opponent thinking...")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(palette.primaryText)
                                    } else if let source = appState.lastOpponentMoveSource {
                                        Text("Last reply: \(source)")
                                            .font(.system(size: 10))
                                            .foregroundStyle(palette.primaryText)
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                MonochromeActionButton("New Match", fullWidth: true) {
                                    appState.startNewMatch()
                                }
                                MonochromeActionButton("Flip Board", isSelected: appState.isBoardFlipped, fullWidth: true) {
                                    appState.flipBoard()
                                }
                            }

                            HStack(spacing: 8) {
                                MonochromeActionButton("Undo", fullWidth: true) {
                                    appState.undoLastMove()
                                }
                                .disabled(appState.board.turnRecords.isEmpty)

                                MonochromeActionButton("Resign", fullWidth: true) {
                                    appState.resignCurrentSide()
                                }
                                .disabled(appState.board.status.isGameOver)
                            }

                            HStack(spacing: 8) {
                                MonochromeActionButton(
                                    "Best Move",
                                    isSelected: appState.highlightedBestMove != nil,
                                    fullWidth: true
                                ) {
                                    _ = appState.highlightBestMove()
                                }
                                .disabled(appState.board.status.isGameOver)

                                MonochromeActionButton("Make Best Move", fullWidth: true) {
                                    appState.makeBestMove()
                                }
                                .disabled(appState.board.status.isGameOver)
                            }

                            MonochromeActionButton(
                                appState.isGeneratingBestMoveReport ? "Analyzing Best Move..." : "Best Move Recommendation",
                                isSelected: appState.isGeneratingBestMoveReport,
                                fullWidth: true
                            ) {
                                openWindow(id: "best-move-recommendation")
                                Task {
                                    await appState.generateAndSaveBestMoveRecommendation()
                                }
                            }
                            .disabled(appState.board.status.isGameOver || appState.isGeneratingBestMoveReport)

                            if let best = appState.highlightedBestMove {
                                Text("Best Move (\(best.side.displayName)): \(best.san) · \(best.winStats.inlineSummary)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.primaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Divider()
                                .overlay(palette.border)

                            HStack {
                                Text("Turn-by-Turn Log")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(palette.primaryText)
                                Spacer()
                                Text("\(appState.board.turnRecords.count) plies")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                            }

                            ScrollViewReader { proxy in
                                ScrollView {
                                    if appState.board.turnRecords.isEmpty {
                                        Text("Make a move on the chessboard to begin recording turn notation, timestamps, city timezone, and inter-turn duration.")
                                            .font(.system(size: 12))
                                            .foregroundStyle(palette.primaryText)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(10)
                                    } else {
                                        LazyVStack(alignment: .leading, spacing: 6) {
                                            ForEach(appState.board.turnRecords) { record in
                                                VStack(alignment: .leading, spacing: 2) {
                                                    HStack {
                                                        Text("\(record.moveNumber). \(record.side == .white ? "W" : "B") \(record.san)")
                                                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                                                            .foregroundStyle(palette.primaryText)
                                                        Spacer()
                                                        Text("+\(TurnClockFormatter.formattedDuration(record.durationSeconds))")
                                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                                            .foregroundStyle(palette.primaryText)
                                                    }
                                                    Text("\(record.dateString) \(record.timeString) · \(record.cityTimezoneCode)")
                                                        .font(.system(size: 10, design: .monospaced))
                                                        .foregroundStyle(palette.primaryText)
                                                }
                                                .padding(8)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .strokeBorder(palette.border, lineWidth: 1)
                                                )
                                                .id(record.id)
                                            }
                                        }
                                        .padding(8)
                                    }
                                }
                                .frame(minHeight: 110, maxHeight: 220)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(palette.border, lineWidth: 1.5)
                                )
                                .onChange(of: appState.board.turnRecords.count) { _, _ in
                                    if let lastID = appState.board.turnRecords.last?.id {
                                        proxy.scrollTo(lastID, anchor: .bottom)
                                    }
                                }
                            }

                            if let reportMsg = appState.reportStatusMessage {
                                Text(reportMsg)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.primaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Divider()
                                .overlay(palette.border)

                            PieceGeneratorPanel(appState: appState)
                        }
                        .padding(14)
                    }

                    Divider()
                        .overlay(palette.border)

                    HStack(spacing: 8) {
                        MonochromeActionButton("Match Report", fullWidth: true) {
                            openWindow(id: "match-report")
                        }
                        MonochromeActionButton("Settings", fullWidth: true) {
                            openWindow(id: "settings")
                        }
                        MonochromeActionButton("Help", fullWidth: true) {
                            openWindow(id: "help-search")
                        }
                    }
                    .padding(12)
                }
                .frame(width: 340)
                .frame(maxHeight: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1.5)
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(16)
        .frame(minWidth: appState.isSidebarVisible ? 760 : 420, minHeight: 480)
        .background(palette.windowBackground)
        .animation(.easeInOut(duration: 0.18), value: appState.isSidebarVisible)
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        appState.toggleSidebar()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                }
                .help(appState.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")
                .accessibilityLabel(appState.isSidebarVisible ? "Hide Sidebar" : "Show Sidebar")
            }
        }
        .onAppear {
            onRegisterReopen? {
                openWindow(id: "main")
            }
        }
    }

    private var statusHeadline: String {
        if appState.board.status.isGameOver {
            return appState.board.status.displayText
        }
        let turn = "\(appState.board.sideToMove.displayName) to move"
        if appState.board.isInCheck(side: appState.board.sideToMove) {
            return "\(turn) — Check!"
        }
        return turn
    }
}
