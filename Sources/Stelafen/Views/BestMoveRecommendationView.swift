import AppKit
import StelafenCore
import SwiftUI

public struct BestMoveRecommendationView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState
    @State private var copiedFeedback: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)
        let activeCandidate = appState.latestBestMoveReport?.analysis.bestCandidate ?? appState.highlightedBestMove

        VStack(alignment: .leading, spacing: 12) {
            // Header + Dynamic Best Move & Win/Loss % Summary
            VStack(alignment: .leading, spacing: 6) {
                Text("Best Move Recommendations")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(palette.primaryText)

                if let candidate = activeCandidate {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("Best Move: \(candidate.san)")
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                            Text("(\(candidate.side.displayName) · \(candidate.formattedWhiteScore))")
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.primaryText)
                        }
                        Text(candidate.winStats.inlineSummary)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1.5)
                    )
                }

                Text("Folder: \(appState.reportFolderManager.displayBestMoveFolderPath)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(palette.primaryText)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            // Action Controls (including Choose Folder)
            HStack(spacing: 8) {
                MonochromeActionButton("Choose Folder", fullWidth: true) {
                    appState.reportFolderManager.chooseBestMoveFolder()
                }

                MonochromeActionButton(
                    appState.isGeneratingBestMoveReport ? "Analyzing..." : "Refresh",
                    isSelected: appState.isGeneratingBestMoveReport,
                    fullWidth: true
                ) {
                    Task {
                        await appState.generateAndSaveBestMoveRecommendation()
                    }
                }
                .disabled(appState.isGeneratingBestMoveReport || appState.board.status.isGameOver)
            }

            HStack(spacing: 8) {
                MonochromeActionButton("Open Folder", fullWidth: true) {
                    appState.reportFolderManager.revealBestMoveFolderInFinder()
                }

                MonochromeActionButton(
                    copiedFeedback ? "Copied" : "Copy Markdown",
                    isSelected: copiedFeedback,
                    fullWidth: true
                ) {
                    guard let md = appState.latestBestMoveReport?.markdown, !md.isEmpty else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(md, forType: .string)
                    copiedFeedback = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copiedFeedback = false
                    }
                }
                .disabled(appState.latestBestMoveReport == nil)
            }

            if let status = appState.bestMoveStatusMessage ?? appState.reportFolderManager.bestMoveFolderStatusMessage {
                Text(status)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1)
                    )
            }

            // Vertically Scrollable Rendered Markdown Grandmaster Report
            ScrollView {
                if appState.isGeneratingBestMoveReport && appState.latestBestMoveReport == nil {
                    Text("Calculating Grandmaster Best Move recommendation...")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                } else if let report = appState.latestBestMoveReport {
                    RenderedMarkdownView(markdown: report.markdown)
                        .padding(12)
                } else {
                    Text("Click \"Best Move Recommendation\" or \"Refresh\" to generate and auto-save a 5-section Grandmaster analysis for the current player.")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1.5)
            )
        }
        .padding(14)
        .background(palette.windowBackground)
        .frame(minWidth: 320, minHeight: 420)
    }
}
