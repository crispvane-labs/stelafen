import StelafenCore
import SwiftUI

public struct GeneratedPiecesLibraryView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState

    @State private var searchQuery: String = ""

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)
        let allRecords = appState.savedPieceSetRecords
        let matchingSets = GeneratedPiecesSearchEngine.search(
            searchQuery,
            in: allRecords.map(\.pieceSet)
        )
        let matchingIDs = Set(matchingSets.map(\.id))
        let filteredRecords = allRecords.filter { matchingIDs.contains($0.pieceSet.id) }

        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Generated Chess Pieces")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Text("Saved folder: \(appState.reportFolderManager.generatedPiecesRootURL.path)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                MonochromeActionButton(
                    "Classic Staunton",
                    isSelected: appState.activePieceSet.id == HistoricalPieceSet.classicStaunton.id
                ) {
                    appState.selectPieceSet(.classicStaunton)
                }

                MonochromeActionButton("Open Pieces Folder") {
                    appState.reportFolderManager.revealGeneratedPiecesRootInFinder()
                }
            }

            // Natural-language & Boolean search box at the top of the window
            TextField(
                "Search saved chess pieces in natural language (e.g. \"Singapore 1981\", \"pieces from USA in 1981\")",
                text: $searchQuery
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(palette.primaryText)
            .padding(10)
            .background(palette.windowBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1.5)
            )
            .accessibilityLabel("Search generated chess pieces by country and year")

            // Results list
            if filteredRecords.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(allRecords.isEmpty
                         ? "No generated chess piece sets saved yet. Enter a Country of Origin and Year in the main window and click \"Generate Pieces\"."
                         : "No saved chess piece sets matched \"\(searchQuery)\".")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.primaryText)
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1.5)
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredRecords) { record in
                            pieceSetCard(record: record, palette: palette)
                        }
                    }
                    .padding(2)
                }
            }
        }
        .padding(20)
        .background(palette.windowBackground)
        .frame(minWidth: 660, minHeight: 360)
        .onAppear {
            appState.refreshSavedPieceSets()
        }
    }

    @ViewBuilder
    private func pieceSetCard(
        record: ReportFolderManager.SavedPieceSetFolderRecord,
        palette: MonochromeColors
    ) -> some View {
        let set = record.pieceSet
        let isActive = appState.activePieceSet.id == set.id
        let dateStr = TurnClockFormatter.dateString(from: set.generatedAt)
        let timeStr = TurnClockFormatter.timeString(from: set.generatedAt)
        let tzStr = TurnClockFormatter.cityTimezoneCode(for: set.generatedAt)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(set.displayTitle)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Text("Generated: \(dateStr) \(timeStr) · \(tzStr)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                    if let folderURL = record.folderURL {
                        Text("Subfolder: \(folderURL.lastPathComponent)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(palette.primaryText)
                    }
                }

                Spacer()

                if let folderURL = record.folderURL {
                    MonochromeActionButton("Reveal Images") {
                        appState.reportFolderManager.revealInFinder(folderURL)
                    }
                }

                MonochromeActionButton(
                    isActive ? "Active on Chessboard" : "Convert Chess Pieces",
                    isSelected: isActive
                ) {
                    appState.selectPieceSet(set)
                }
            }

            if !set.historicalNote.isEmpty {
                Text(set.historicalNote)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Visual 6-piece monochrome preview strip (alternating light/dark squares to show inverse outlines)
            HStack(spacing: 6) {
                ForEach(Array(ChessPieceType.allCases.enumerated()), id: \.element) { idx, pieceType in
                    let isLightSquare = idx.isMultiple(of: 2)
                    VStack(spacing: 3) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isLightSquare ? Color.white : Color.black)
                            PieceGlyphView(
                                piece: ChessPiece(side: .white, type: pieceType),
                                glyph: set.glyph(for: pieceType),
                                isLightSquare: isLightSquare
                            )
                            .frame(width: 44, height: 44)
                        }
                        .frame(width: 52, height: 52)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1)
                        )

                        Text(pieceType.displayName)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.primaryText)
                    }
                }
                Spacer()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.windowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(palette.border, lineWidth: isActive ? 2.5 : 1.5)
        )
    }
}
