import StelafenCore
import SwiftUI

public struct ChessBoardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState

    @State private var selectedSquare: ChessSquare?
    @State private var legalMovesFromSelection: [ChessMove] = []
    @State private var pendingPromotionMoves: [ChessMove]?
    @State private var cursorSquare: ChessSquare? = nil
    @State private var isUsingKeyboardNavigation: Bool = false
    @FocusState private var isBoardFocused: Bool

    public init(appState: AppState) {
        self.appState = appState
    }

    public var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)
        let ranks = appState.isBoardFlipped ? Array(0..<8) : Array((0..<8).reversed())
        let files = appState.isBoardFlipped ? Array((0..<8).reversed()) : Array(0..<8)
        let lastMove = appState.board.turnRecords.last?.move
        let checkedKingSquare: ChessSquare? = appState.board.isInCheck(side: appState.board.sideToMove)
            ? appState.board.kingSquare(for: appState.board.sideToMove)
            : nil

        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let squareSize = side / 8.0

            VStack(spacing: 0) {
                ForEach(ranks, id: \.self) { rank in
                    HStack(spacing: 0) {
                        ForEach(files, id: \.self) { file in
                            let sq = ChessSquare(file: file, rank: rank)!
                            let piece = appState.board.piece(at: sq)
                            let isSelected = selectedSquare == sq
                            let isLegalTarget = legalMovesFromSelection.contains { $0.to == sq }
                            let isLastMoveSquare = lastMove?.from == sq || lastMove?.to == sq
                            let isCheckedKing = checkedKingSquare == sq

                            squareCell(
                                square: sq,
                                piece: piece,
                                size: squareSize,
                                isSelected: isSelected,
                                isLegalTarget: isLegalTarget,
                                isLastMoveSquare: isLastMoveSquare,
                                isCheckedKing: isCheckedKing,
                                isKeyboardFocused: isBoardFocused && isUsingKeyboardNavigation && cursorSquare == sq,
                                showRankLabel: file == files.first,
                                showFileLabel: rank == ranks.last
                            )
                            .onTapGesture {
                                isBoardFocused = true
                                isUsingKeyboardNavigation = false
                                cursorSquare = sq
                                handleTap(on: sq)
                            }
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .focusable(true)
        .focusEffectDisabled()
        .focused($isBoardFocused)
        .onKeyPress(.upArrow) { moveCursor(df: 0, dr: appState.isBoardFlipped ? -1 : 1); return .handled }
        .onKeyPress(.downArrow) { moveCursor(df: 0, dr: appState.isBoardFlipped ? 1 : -1); return .handled }
        .onKeyPress(.leftArrow) { moveCursor(df: appState.isBoardFlipped ? 1 : -1, dr: 0); return .handled }
        .onKeyPress(.rightArrow) { moveCursor(df: appState.isBoardFlipped ? -1 : 1, dr: 0); return .handled }
        .onKeyPress(.return) { if let sq = cursorSquare { handleTap(on: sq) }; return .handled }
        .onKeyPress(.space) { if let sq = cursorSquare { handleTap(on: sq) }; return .handled }
        .onKeyPress(.escape) { isUsingKeyboardNavigation = false; clearSelection(); return .handled }
        .sheet(isPresented: Binding(
            get: { pendingPromotionMoves != nil },
            set: { if !$0 { pendingPromotionMoves = nil } }
        )) {
            if let promoMoves = pendingPromotionMoves {
                PromotionPickerSheet(
                    side: appState.board.sideToMove,
                    onSelect: { pieceType in
                        if let chosen = promoMoves.first(where: { $0.promotion == pieceType }) {
                            appState.playMove(chosen)
                        }
                        pendingPromotionMoves = nil
                        clearSelection()
                    },
                    onCancel: {
                        pendingPromotionMoves = nil
                    }
                )
            }
        }
        .onChange(of: appState.board.turnRecords.count) { _, _ in
            clearSelection()
        }
    }

    @ViewBuilder
    private func squareCell(
        square: ChessSquare,
        piece: ChessPiece?,
        size: CGFloat,
        isSelected: Bool,
        isLegalTarget: Bool,
        isLastMoveSquare: Bool,
        isCheckedKing: Bool,
        isKeyboardFocused: Bool,
        showRankLabel: Bool,
        showFileLabel: Bool
    ) -> some View {
        let isLight = square.isLightSquare
        let squareFill: Color = isLight ? .white : .black
        let inverseColor: Color = isLight ? .black : .white

        ZStack {
            Rectangle()
                .fill(squareFill)

            // Last-move subtle monochrome dotted border (toggleable in Settings)
            if isLastMoveSquare && appState.showMoveDottedBorders {
                Rectangle()
                    .strokeBorder(inverseColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                    .padding(2)
            }

            // Selected square solid inverse border
            if isSelected {
                Rectangle()
                    .strokeBorder(inverseColor, lineWidth: 3.5)
                    .padding(1.5)
            }

            // Keyboard focus cursor (only after explicit arrow-key navigation, toggleable in Settings)
            if isKeyboardFocused && appState.showMoveDottedBorders {
                Rectangle()
                    .strokeBorder(inverseColor, style: StrokeStyle(lineWidth: 2.5, dash: [3, 2]))
                    .padding(5)
            }

            // Checked king double-frame indicator
            if isCheckedKing {
                Rectangle()
                    .strokeBorder(inverseColor, lineWidth: 4)
                    .padding(2)
                Rectangle()
                    .strokeBorder(squareFill, lineWidth: 1.5)
                    .padding(6)
            }

            // Piece vector glyph with inverse outline (red for Best Move, blue for Opponent Next Move)
            if let piece {
                let glyph = appState.activePieceSet.glyph(for: piece.type)
                let isBestMoveSource = appState.highlightedBestMove?.move.from == square
                    && piece.side == appState.board.sideToMove
                let isOpponentBlue = appState.opponentNextMoveAsBlue
                    && appState.opponentBluePieceSquare == square
                let tint: PieceHighlightTint = isBestMoveSource
                    ? .bestMoveRed
                    : (isOpponentBlue ? .opponentBlue : .none)
                PieceGlyphView(
                    piece: piece,
                    glyph: glyph,
                    isLightSquare: isLight,
                    highlightTint: tint
                )
                    .frame(width: size * 0.9, height: size * 0.9)
            }

            // Legal move indicator (dot for empty square, corner ring for capture — toggleable in Settings)
            if isLegalTarget && appState.showLegalMoveDots {
                if piece == nil {
                    Circle()
                        .fill(inverseColor)
                        .frame(width: size * 0.22, height: size * 0.22)
                } else {
                    Circle()
                        .strokeBorder(inverseColor, lineWidth: 3)
                        .frame(width: size * 0.86, height: size * 0.86)
                }
            }

            // Coordinates
            if showRankLabel {
                VStack {
                    HStack {
                        Text("\(square.rank + 1)")
                            .font(.system(size: max(9, size * 0.16), weight: .bold))
                            .foregroundStyle(inverseColor)
                            .padding(.leading, 3)
                            .padding(.top, 2)
                        Spacer()
                    }
                    Spacer()
                }
            }

            if showFileLabel {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(String(square.algebraic.prefix(1)))
                            .font(.system(size: max(9, size * 0.16), weight: .bold))
                            .foregroundStyle(inverseColor)
                            .padding(.trailing, 3)
                            .padding(.bottom, 2)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: square, piece: piece, isSelected: isSelected, isLegalTarget: isLegalTarget, isCheckedKing: isCheckedKing))
        .accessibilityHint(isLegalTarget ? "Activate to move here" : "Activate to select piece")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityAction {
            handleTap(on: square)
        }
    }

    private func accessibilityLabel(
        for square: ChessSquare,
        piece: ChessPiece?,
        isSelected: Bool,
        isLegalTarget: Bool,
        isCheckedKing: Bool
    ) -> String {
        let sqTone = square.isLightSquare ? "light square" : "dark square"
        let pieceDesc = piece.map { "\($0.side.displayName) \($0.type.displayName)" } ?? "empty"
        var notes: [String] = []
        if isSelected { notes.append("selected") }
        if isCheckedKing { notes.append("in check") }
        if isLegalTarget { notes.append("legal move target") }
        let suffix = notes.isEmpty ? "" : ", " + notes.joined(separator: ", ")
        return "\(square.algebraic), \(sqTone), \(pieceDesc)\(suffix)"
    }

    private func moveCursor(df: Int, dr: Int) {
        isUsingKeyboardNavigation = true
        let base = cursorSquare ?? ChessSquare(file: 4, rank: 1)!
        let nf = max(0, min(7, base.file + df))
        let nr = max(0, min(7, base.rank + dr))
        if let next = ChessSquare(file: nf, rank: nr) {
            cursorSquare = next
        }
    }

    private func handleTap(on square: ChessSquare) {
        guard appState.isUserTurn else { return }

        // If tapping a legal target of the currently selected piece, execute the move
        let matchingMoves = legalMovesFromSelection.filter { $0.to == square }
        if !matchingMoves.isEmpty {
            if matchingMoves.count > 1 && matchingMoves.allSatisfy({ $0.promotion != nil }) {
                pendingPromotionMoves = matchingMoves
            } else if let move = matchingMoves.first {
                appState.playMove(move)
                clearSelection()
            }
            return
        }

        // Toggle off if tapping the already-selected square
        if selectedSquare == square {
            clearSelection()
            return
        }

        // Select a piece belonging to the side to move
        if let piece = appState.board.piece(at: square), piece.side == appState.board.sideToMove {
            selectedSquare = square
            legalMovesFromSelection = appState.board.legalMoves(from: square)
        } else {
            clearSelection()
        }
    }

    private func clearSelection() {
        selectedSquare = nil
        legalMovesFromSelection = []
    }
}

private struct PromotionPickerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    let side: ChessSide
    let onSelect: (ChessPieceType) -> Void
    let onCancel: () -> Void

    var body: some View {
        let palette = MonochromeColors(isDark: colorScheme == .dark)

        VStack(spacing: 16) {
            Text("Promote \(side.displayName) Pawn")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(palette.primaryText)

            HStack(spacing: 12) {
                ForEach(ChessPieceType.promotionChoices, id: \.self) { type in
                    MonochromeActionButton(type.displayName) {
                        onSelect(type)
                    }
                }
            }

            MonochromeActionButton("Cancel") {
                onCancel()
            }
        }
        .padding(24)
        .background(palette.windowBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(palette.border, lineWidth: 1.5)
        )
    }
}
