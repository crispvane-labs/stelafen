import AppKit
import StelafenCore
import SwiftUI

public struct MatchReportReaderView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState

    @State private var savedReportURLs: [URL] = []
    @State private var selectedURL: URL?
    @State private var displayedMarkdown: String = ""
    @State private var copiedFeedback: Bool = false

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        VStack(alignment: .leading, spacing: 14) {
            // Top bar: Title + Save Folder Controls
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Match Reports")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Text("Save folder: \(appState.reportFolderManager.displayFolderPath)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                MonochromeActionButton("Choose Report Folder...") {
                    appState.reportFolderManager.chooseCustomFolder()
                    appState.refreshSavedPieceSets()
                    refreshSavedReports()
                }

                if appState.reportFolderManager.isUsingCustomFolder {
                    MonochromeActionButton("Reset to Documents") {
                        appState.reportFolderManager.resetToDefaultFolder()
                        appState.refreshSavedPieceSets()
                        refreshSavedReports()
                    }
                }

                MonochromeActionButton(
                    appState.isGeneratingReport ? "Generating..." : "Generate Current Match Report",
                    isSelected: appState.isGeneratingReport
                ) {
                    Task {
                        await appState.generateAndSaveCurrentMatchReport()
                        refreshSavedReports(selectLatest: true)
                    }
                }
                .disabled(appState.isGeneratingReport || appState.board.turnRecords.isEmpty)
            }

            if let status = appState.reportStatusMessage ?? appState.reportFolderManager.folderStatusMessage {
                Text(status)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.primaryText)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1)
                    )
            }

            HStack(alignment: .top, spacing: 14) {
                // Left column: Saved .md reports list
                VStack(alignment: .leading, spacing: 8) {
                    Text("Saved Reports (.md)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.primaryText)

                    ScrollView {
                        if savedReportURLs.isEmpty {
                            Text("No saved Markdown reports in this folder yet. Finish a match or click \"Generate Current Match Report\".")
                                .font(.system(size: 12))
                                .foregroundStyle(palette.primaryText)
                                .padding(10)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 6) {
                                ForEach(savedReportURLs, id: \.self) { url in
                                    MonochromeActionButton(
                                        url.lastPathComponent,
                                        isSelected: selectedURL == url,
                                        fullWidth: true
                                    ) {
                                        selectReport(url)
                                    }
                                }
                            }
                            .padding(6)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1.5)
                    )

                    MonochromeActionButton("Open Folder in Finder", fullWidth: true) {
                        appState.reportFolderManager.revealActiveFolderInFinder()
                    }
                }
                .frame(width: 280)

                // Right column: Monochrome Markdown Reader
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(selectedURL?.lastPathComponent ?? "Report Preview")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()

                        if let url = selectedURL {
                            MonochromeActionButton("Reveal in Finder") {
                                appState.reportFolderManager.revealInFinder(url)
                            }
                        }

                        MonochromeActionButton(copiedFeedback ? "Copied" : "Copy Markdown", isSelected: copiedFeedback) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(displayedMarkdown, forType: .string)
                            copiedFeedback = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                copiedFeedback = false
                            }
                        }
                        .disabled(displayedMarkdown.isEmpty)
                    }

                    ScrollView {
                        if displayedMarkdown.isEmpty {
                            Text("Select a saved Markdown report on the left or complete a match to view the AI coaching report.")
                                .font(.system(size: 13))
                                .foregroundStyle(palette.primaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(14)
                        } else {
                            RenderedMarkdownView(markdown: displayedMarkdown)
                                .padding(16)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(palette.border, lineWidth: 1.5)
                    )
                }
            }
        }
        .padding(20)
        .background(palette.windowBackground)
        .frame(minWidth: 740, minHeight: 360)
        .onAppear {
            refreshSavedReports(selectLatest: true)
        }
        .onChange(of: appState.latestGeneratedReport?.filename) { _, _ in
            refreshSavedReports(selectLatest: true)
        }
    }

    private func refreshSavedReports(selectLatest: Bool = false) {
        savedReportURLs = appState.reportFolderManager.listSavedReports()
        if selectLatest, let lastURL = appState.reportFolderManager.lastSavedReportURL, savedReportURLs.contains(lastURL) {
            selectReport(lastURL)
        } else if let first = savedReportURLs.first {
            selectReport(first)
        } else if let latest = appState.latestGeneratedReport {
            selectedURL = nil
            displayedMarkdown = latest.markdown
        } else {
            selectedURL = nil
            displayedMarkdown = ""
        }
    }

    private func selectReport(_ url: URL) {
        selectedURL = url
        displayedMarkdown = appState.reportFolderManager.readReportMarkdown(at: url) ?? ""
    }
}
