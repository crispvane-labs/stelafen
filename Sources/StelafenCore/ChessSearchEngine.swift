import Foundation

public struct ScoredMove: Equatable, Sendable {
    public let move: ChessMove
    /// Score in centipawns from the side-to-move's perspective.
    public let centipawns: Int

    public init(move: ChessMove, centipawns: Int) {
        self.move = move
        self.centipawns = centipawns
    }
}

public enum ChessSearchEngine {
    private static let mateScore = 19_000

    // Classic simplified piece-square tables from White's perspective (rank 0 = rank 1, rank 7 = rank 8).
    private static let pawnTable: [Int] = [
         0,  0,  0,  0,  0,  0,  0,  0,
         5, 10, 10,-20,-20, 10, 10,  5,
         5, -5,-10,  0,  0,-10, -5,  5,
         0,  0,  0, 20, 20,  0,  0,  0,
         5,  5, 10, 25, 25, 10,  5,  5,
        10, 10, 20, 30, 30, 20, 10, 10,
        50, 50, 50, 50, 50, 50, 50, 50,
         0,  0,  0,  0,  0,  0,  0,  0
    ]

    private static let knightTable: [Int] = [
        -50,-40,-30,-30,-30,-30,-40,-50,
        -40,-20,  0,  5,  5,  0,-20,-40,
        -30,  5, 10, 15, 15, 10,  5,-30,
        -30,  0, 15, 20, 20, 15,  0,-30,
        -30,  5, 15, 20, 20, 15,  5,-30,
        -30,  0, 10, 15, 15, 10,  0,-30,
        -40,-20,  0,  0,  0,  0,-20,-40,
        -50,-40,-30,-30,-30,-30,-40,-50
    ]

    private static let bishopTable: [Int] = [
        -20,-10,-10,-10,-10,-10,-10,-20,
        -10,  5,  0,  0,  0,  0,  5,-10,
        -10, 10, 10, 10, 10, 10, 10,-10,
        -10,  0, 10, 10, 10, 10,  0,-10,
        -10,  5,  5, 10, 10,  5,  5,-10,
        -10,  0,  5, 10, 10,  5,  0,-10,
        -10,  0,  0,  0,  0,  0,  0,-10,
        -20,-10,-10,-10,-10,-10,-10,-20
    ]

    private static let rookTable: [Int] = [
          0,  0,  0,  5,  5,  0,  0,  0,
         -5,  0,  0,  0,  0,  0,  0, -5,
         -5,  0,  0,  0,  0,  0,  0, -5,
         -5,  0,  0,  0,  0,  0,  0, -5,
         -5,  0,  0,  0,  0,  0,  0, -5,
         -5,  0,  0,  0,  0,  0,  0, -5,
          5, 10, 10, 10, 10, 10, 10,  5,
          0,  0,  0,  0,  0,  0,  0,  0
    ]

    private static let queenTable: [Int] = [
        -20,-10,-10, -5, -5,-10,-10,-20,
        -10,  0,  5,  0,  0,  0,  0,-10,
        -10,  5,  5,  5,  5,  5,  0,-10,
          0,  0,  5,  5,  5,  5,  0, -5,
         -5,  0,  5,  5,  5,  5,  0, -5,
        -10,  0,  5,  5,  5,  5,  0,-10,
        -10,  0,  0,  0,  0,  0,  0,-10,
        -20,-10,-10, -5, -5,-10,-10,-20
    ]

    private static let kingTable: [Int] = [
         20, 30, 10,  0,  0, 10, 30, 20,
         20, 20,  0,  0,  0,  0, 20, 20,
        -10,-20,-20,-20,-20,-20,-20,-10,
        -20,-30,-30,-40,-40,-30,-30,-20,
        -30,-40,-40,-50,-50,-40,-40,-30,
        -30,-40,-40,-50,-50,-40,-40,-30,
        -30,-40,-40,-50,-50,-40,-40,-30,
        -30,-40,-40,-50,-50,-40,-40,-30
    ]

    /// Static evaluation in centipawns from White's perspective (+ favors White, - favors Black).
    public static func staticEvaluateWhitePerspective(_ board: ChessBoard) -> Int {
        switch board.status {
        case .checkmate(let winner):
            return winner == .white ? mateScore : -mateScore
        case .stalemate, .drawInsufficientMaterial, .drawFiftyMoveRule, .drawThreefoldRepetition:
            return 0
        case .resigned(let winner):
            return winner == .white ? mateScore : -mateScore
        case .inProgress:
            break
        }

        var score = 0
        for idx in 0..<64 {
            guard let piece = board.squares[idx] else { continue }
            let file = idx % 8
            let rank = idx / 8
            let pstIdx = piece.side == .white ? (rank * 8 + file) : ((7 - rank) * 8 + file)

            let bonus: Int
            switch piece.type {
            case .pawn: bonus = pawnTable[pstIdx]
            case .knight: bonus = knightTable[pstIdx]
            case .bishop: bonus = bishopTable[pstIdx]
            case .rook: bonus = rookTable[pstIdx]
            case .queen: bonus = queenTable[pstIdx]
            case .king: bonus = kingTable[pstIdx]
            }

            let val = piece.type.materialValue + bonus
            score += (piece.side == .white ? val : -val)
        }
        return score
    }

    /// Evaluates the board at the requested search depth from White's perspective.
    public static func evaluateWhitePerspective(_ board: ChessBoard, depth: Int = 2) -> Int {
        let raw = negamax(board: board, depth: max(0, depth), alpha: -mateScore - 1000, beta: mateScore + 1000, ply: 0)
        return board.sideToMove == .white ? raw : -raw
    }

    /// Returns the top legal candidate moves ordered best-first from the side-to-move's perspective.
    public static func topCandidateMoves(on board: ChessBoard, depth: Int = 2, limit: Int = 5) -> [ScoredMove] {
        let moves = orderedMoves(board.legalMoves(), on: board)
        guard !moves.isEmpty else { return [] }

        let effectiveDepth = max(1, min(3, depth))
        var scored: [ScoredMove] = []
        scored.reserveCapacity(moves.count)

        for move in moves {
            var next = board
            guard next.applySearchMove(move) else { continue }
            let score = -negamax(
                board: next,
                depth: effectiveDepth - 1,
                alpha: -mateScore - 1000,
                beta: mateScore + 1000,
                ply: 1
            )
            scored.append(ScoredMove(move: move, centipawns: score))
        }

        scored.sort { $0.centipawns > $1.centipawns }
        return Array(scored.prefix(max(1, limit)))
    }

    private static func negamax(board: ChessBoard, depth: Int, alpha: Int, beta: Int, ply: Int) -> Int {
        if board.status.isGameOver {
            switch board.status {
            case .checkmate(let winner):
                return winner == board.sideToMove ? (mateScore - ply) : (-mateScore + ply)
            case .stalemate, .drawInsufficientMaterial, .drawFiftyMoveRule, .drawThreefoldRepetition:
                return 0
            case .resigned(let winner):
                return winner == board.sideToMove ? (mateScore - ply) : (-mateScore + ply)
            case .inProgress:
                break
            }
        }

        if depth == 0 {
            let whiteEval = staticEvaluateWhitePerspective(board)
            return board.sideToMove == .white ? whiteEval : -whiteEval
        }

        let moves = orderedMoves(board.legalMoves(), on: board)
        if moves.isEmpty {
            let whiteEval = staticEvaluateWhitePerspective(board)
            return board.sideToMove == .white ? whiteEval : -whiteEval
        }

        var localAlpha = alpha
        var best = -mateScore - 1000

        for move in moves {
            var next = board
            guard next.applySearchMove(move) else { continue }
            let score = -negamax(board: next, depth: depth - 1, alpha: -beta, beta: -localAlpha, ply: ply + 1)
            if score > best { best = score }
            if score > localAlpha { localAlpha = score }
            if localAlpha >= beta { break }
        }
        return best
    }

    private static func orderedMoves(_ moves: [ChessMove], on board: ChessBoard) -> [ChessMove] {
        moves.sorted { lhs, rhs in
            movePriority(lhs, on: board) > movePriority(rhs, on: board)
        }
    }

    private static func movePriority(_ move: ChessMove, on board: ChessBoard) -> Int {
        var score = 0
        if let captured = board.piece(at: move.to) {
            let attackerVal = board.piece(at: move.from)?.type.materialValue ?? 100
            score += 10 * captured.type.materialValue - attackerVal
        }
        if let promo = move.promotion {
            score += promo.materialValue
        }
        if move.isCastleKingside || move.isCastleQueenside {
            score += 60
        }
        return score
    }
}
