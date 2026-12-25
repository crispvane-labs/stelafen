import Foundation

public struct ChessBoard: Equatable, Sendable {
    public static let initialFEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

    /// 64 squares indexed by `rank * 8 + file` (rank 0 = rank 1, file 0 = a-file).
    public private(set) var squares: [ChessPiece?]
    public private(set) var sideToMove: ChessSide
    public private(set) var castlingRights: CastlingRights
    public private(set) var enPassantTarget: ChessSquare?
    public private(set) var halfmoveClock: Int
    public private(set) var fullmoveNumber: Int
    public private(set) var status: GameStatus
    public private(set) var turnRecords: [TurnRecord]
    public private(set) var matchStartedAt: Date

    private struct Snapshot: Equatable, Sendable {
        let squares: [ChessPiece?]
        let sideToMove: ChessSide
        let castlingRights: CastlingRights
        let enPassantTarget: ChessSquare?
        let halfmoveClock: Int
        let fullmoveNumber: Int
        let status: GameStatus
        let positionCounts: [String: Int]
    }

    private var positionCounts: [String: Int] = [:]
    private var undoStack: [Snapshot] = []

    public init(startedAt: Date = Date()) {
        self.squares = Array(repeating: nil, count: 64)
        self.sideToMove = .white
        self.castlingRights = .all
        self.enPassantTarget = nil
        self.halfmoveClock = 0
        self.fullmoveNumber = 1
        self.status = .inProgress
        self.turnRecords = []
        self.matchStartedAt = startedAt
        _ = self.loadFEN(Self.initialFEN, startedAt: startedAt)
    }

    public init?(fen: String, startedAt: Date = Date()) {
        self.squares = Array(repeating: nil, count: 64)
        self.sideToMove = .white
        self.castlingRights = .none
        self.enPassantTarget = nil
        self.halfmoveClock = 0
        self.fullmoveNumber = 1
        self.status = .inProgress
        self.turnRecords = []
        self.matchStartedAt = startedAt
        guard self.loadFEN(fen, startedAt: startedAt) else { return nil }
    }

    @discardableResult
    public mutating func loadFEN(_ fen: String, startedAt: Date = Date()) -> Bool {
        let parts = fen.split(separator: " ").map(String.init)
        guard parts.count >= 4 else { return false }

        let ranks = parts[0].split(separator: "/").map(String.init)
        guard ranks.count == 8 else { return false }

        var newSquares: [ChessPiece?] = Array(repeating: nil, count: 64)
        var whiteKings = 0
        var blackKings = 0

        for (fenRankIndex, rankString) in ranks.enumerated() {
            let rank = 7 - fenRankIndex
            var file = 0
            for ch in rankString {
                if let ascii = ch.asciiValue, ascii >= 49 && ascii <= 56 { // ASCII '1'...'8' only
                    file += Int(ascii - 48)
                } else if let piece = ChessPiece.from(fenChar: ch) {
                    guard file < 8 else { return false }
                    // Reject pawns on rank 1 or rank 8
                    if piece.type == .pawn && (rank == 0 || rank == 7) {
                        return false
                    }
                    if piece.type == .king {
                        if piece.side == .white { whiteKings += 1 } else { blackKings += 1 }
                    }
                    newSquares[rank * 8 + file] = piece
                    file += 1
                } else {
                    return false
                }
            }
            guard file == 8 else { return false }
        }

        // Require exactly one king per side
        guard whiteKings == 1, blackKings == 1 else { return false }

        guard let side: ChessSide = (parts[1] == "w" ? .white : (parts[1] == "b" ? .black : nil)) else {
            return false
        }

        let castlingStr = parts[2]
        guard castlingStr == "-" || castlingStr.allSatisfy({ "KQkq".contains($0) }) else {
            return false
        }

        // Trim castling rights to what the actual king/rook placement supports
        let wKingAtE1 = newSquares[4] == ChessPiece(side: .white, type: .king)
        let bKingAtE8 = newSquares[7 * 8 + 4] == ChessPiece(side: .black, type: .king)
        let rights = CastlingRights(
            whiteKingside: castlingStr.contains("K") && wKingAtE1 && newSquares[7] == ChessPiece(side: .white, type: .rook),
            whiteQueenside: castlingStr.contains("Q") && wKingAtE1 && newSquares[0] == ChessPiece(side: .white, type: .rook),
            blackKingside: castlingStr.contains("k") && bKingAtE8 && newSquares[7 * 8 + 7] == ChessPiece(side: .black, type: .rook),
            blackQueenside: castlingStr.contains("q") && bKingAtE8 && newSquares[7 * 8 + 0] == ChessPiece(side: .black, type: .rook)
        )

        var ep: ChessSquare? = nil
        if parts[3] != "-" {
            guard let parsedEP = ChessSquare(algebraic: parts[3]) else { return false }
            let expectedRank = (side == .white) ? 5 : 2
            let capturedPawnRank = (side == .white) ? 4 : 3
            let capturedSq = ChessSquare(file: parsedEP.file, rank: capturedPawnRank)!
            // Validate EP target is on the legal rank, empty, and has an opposing pawn directly behind it
            if parsedEP.rank == expectedRank,
               newSquares[parsedEP.id] == nil,
               newSquares[capturedSq.id] == ChessPiece(side: side.opposite, type: .pawn) {
                ep = parsedEP
            }
        }

        let halfmove: Int
        if parts.count > 4 {
            guard let hm = Int(parts[4]), hm >= 0 else { return false }
            halfmove = hm
        } else {
            halfmove = 0
        }

        let fullmove: Int
        if parts.count > 5 {
            guard let fm = Int(parts[5]), fm >= 1 else { return false }
            fullmove = fm
        } else {
            fullmove = 1
        }

        // Verify candidate board does not leave the side NOT to move in check (impossible position)
        var candidate = self
        candidate.squares = newSquares
        candidate.sideToMove = side
        candidate.castlingRights = rights
        candidate.enPassantTarget = ep
        candidate.halfmoveClock = halfmove
        candidate.fullmoveNumber = fullmove
        candidate.turnRecords = []
        candidate.undoStack = []
        candidate.matchStartedAt = startedAt
        candidate.positionCounts = [:]
        candidate.status = .inProgress

        if candidate.isInCheck(side: side.opposite) {
            return false
        }

        let key = candidate.repetitionKey()
        candidate.positionCounts[key] = 1
        candidate.updateGameStatus()
        self = candidate
        return true
    }

    public func piece(at square: ChessSquare) -> ChessPiece? {
        squares[square.id]
    }

    public func toFEN() -> String {
        var rankStrings: [String] = []
        for rank in stride(from: 7, through: 0, by: -1) {
            var empty = 0
            var row = ""
            for file in 0..<8 {
                if let piece = squares[rank * 8 + file] {
                    if empty > 0 {
                        row.append("\(empty)")
                        empty = 0
                    }
                    row.append(piece.fenChar)
                } else {
                    empty += 1
                }
            }
            if empty > 0 { row.append("\(empty)") }
            rankStrings.append(row)
        }
        let boardPart = rankStrings.joined(separator: "/")
        let epPart = enPassantTarget?.algebraic ?? "-"
        return "\(boardPart) \(sideToMove.fenChar) \(castlingRights.fenString) \(epPart) \(halfmoveClock) \(fullmoveNumber)"
    }

    /// FIDE Art. 9.2 repetition key: includes en passant square ONLY if a legal en passant capture exists.
    private func repetitionKey() -> String {
        let fenParts = toFEN().split(separator: " ")
        let boardSideCastling = fenParts.prefix(3).joined(separator: " ")
        let epPart = hasLegalEnPassantCapture() ? (enPassantTarget?.algebraic ?? "-") : "-"
        return "\(boardSideCastling) \(epPart)"
    }

    private func hasLegalEnPassantCapture() -> Bool {
        guard let ep = enPassantTarget else { return false }
        let pawnRank = (sideToMove == .white) ? ep.rank - 1 : ep.rank + 1
        for df in [-1, 1] {
            guard let from = ChessSquare(file: ep.file + df, rank: pawnRank),
                  let piece = piece(at: from),
                  piece.side == sideToMove,
                  piece.type == .pawn else {
                continue
            }
            let move = ChessMove(from: from, to: ep, isEnPassant: true)
            var copy = self
            copy.applyUnchecked(move)
            if !copy.isInCheck(side: sideToMove) {
                return true
            }
        }
        return false
    }

    public func kingSquare(for side: ChessSide) -> ChessSquare? {
        for idx in 0..<64 {
            if let p = squares[idx], p.side == side, p.type == .king {
                return ChessSquare(file: idx % 8, rank: idx / 8)
            }
        }
        return nil
    }

    public func isInCheck(side: ChessSide) -> Bool {
        guard let kingSq = kingSquare(for: side) else { return false }
        return isSquareAttacked(kingSq, by: side.opposite)
    }

    public func isSquareAttacked(_ target: ChessSquare, by attacker: ChessSide) -> Bool {
        // Pawn attacks
        let pawnSourceRank = attacker == .white ? target.rank - 1 : target.rank + 1
        for df in [-1, 1] {
            if let sq = ChessSquare(file: target.file + df, rank: pawnSourceRank),
               let p = piece(at: sq), p.side == attacker, p.type == .pawn {
                return true
            }
        }

        // Knight attacks
        let knightOffsets = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
        for (df, dr) in knightOffsets {
            if let sq = target.offset(df: df, dr: dr),
               let p = piece(at: sq), p.side == attacker, p.type == .knight {
                return true
            }
        }

        // King attacks
        for df in -1...1 {
            for dr in -1...1 where !(df == 0 && dr == 0) {
                if let sq = target.offset(df: df, dr: dr),
                   let p = piece(at: sq), p.side == attacker, p.type == .king {
                    return true
                }
            }
        }

        // Orthogonal sliders (Rook / Queen)
        let orthoDirs = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        for (df, dr) in orthoDirs {
            var step = 1
            while let sq = target.offset(df: df * step, dr: dr * step) {
                if let p = piece(at: sq) {
                    if p.side == attacker && (p.type == .rook || p.type == .queen) {
                        return true
                    }
                    break
                }
                step += 1
            }
        }

        // Diagonal sliders (Bishop / Queen)
        let diagDirs = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
        for (df, dr) in diagDirs {
            var step = 1
            while let sq = target.offset(df: df * step, dr: dr * step) {
                if let p = piece(at: sq) {
                    if p.side == attacker && (p.type == .bishop || p.type == .queen) {
                        return true
                    }
                    break
                }
                step += 1
            }
        }

        return false
    }

    public func legalMoves(for side: ChessSide? = nil) -> [ChessMove] {
        guard !status.isGameOver else { return [] }
        let activeSide = side ?? sideToMove
        var result: [ChessMove] = []
        result.reserveCapacity(40)

        for idx in 0..<64 {
            guard let p = squares[idx], p.side == activeSide,
                  let from = ChessSquare(file: idx % 8, rank: idx / 8) else {
                continue
            }
            let candidates = pseudoLegalMoves(from: from, piece: p)
            for move in candidates {
                var copy = self
                copy.applyUnchecked(move)
                if !copy.isInCheck(side: activeSide) {
                    result.append(move)
                }
            }
        }
        return result
    }

    public func legalMoves(from square: ChessSquare) -> [ChessMove] {
        guard let p = piece(at: square), p.side == sideToMove, !status.isGameOver else { return [] }
        return pseudoLegalMoves(from: square, piece: p).filter { move in
            var copy = self
            copy.applyUnchecked(move)
            return !copy.isInCheck(side: sideToMove)
        }
    }

    private func pseudoLegalMoves(from: ChessSquare, piece: ChessPiece) -> [ChessMove] {
        var moves: [ChessMove] = []
        let side = piece.side

        switch piece.type {
        case .pawn:
            let dir = side == .white ? 1 : -1
            let startRank = side == .white ? 1 : 6
            let promoRank = side == .white ? 7 : 0

            if let oneStep = from.offset(df: 0, dr: dir), self.piece(at: oneStep) == nil {
                if oneStep.rank == promoRank {
                    for promo in ChessPieceType.promotionChoices {
                        moves.append(ChessMove(from: from, to: oneStep, promotion: promo))
                    }
                } else {
                    moves.append(ChessMove(from: from, to: oneStep))
                    if from.rank == startRank,
                       let twoStep = from.offset(df: 0, dr: dir * 2),
                       self.piece(at: twoStep) == nil {
                        moves.append(ChessMove(from: from, to: twoStep))
                    }
                }
            }

            for df in [-1, 1] {
                if let capSq = from.offset(df: df, dr: dir) {
                    if let target = self.piece(at: capSq), target.side != side {
                        if capSq.rank == promoRank {
                            for promo in ChessPieceType.promotionChoices {
                                moves.append(ChessMove(from: from, to: capSq, promotion: promo))
                            }
                        } else {
                            moves.append(ChessMove(from: from, to: capSq))
                        }
                    } else if let ep = enPassantTarget, ep == capSq {
                        let capturedRank = side == .white ? capSq.rank - 1 : capSq.rank + 1
                        if let capPawnSq = ChessSquare(file: capSq.file, rank: capturedRank),
                           self.piece(at: capPawnSq) == ChessPiece(side: side.opposite, type: .pawn) {
                            moves.append(ChessMove(from: from, to: capSq, isEnPassant: true))
                        }
                    }
                }
            }

        case .knight:
            let offsets = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]
            for (df, dr) in offsets {
                if let to = from.offset(df: df, dr: dr) {
                    if let target = self.piece(at: to), target.side == side { continue }
                    moves.append(ChessMove(from: from, to: to))
                }
            }

        case .bishop:
            appendSlidingMoves(from: from, side: side, dirs: [(1, 1), (1, -1), (-1, 1), (-1, -1)], into: &moves)

        case .rook:
            appendSlidingMoves(from: from, side: side, dirs: [(1, 0), (-1, 0), (0, 1), (0, -1)], into: &moves)

        case .queen:
            appendSlidingMoves(
                from: from,
                side: side,
                dirs: [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)],
                into: &moves
            )

        case .king:
            for df in -1...1 {
                for dr in -1...1 where !(df == 0 && dr == 0) {
                    if let to = from.offset(df: df, dr: dr) {
                        if let target = self.piece(at: to), target.side == side { continue }
                        moves.append(ChessMove(from: from, to: to))
                    }
                }
            }

            // Castling
            let homeRank = side == .white ? 0 : 7
            let canKS = side == .white ? castlingRights.whiteKingside : castlingRights.blackKingside
            let canQS = side == .white ? castlingRights.whiteQueenside : castlingRights.blackQueenside

            if from.file == 4 && from.rank == homeRank && !isSquareAttacked(from, by: side.opposite) {
                if canKS,
                   let fSq = ChessSquare(file: 5, rank: homeRank),
                   let gSq = ChessSquare(file: 6, rank: homeRank),
                   let hSq = ChessSquare(file: 7, rank: homeRank),
                   self.piece(at: fSq) == nil,
                   self.piece(at: gSq) == nil,
                   let rook = self.piece(at: hSq), rook.side == side, rook.type == .rook,
                   !isSquareAttacked(fSq, by: side.opposite),
                   !isSquareAttacked(gSq, by: side.opposite) {
                    moves.append(ChessMove(from: from, to: gSq, isCastleKingside: true))
                }

                if canQS,
                   let dSq = ChessSquare(file: 3, rank: homeRank),
                   let cSq = ChessSquare(file: 2, rank: homeRank),
                   let bSq = ChessSquare(file: 1, rank: homeRank),
                   let aSq = ChessSquare(file: 0, rank: homeRank),
                   self.piece(at: dSq) == nil,
                   self.piece(at: cSq) == nil,
                   self.piece(at: bSq) == nil,
                   let rook = self.piece(at: aSq), rook.side == side, rook.type == .rook,
                   !isSquareAttacked(dSq, by: side.opposite),
                   !isSquareAttacked(cSq, by: side.opposite) {
                    moves.append(ChessMove(from: from, to: cSq, isCastleQueenside: true))
                }
            }
        }

        return moves
    }

    private func appendSlidingMoves(
        from: ChessSquare,
        side: ChessSide,
        dirs: [(Int, Int)],
        into moves: inout [ChessMove]
    ) {
        for (df, dr) in dirs {
            var step = 1
            while let to = from.offset(df: df * step, dr: dr * step) {
                if let target = piece(at: to) {
                    if target.side != side {
                        moves.append(ChessMove(from: from, to: to))
                    }
                    break
                } else {
                    moves.append(ChessMove(from: from, to: to))
                }
                step += 1
            }
        }
    }

    private mutating func applyUnchecked(_ move: ChessMove) {
        guard let movingPiece = squares[move.from.id] else { return }
        let capturedPiece = squares[move.to.id]

        // Move piece
        squares[move.from.id] = nil
        if let promo = move.promotion {
            squares[move.to.id] = ChessPiece(side: movingPiece.side, type: promo)
        } else {
            squares[move.to.id] = movingPiece
        }

        // En passant capture
        if move.isEnPassant {
            let capturedRank = movingPiece.side == .white ? move.to.rank - 1 : move.to.rank + 1
            if let capSq = ChessSquare(file: move.to.file, rank: capturedRank) {
                squares[capSq.id] = nil
            }
        }

        // Castling rook shift
        if move.isCastleKingside {
            let rank = movingPiece.side == .white ? 0 : 7
            let rookFrom = ChessSquare(file: 7, rank: rank)!
            let rookTo = ChessSquare(file: 5, rank: rank)!
            squares[rookTo.id] = squares[rookFrom.id]
            squares[rookFrom.id] = nil
        } else if move.isCastleQueenside {
            let rank = movingPiece.side == .white ? 0 : 7
            let rookFrom = ChessSquare(file: 0, rank: rank)!
            let rookTo = ChessSquare(file: 3, rank: rank)!
            squares[rookTo.id] = squares[rookFrom.id]
            squares[rookFrom.id] = nil
        }

        // Update castling rights
        if movingPiece.type == .king {
            if movingPiece.side == .white {
                castlingRights.whiteKingside = false
                castlingRights.whiteQueenside = false
            } else {
                castlingRights.blackKingside = false
                castlingRights.blackQueenside = false
            }
        }
        invalidateRookCastling(at: move.from)
        invalidateRookCastling(at: move.to)

        // Update en passant target
        if movingPiece.type == .pawn && abs(move.to.rank - move.from.rank) == 2 {
            let epRank = (move.from.rank + move.to.rank) / 2
            enPassantTarget = ChessSquare(file: move.from.file, rank: epRank)
        } else {
            enPassantTarget = nil
        }

        // Clocks
        if movingPiece.type == .pawn || capturedPiece != nil || move.isEnPassant {
            halfmoveClock = 0
        } else {
            halfmoveClock += 1
        }
        if movingPiece.side == .black {
            fullmoveNumber += 1
        }

        sideToMove = movingPiece.side.opposite
    }

    private mutating func invalidateRookCastling(at square: ChessSquare) {
        if square.file == 0 && square.rank == 0 { castlingRights.whiteQueenside = false }
        if square.file == 7 && square.rank == 0 { castlingRights.whiteKingside = false }
        if square.file == 0 && square.rank == 7 { castlingRights.blackQueenside = false }
        if square.file == 7 && square.rank == 7 { castlingRights.blackKingside = false }
    }

    /// Lean move application for alpha-beta search nodes (skips SAN formatting, DateFormatters, and undo stack).
    @discardableResult
    public mutating func applySearchMove(_ move: ChessMove) -> Bool {
        guard !status.isGameOver else { return false }
        applyUnchecked(move)
        let key = repetitionKey()
        positionCounts[key, default: 0] += 1
        updateGameStatus()
        return true
    }

    @discardableResult
    public mutating func applyMove(
        _ move: ChessMove,
        at timestamp: Date = Date(),
        timeZone: TimeZone = .current
    ) -> Bool {
        let allLegal = legalMoves()
        guard let matched = allLegal.first(where: { $0.from == move.from && $0.to == move.to && $0.promotion == move.promotion }) else {
            return false
        }

        let movingSide = sideToMove
        let moveNum = fullmoveNumber
        let sanBase = formatSANBase(for: matched, among: allLegal)

        // Save undo snapshot
        undoStack.append(
            Snapshot(
                squares: squares,
                sideToMove: sideToMove,
                castlingRights: castlingRights,
                enPassantTarget: enPassantTarget,
                halfmoveClock: halfmoveClock,
                fullmoveNumber: fullmoveNumber,
                status: status,
                positionCounts: positionCounts
            )
        )

        applyUnchecked(matched)

        let key = repetitionKey()
        positionCounts[key, default: 0] += 1
        updateGameStatus()

        let checkSuffix: String
        if case .checkmate = status {
            checkSuffix = "#"
        } else if isInCheck(side: sideToMove) {
            checkSuffix = "+"
        } else {
            checkSuffix = ""
        }

        let previousTime = turnRecords.last?.timestamp ?? matchStartedAt
        let duration = max(0, timestamp.timeIntervalSince(previousTime))
        let record = TurnRecord(
            plyNumber: turnRecords.count + 1,
            moveNumber: moveNum,
            side: movingSide,
            move: matched,
            san: sanBase + checkSuffix,
            fenAfter: toFEN(),
            timestamp: timestamp,
            dateString: TurnClockFormatter.dateString(from: timestamp, timeZone: timeZone),
            timeString: TurnClockFormatter.timeString(from: timestamp, timeZone: timeZone),
            cityTimezoneCode: TurnClockFormatter.cityTimezoneCode(for: timestamp, timeZone: timeZone),
            durationSeconds: duration
        )
        turnRecords.append(record)
        return true
    }

    @discardableResult
    public mutating func undoLastMove() -> Bool {
        guard let snap = undoStack.popLast() else { return false }
        self.squares = snap.squares
        self.sideToMove = snap.sideToMove
        self.castlingRights = snap.castlingRights
        self.enPassantTarget = snap.enPassantTarget
        self.halfmoveClock = snap.halfmoveClock
        self.fullmoveNumber = snap.fullmoveNumber
        self.status = snap.status
        self.positionCounts = snap.positionCounts
        if !turnRecords.isEmpty {
            turnRecords.removeLast()
        }
        return true
    }

    public mutating func resign(side: ChessSide) {
        guard !status.isGameOver else { return }
        status = .resigned(winner: side.opposite)
    }

    private func formatSANBase(for move: ChessMove, among allLegal: [ChessMove]) -> String {
        if move.isCastleKingside { return "O-O" }
        if move.isCastleQueenside { return "O-O-O" }

        guard let piece = piece(at: move.from) else { return move.uciString }
        let isCapture = self.piece(at: move.to) != nil || move.isEnPassant

        var san = ""
        if piece.type == .pawn {
            if isCapture {
                let fileChar = Character(UnicodeScalar(Int(Character("a").asciiValue!) + move.from.file)!)
                san.append(fileChar)
                san.append("x")
            }
            san.append(move.to.algebraic)
            if let promo = move.promotion {
                san.append("=")
                san.append(promo.sanLetter)
            }
        } else {
            san.append(piece.type.sanLetter)
            let ambiguous = allLegal.filter { other in
                other.from != move.from &&
                other.to == move.to &&
                self.piece(at: other.from)?.type == piece.type
            }
            if !ambiguous.isEmpty {
                let sameFile = ambiguous.contains { $0.from.file == move.from.file }
                let sameRank = ambiguous.contains { $0.from.rank == move.from.rank }
                let fileChar = Character(UnicodeScalar(Int(Character("a").asciiValue!) + move.from.file)!)
                let rankChar = Character(UnicodeScalar(Int(Character("1").asciiValue!) + move.from.rank)!)
                if !sameFile {
                    san.append(fileChar)
                } else if !sameRank {
                    san.append(rankChar)
                } else {
                    san.append(fileChar)
                    san.append(rankChar)
                }
            }
            if isCapture { san.append("x") }
            san.append(move.to.algebraic)
        }
        return san
    }

    private mutating func updateGameStatus() {
        let nextMoves = legalMoves(for: sideToMove)
        if nextMoves.isEmpty {
            if isInCheck(side: sideToMove) {
                status = .checkmate(winner: sideToMove.opposite)
            } else {
                status = .stalemate
            }
            return
        }

        if halfmoveClock >= 100 {
            status = .drawFiftyMoveRule
            return
        }

        if let count = positionCounts[repetitionKey()], count >= 3 {
            status = .drawThreefoldRepetition
            return
        }

        if hasInsufficientMaterial() {
            status = .drawInsufficientMaterial
            return
        }

        status = .inProgress
    }

    private func hasInsufficientMaterial() -> Bool {
        var whiteMinors: [(ChessPieceType, Bool)] = []
        var blackMinors: [(ChessPieceType, Bool)] = []

        for idx in 0..<64 {
            guard let p = squares[idx] else { continue }
            switch p.type {
            case .pawn, .rook, .queen:
                return false
            case .king:
                continue
            case .bishop, .knight:
                let sq = ChessSquare(file: idx % 8, rank: idx / 8)!
                if p.side == .white {
                    whiteMinors.append((p.type, sq.isLightSquare))
                } else {
                    blackMinors.append((p.type, sq.isLightSquare))
                }
            }
        }

        let totalMinors = whiteMinors.count + blackMinors.count
        if totalMinors <= 1 { return true } // K vs K, K+B vs K, K+N vs K
        // Any number of bishops (for either/both sides) all on the same square color is a dead position
        let allMinors = whiteMinors + blackMinors
        if allMinors.allSatisfy({ $0.0 == .bishop }) {
            let firstColor = allMinors[0].1
            if allMinors.allSatisfy({ $0.1 == firstColor }) {
                return true
            }
        }
        return false
    }
}
