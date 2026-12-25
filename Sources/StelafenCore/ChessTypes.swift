import Foundation

public enum ChessSide: String, Codable, Hashable, Sendable, CaseIterable {
    case white
    case black

    public var opposite: ChessSide {
        self == .white ? .black : .white
    }

    public var displayName: String {
        self == .white ? "White" : "Black"
    }

    public var fenChar: Character {
        self == .white ? "w" : "b"
    }
}

public enum ChessPieceType: String, Codable, Hashable, Sendable, CaseIterable {
    case king
    case queen
    case rook
    case bishop
    case knight
    case pawn

    public var sanLetter: String {
        switch self {
        case .king: return "K"
        case .queen: return "Q"
        case .rook: return "R"
        case .bishop: return "B"
        case .knight: return "N"
        case .pawn: return ""
        }
    }

    public var uciPromotionChar: String {
        switch self {
        case .queen: return "q"
        case .rook: return "r"
        case .bishop: return "b"
        case .knight: return "n"
        case .king: return "k"
        case .pawn: return "p"
        }
    }

    public var displayName: String {
        rawValue.capitalized
    }

    public var materialValue: Int {
        switch self {
        case .pawn: return 100
        case .knight: return 320
        case .bishop: return 330
        case .rook: return 500
        case .queen: return 900
        case .king: return 20000
        }
    }

    public static let promotionChoices: [ChessPieceType] = [.queen, .rook, .bishop, .knight]
}

public struct ChessPiece: Codable, Hashable, Sendable {
    public let side: ChessSide
    public let type: ChessPieceType

    public init(side: ChessSide, type: ChessPieceType) {
        self.side = side
        self.type = type
    }

    public var fenChar: Character {
        let base: Character
        switch type {
        case .king: base = "k"
        case .queen: base = "q"
        case .rook: base = "r"
        case .bishop: base = "b"
        case .knight: base = "n"
        case .pawn: base = "p"
        }
        return side == .white ? Character(base.uppercased()) : base
    }

    public static func from(fenChar: Character) -> ChessPiece? {
        let side: ChessSide = fenChar.isUppercase ? .white : .black
        switch fenChar.lowercased() {
        case "k": return ChessPiece(side: side, type: .king)
        case "q": return ChessPiece(side: side, type: .queen)
        case "r": return ChessPiece(side: side, type: .rook)
        case "b": return ChessPiece(side: side, type: .bishop)
        case "n": return ChessPiece(side: side, type: .knight)
        case "p": return ChessPiece(side: side, type: .pawn)
        default: return nil
        }
    }
}

public struct ChessSquare: Codable, Hashable, Sendable, Identifiable {
    /// 0 = a-file, 7 = h-file
    public let file: Int
    /// 0 = rank 1, 7 = rank 8
    public let rank: Int

    public var id: Int { rank * 8 + file }

    public init?(file: Int, rank: Int) {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        self.file = file
        self.rank = rank
    }

    public init?(algebraic: String) {
        let chars = Array(algebraic.lowercased())
        guard chars.count == 2,
              let fAscii = chars[0].asciiValue,
              let rAscii = chars[1].asciiValue else {
            return nil
        }
        let f = Int(fAscii) - Int(Character("a").asciiValue!)
        let r = Int(rAscii) - Int(Character("1").asciiValue!)
        self.init(file: f, rank: r)
    }

    public var algebraic: String {
        let fChar = Character(UnicodeScalar(Int(Character("a").asciiValue!) + file)!)
        let rChar = Character(UnicodeScalar(Int(Character("1").asciiValue!) + rank)!)
        return "\(fChar)\(rChar)"
    }

    /// Standard FIDE chessboard polarity: a1 (0,0) is dark; h1 (7,0) and a8 (0,7) are light.
    public var isLightSquare: Bool {
        (file + rank) % 2 == 1
    }

    public func offset(df: Int, dr: Int) -> ChessSquare? {
        ChessSquare(file: file + df, rank: rank + dr)
    }
}

public struct CastlingRights: Codable, Equatable, Hashable, Sendable {
    public var whiteKingside: Bool
    public var whiteQueenside: Bool
    public var blackKingside: Bool
    public var blackQueenside: Bool

    public static let all = CastlingRights(
        whiteKingside: true,
        whiteQueenside: true,
        blackKingside: true,
        blackQueenside: true
    )

    public static let none = CastlingRights(
        whiteKingside: false,
        whiteQueenside: false,
        blackKingside: false,
        blackQueenside: false
    )

    public init(
        whiteKingside: Bool,
        whiteQueenside: Bool,
        blackKingside: Bool,
        blackQueenside: Bool
    ) {
        self.whiteKingside = whiteKingside
        self.whiteQueenside = whiteQueenside
        self.blackKingside = blackKingside
        self.blackQueenside = blackQueenside
    }

    public var fenString: String {
        var s = ""
        if whiteKingside { s.append("K") }
        if whiteQueenside { s.append("Q") }
        if blackKingside { s.append("k") }
        if blackQueenside { s.append("q") }
        return s.isEmpty ? "-" : s
    }
}

public struct ChessMove: Codable, Equatable, Hashable, Sendable {
    public let from: ChessSquare
    public let to: ChessSquare
    public let promotion: ChessPieceType?
    public let isEnPassant: Bool
    public let isCastleKingside: Bool
    public let isCastleQueenside: Bool

    public init(
        from: ChessSquare,
        to: ChessSquare,
        promotion: ChessPieceType? = nil,
        isEnPassant: Bool = false,
        isCastleKingside: Bool = false,
        isCastleQueenside: Bool = false
    ) {
        self.from = from
        self.to = to
        self.promotion = promotion
        self.isEnPassant = isEnPassant
        self.isCastleKingside = isCastleKingside
        self.isCastleQueenside = isCastleQueenside
    }

    public var uciString: String {
        let promo = promotion?.uciPromotionChar ?? ""
        return "\(from.algebraic)\(to.algebraic)\(promo)"
    }
}

public enum GameStatus: Codable, Equatable, Sendable {
    case inProgress
    case checkmate(winner: ChessSide)
    case stalemate
    case drawInsufficientMaterial
    case drawFiftyMoveRule
    case drawThreefoldRepetition
    case resigned(winner: ChessSide)

    public var isGameOver: Bool {
        self != .inProgress
    }

    public var displayText: String {
        switch self {
        case .inProgress:
            return "In Progress"
        case .checkmate(let winner):
            return "Checkmate — \(winner.displayName) wins"
        case .stalemate:
            return "Draw — Stalemate"
        case .drawInsufficientMaterial:
            return "Draw — Insufficient Material"
        case .drawFiftyMoveRule:
            return "Draw — 50-Move Rule"
        case .drawThreefoldRepetition:
            return "Draw — Threefold Repetition"
        case .resigned(let winner):
            return "\(winner.opposite.displayName) resigned — \(winner.displayName) wins"
        }
    }
}

public struct TurnRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let plyNumber: Int
    public let moveNumber: Int
    public let side: ChessSide
    public let move: ChessMove
    public let san: String
    public let fenAfter: String
    public let timestamp: Date
    public let dateString: String
    public let timeString: String
    public let cityTimezoneCode: String
    public let durationSeconds: TimeInterval

    public init(
        plyNumber: Int,
        moveNumber: Int,
        side: ChessSide,
        move: ChessMove,
        san: String,
        fenAfter: String,
        timestamp: Date,
        dateString: String,
        timeString: String,
        cityTimezoneCode: String,
        durationSeconds: TimeInterval
    ) {
        self.id = plyNumber
        self.plyNumber = plyNumber
        self.moveNumber = moveNumber
        self.side = side
        self.move = move
        self.san = san
        self.fenAfter = fenAfter
        self.timestamp = timestamp
        self.dateString = dateString
        self.timeString = timeString
        self.cityTimezoneCode = cityTimezoneCode
        self.durationSeconds = durationSeconds
    }
}
