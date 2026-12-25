import StelafenCore
import SwiftUI

public struct PieceGeneratorPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Historical Piece Sculptor")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.primaryText)
                Spacer()
                Text(appState.activePieceSet.displayTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.primaryText)
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chess pieces country of origin")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                    TextField("e.g. Japan, Norway, India", text: $appState.countryOfOriginInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(palette.windowBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1.2)
                        )
                        .accessibilityLabel("Chess pieces country of origin")
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Year")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.primaryText)
                    TextField("e.g. 1600", text: $appState.yearInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(palette.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(width: 92)
                        .background(palette.windowBackground)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.border, lineWidth: 1.2)
                        )
                        .accessibilityLabel("Year")
                }
            }

            HStack(spacing: 8) {
                MonochromeActionButton(
                    appState.isGeneratingPieces ? "Generating..." : "Generate Pieces",
                    isSelected: appState.isGeneratingPieces,
                    fullWidth: true
                ) {
                    Task { await appState.generateHistoricalPieces() }
                }
                .disabled(appState.isGeneratingPieces)

                MonochromeActionButton(
                    "Classic Staunton",
                    isSelected: appState.activePieceSet.id == HistoricalPieceSet.classicStaunton.id
                ) {
                    appState.selectPieceSet(.classicStaunton)
                }
            }

            if !appState.activePieceSet.historicalNote.isEmpty {
                Text(appState.activePieceSet.historicalNote)
                    .font(.system(size: 11))
                    .foregroundStyle(palette.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let status = appState.pieceGeneratorStatus {
                ScrollView {
                    Text(status)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 72)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1)
                )
            }

            if !appState.cachedPieceSets.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(appState.cachedPieceSets) { cached in
                            MonochromeActionButton(
                                cached.displayTitle,
                                isSelected: appState.activePieceSet.id == cached.id
                            ) {
                                appState.selectPieceSet(cached)
                            }
                        }
                    }
                }
            }
        }
    }
}
