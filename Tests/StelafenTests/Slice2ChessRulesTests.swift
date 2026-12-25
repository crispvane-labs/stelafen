import Foundation
import Testing
@testable import StelafenCore

@Suite("Slice 2 FIDE Chess Rules & Monochrome Contrast Tests")
struct Slice2ChessRulesTests {

    @Test("Standard starting position has exactly 20 legal moves and proper FIDE square polarity")
    func initialPositionAndPolarity() {
        let board = ChessBoard()
        #expect(board.legalMoves().count == 20)
        #expect(board.toFEN() == ChessBoard.initialFEN)
        #expect(ChessSquare(algebraic: "a1")!.isLightSquare == false)
        #expect(ChessSquare(algebraic: "h1")!.isLightSquare == true)
        #expect(ChessSquare(algebraic: "a8")!.isLightSquare == true)
        #expect(ChessSquare(algebraic: "h8")!.isLightSquare == false)
    }

    @Test("Fool's Mate detects checkmate and records SAN with # suffix")
    func foolsMateCheckmate() {
        let start = Date(timeIntervalSince1970: 1_766_640_000)
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        var board = ChessBoard(startedAt: start)

        let m1 = board.applyMove(ChessMove(from: ChessSquare(algebraic: "f2")!, to: ChessSquare(algebraic: "f3")!), at: start.addingTimeInterval(2.5), timeZone: sydney)
        let m2 = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e7")!, to: ChessSquare(algebraic: "e5")!), at: start.addingTimeInterval(6.0), timeZone: sydney)
        let m3 = board.applyMove(ChessMove(from: ChessSquare(algebraic: "g2")!, to: ChessSquare(algebraic: "g4")!), at: start.addingTimeInterval(8.0), timeZone: sydney)
        let m4 = board.applyMove(ChessMove(from: ChessSquare(algebraic: "d8")!, to: ChessSquare(algebraic: "h4")!), at: start.addingTimeInterval(12.2), timeZone: sydney)
        #expect(m1 && m2 && m3 && m4)

        #expect(board.status == .checkmate(winner: .black))
        #expect(board.turnRecords.count == 4)
        #expect(board.turnRecords[3].san == "Qh4#")
        #expect(board.turnRecords[3].cityTimezoneCode.contains("Sydney"))
        #expect(abs(board.turnRecords[3].durationSeconds - 4.2) < 0.01)
    }

    @Test("En passant capture works and removes the captured pawn")
    func enPassantCapture() {
        var board = ChessBoard(fen: "rnbqkbnr/ppp1pppp/8/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 3")!
        let epMove = ChessMove(
            from: ChessSquare(algebraic: "e5")!,
            to: ChessSquare(algebraic: "d6")!,
            isEnPassant: true
        )
        let ok = board.applyMove(epMove)
        #expect(ok)
        #expect(board.piece(at: ChessSquare(algebraic: "d6")!) == ChessPiece(side: .white, type: .pawn))
        #expect(board.piece(at: ChessSquare(algebraic: "d5")!) == nil)
        #expect(board.turnRecords.last?.san == "exd6")
    }

    @Test("Castling through an attacked square is rejected while safe castling succeeds")
    func castlingLegality() {
        // Black rook on f8 attacks f1, so White cannot castle kingside
        var blockedBoard = ChessBoard(fen: "4kr2/8/8/8/8/8/8/R3K2R w KQ - 0 1")!
        let ksMove = ChessMove(
            from: ChessSquare(algebraic: "e1")!,
            to: ChessSquare(algebraic: "g1")!,
            isCastleKingside: true
        )
        let ksAllowed = blockedBoard.applyMove(ksMove)
        #expect(ksAllowed == false)

        // Queenside castling is safe
        let qsMove = ChessMove(
            from: ChessSquare(algebraic: "e1")!,
            to: ChessSquare(algebraic: "c1")!,
            isCastleQueenside: true
        )
        let qsAllowed = blockedBoard.applyMove(qsMove)
        #expect(qsAllowed == true)
        #expect(blockedBoard.piece(at: ChessSquare(algebraic: "c1")!) == ChessPiece(side: .white, type: .king))
        #expect(blockedBoard.piece(at: ChessSquare(algebraic: "d1")!) == ChessPiece(side: .white, type: .rook))
        #expect(blockedBoard.turnRecords.last?.san == "O-O-O")
    }

    @Test("Pawn promotion records SAN =Q+ and promotes piece properly")
    func pawnPromotionWithCheck() {
        var board = ChessBoard(fen: "4k3/P7/8/8/8/8/8/4K3 w - - 0 1")!
        let promo = ChessMove(
            from: ChessSquare(algebraic: "a7")!,
            to: ChessSquare(algebraic: "a8")!,
            promotion: .queen
        )
        let ok = board.applyMove(promo)
        #expect(ok)
        #expect(board.piece(at: ChessSquare(algebraic: "a8")!) == ChessPiece(side: .white, type: .queen))
        #expect(board.turnRecords.last?.san == "a8=Q+")
    }

    @Test("Stalemate, insufficient material, and undo restore exact state")
    func stalemateInsufficientMaterialAndUndo() {
        let staleBoard = ChessBoard(fen: "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")!
        #expect(staleBoard.status == .stalemate)

        let drawBoard = ChessBoard(fen: "4k3/8/8/8/8/8/8/4K1N1 w - - 0 1")!
        #expect(drawBoard.status == .drawInsufficientMaterial)

        var game = ChessBoard()
        let initialFEN = game.toFEN()
        let moved = game.applyMove(ChessMove(from: ChessSquare(algebraic: "e2")!, to: ChessSquare(algebraic: "e4")!))
        #expect(moved)
        #expect(game.turnRecords.count == 1)
        let undone = game.undoLastMove()
        #expect(undone == true)
        #expect(game.toFEN() == initialFEN)
        #expect(game.turnRecords.isEmpty)
    }

    @Test("Inverse-outline contrast matrix adapts to piece side, square color, and Light/Dark mode")
    func inverseOutlineContrastMatrix() {
        for isDarkMode in [false, true] {
            let wOnW = PieceContrastSpec.resolve(pieceSide: .white, isLightSquare: true, isDarkMode: isDarkMode)
            #expect(wOnW.fill == .pureWhite)
            #expect(wOnW.outerOutline == .pureBlack)
            #expect(wOnW.innerDetailStroke == .pureBlack)
            #expect(wOnW.outerLineWidth >= 3.0)

            let bOnB = PieceContrastSpec.resolve(pieceSide: .black, isLightSquare: false, isDarkMode: isDarkMode)
            #expect(bOnB.fill == .pureBlack)
            #expect(bOnB.outerOutline == .pureWhite)
            #expect(bOnB.innerDetailStroke == .pureWhite)
            #expect(bOnB.outerLineWidth >= 3.0)

            let wOnB = PieceContrastSpec.resolve(pieceSide: .white, isLightSquare: false, isDarkMode: isDarkMode)
            #expect(wOnB.fill == .pureWhite)
            #expect(wOnB.outerOutline == .pureWhite)
            #expect(wOnB.innerDetailStroke == .pureBlack)

            let bOnW = PieceContrastSpec.resolve(pieceSide: .black, isLightSquare: true, isDarkMode: isDarkMode)
            #expect(bOnW.fill == .pureBlack)
            #expect(bOnW.outerOutline == .pureBlack)
            #expect(bOnW.innerDetailStroke == .pureWhite)
        }
    }
}
