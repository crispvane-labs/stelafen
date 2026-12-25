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
            // Left: Four-rounded-corner pure monochrome chessboard preview
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Stelafen")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Spacer()
                    Text("Slice 1 — Monochrome Shell & Menu Foundation")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(palette.primaryText)
                }

                MonochromeBoardPreview(palette: palette)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 520, maxHeight: 520)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)

            // Right: Inspector Sidebar
            VStack(alignment: .leading, spacing: 16) {
                Text("Appearance")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.primaryText)

                HStack(spacing: 8) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        MonochromeActionButton(
                            mode.displayTitle,
                            isSelected: appState.appearanceMode == mode
                        ) {
                            appState.appearanceMode = mode
                        }
                    }
                }

                Divider()
                    .overlay(palette.border)

                Text("Quick Controls")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(palette.primaryText)

                MonochromeActionButton("Open Settings & Shortcut Mapping", fullWidth: true) {
                    openWindow(id: "settings")
                }

                MonochromeActionButton("Search Help", fullWidth: true) {
                    openWindow(id: "help-search")
                }

                Divider()
                    .overlay(palette.border)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Next Build Slices")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.primaryText)
                    Text("• Slice 2: Interactive FIDE Chessboard & Turn Clocks\n• Slice 3: Top-Down Fallback AI API Key Manager\n• Slice 4: Country + Year Historical Piece Generator\n• Slice 5: Adaptive Elo Engine & AI Strategist\n• Slice 6: Timestamped Markdown Match Reports")
                        .font(.system(size: 12))
                        .foregroundStyle(palette.primaryText)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(palette.border, lineWidth: 1.5)
                )

                Spacer()
            }
            .frame(width: 320)
            .padding(16)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 1.5)
            )
        }
        .padding(20)
        .frame(minWidth: 880, minHeight: 600)
        .background(palette.windowBackground)
        .onAppear {
            onRegisterReopen? {
                openWindow(id: "main")
            }
        }
    }
}

private struct MonochromeBoardPreview: View {
    let palette: MonochromeColors

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let square = side / 8.0

            VStack(spacing: 0) {
                ForEach(0..<8, id: \.self) { rank in
                    HStack(spacing: 0) {
                        ForEach(0..<8, id: \.self) { file in
                            let isLightSquare = (rank + file).isMultiple(of: 2)
                            ZStack {
                                Rectangle()
                                    .fill(isLightSquare ? Color.white : Color.black)

                                if rank == 0 && file == 4 {
                                    InverseOutlinePreviewBadge(symbol: "♚", isWhitePiece: false, isLightSquare: isLightSquare)
                                } else if rank == 7 && file == 4 {
                                    InverseOutlinePreviewBadge(symbol: "♔", isWhitePiece: true, isLightSquare: isLightSquare)
                                }
                            }
                            .frame(width: square, height: square)
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 2)
            )
        }
        .accessibilityLabel("Stelafen four-rounded-corner monochrome chessboard preview")
    }
}

private struct InverseOutlinePreviewBadge: View {
    let symbol: String
    let isWhitePiece: Bool
    let isLightSquare: Bool

    var body: some View {
        let fillColor: Color = isWhitePiece ? .white : .black
        let outlineColor: Color = isLightSquare ? .black : .white

        ZStack {
            Circle()
                .fill(fillColor)
                .padding(6)
            Circle()
                .strokeBorder(outlineColor, lineWidth: 2.5)
                .padding(6)
            Text(symbol)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(isWhitePiece ? Color.black : Color.white)
        }
    }
}
