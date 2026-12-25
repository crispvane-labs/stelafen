import Foundation

public enum MoveQualityTag: String, Codable, Equatable, Sendable {
    case best = "Best"
    case good = "Good"
    case inaccuracy = "Inaccuracy"
    case mistake = "Mistake"
    case blunder = "Blunder"

    public static func from(centipawnLoss: Int) -> MoveQualityTag {
        let loss = max(0, centipawnLoss)
        switch loss {
        case 0...20: return .best
        case 21...60: return .good
        case 61...120: return .inaccuracy
        case 121...250: return .mistake
        default: return .blunder
        }
    }
}

public struct MoveEvaluationRecord: Codable, Equatable, Sendable {
    public let plyNumber: Int
    public let side: ChessSide
    public let san: String
    public let centipawnLoss: Int
    public let quality: MoveQualityTag
    public let bestAlternativeUCI: String?

    public init(
        plyNumber: Int,
        side: ChessSide,
        san: String,
        centipawnLoss: Int,
        bestAlternativeUCI: String? = nil
    ) {
        self.plyNumber = plyNumber
        self.side = side
        self.san = san
        self.centipawnLoss = max(0, centipawnLoss)
        self.quality = MoveQualityTag.from(centipawnLoss: centipawnLoss)
        self.bestAlternativeUCI = bestAlternativeUCI
    }
}

public struct OpponentCalibration: Equatable, Sendable {
    public let targetElo: Int
    public let searchDepth: Int
    public let centipawnBand: Int

    public static func forTargetElo(_ elo: Int) -> OpponentCalibration {
        let clamped = max(600, min(2200, elo))
        let depth: Int
        let band: Int
        switch clamped {
        case ..<950:
            depth = 1
            band = 150
        case 950..<1350:
            depth = 2
            band = 85
        case 1350..<1700:
            depth = 2
            band = 40
        default:
            depth = 3
            band = 15
        }
        return OpponentCalibration(targetElo: clamped, searchDepth: depth, centipawnBand: band)
    }
}

public struct UserSkillProfile: Codable, Equatable, Sendable {
    public var matchesPlayed: Int
    public var lastMatchEstimatedElo: Int
    public var nextOpponentTargetElo: Int
    public var lastMatchACPL: Double
    public var lastMatchBlunders: Int
    public var lastMatchMistakes: Int
    public var lastMatchInaccuracies: Int
    public var recurringFocusNote: String

    public static let initial = UserSkillProfile(
        matchesPlayed: 0,
        lastMatchEstimatedElo: 1100,
        nextOpponentTargetElo: 1175,
        lastMatchACPL: 65.0,
        lastMatchBlunders: 0,
        lastMatchMistakes: 0,
        lastMatchInaccuracies: 0,
        recurringFocusNote: "Develop pieces cleanly, castle early, and watch tactical threats."
    )

    public init(
        matchesPlayed: Int,
        lastMatchEstimatedElo: Int,
        nextOpponentTargetElo: Int,
        lastMatchACPL: Double,
        lastMatchBlunders: Int,
        lastMatchMistakes: Int,
        lastMatchInaccuracies: Int,
        recurringFocusNote: String
    ) {
        self.matchesPlayed = matchesPlayed
        self.lastMatchEstimatedElo = lastMatchEstimatedElo
        self.nextOpponentTargetElo = nextOpponentTargetElo
        self.lastMatchACPL = lastMatchACPL
        self.lastMatchBlunders = lastMatchBlunders
        self.lastMatchMistakes = lastMatchMistakes
        self.lastMatchInaccuracies = lastMatchInaccuracies
        self.recurringFocusNote = recurringFocusNote
    }
}

public final class AdaptiveSkillManager: @unchecked Sendable {
    private let lock = NSLock()
    private let profileURL: URL
    private var _profile: UserSkillProfile

    public var profile: UserSkillProfile {
        lock.lock()
        defer { lock.unlock() }
        return _profile
    }

    public init(profileURL: URL? = nil) {
        if let profileURL {
            self.profileURL = profileURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.profileURL = appSupport
                .appendingPathComponent("Stelafen", isDirectory: true)
                .appendingPathComponent("skill_profile.json")
        }

        if let data = try? Data(contentsOf: self.profileURL),
           let decoded = try? JSONDecoder().decode(UserSkillProfile.self, from: data) {
            self._profile = Self.normalized(decoded)
        } else {
            self._profile = .initial
        }
    }

    private static func normalized(_ raw: UserSkillProfile) -> UserSkillProfile {
        let est = max(600, min(2100, raw.lastMatchEstimatedElo))
        let target = max(650, min(2200, raw.nextOpponentTargetElo))
        let acpl = raw.lastMatchACPL.isFinite ? max(0.0, min(500.0, raw.lastMatchACPL)) : 65.0
        return UserSkillProfile(
            matchesPlayed: max(0, raw.matchesPlayed),
            lastMatchEstimatedElo: est,
            nextOpponentTargetElo: target,
            lastMatchACPL: acpl,
            lastMatchBlunders: max(0, raw.lastMatchBlunders),
            lastMatchMistakes: max(0, raw.lastMatchMistakes),
            lastMatchInaccuracies: max(0, raw.lastMatchInaccuracies),
            recurringFocusNote: String(raw.recurringFocusNote.prefix(240))
        )
    }

    public var currentCalibration: OpponentCalibration {
        OpponentCalibration.forTargetElo(profile.nextOpponentTargetElo)
    }

    /// Maps Average Centipawn Loss (ACPL) to an estimated chess skill Elo (clamped 600...2100).
    public static func estimateElo(fromACPL acpl: Double) -> Int {
        let clampedACPL = max(5.0, min(350.0, acpl))
        // Smooth exponential curve: ACPL 15 -> ~2000, ACPL 50 -> ~1450, ACPL 100 -> ~1050, ACPL 200 -> ~700
        let raw = 2300.0 * exp(-0.0082 * clampedACPL)
        return max(600, min(2100, Int(raw.rounded())))
    }

    /// Calibrates the next match to be slightly more difficult (+50 to +100 Elo above the user's last match).
    public static func nextTargetElo(fromUserLastMatchElo userElo: Int, userWon: Bool) -> Int {
        let offset = userWon ? 90 : 60
        return max(650, min(2200, userElo + offset))
    }

    @discardableResult
    public func recordCompletedMatch(
        userSide: ChessSide,
        gameStatus: GameStatus,
        evaluations: [MoveEvaluationRecord]
    ) -> UserSkillProfile {
        let userEvals = evaluations.filter { $0.side == userSide }
        guard !userEvals.isEmpty else { return profile }

        let totalLoss = userEvals.reduce(0) { $0 + $1.centipawnLoss }
        let acpl = Double(totalLoss) / Double(userEvals.count)
        let blunders = userEvals.filter { $0.quality == .blunder }.count
        let mistakes = userEvals.filter { $0.quality == .mistake }.count
        let inaccuracies = userEvals.filter { $0.quality == .inaccuracy }.count

        let userWon: Bool
        switch gameStatus {
        case .checkmate(let winner), .resigned(let winner):
            userWon = (winner == userSide)
        default:
            userWon = false
        }

        let estimatedElo = Self.estimateElo(fromACPL: acpl)
        let nextTarget = Self.nextTargetElo(fromUserLastMatchElo: estimatedElo, userWon: userWon)

        let focusNote: String
        if blunders >= 2 {
            focusNote = "Check for hanging pieces and 1-move tactical threats before committing."
        } else if mistakes >= 2 {
            focusNote = "Tighten middlegame piece coordination and avoid weakening pawn structure."
        } else if inaccuracies >= 3 {
            focusNote = "Improve candidate-move calculation and endgame king activity."
        } else {
            focusNote = "Strong accuracy last match — test deeper positional and tactical pressure."
        }

        lock.lock()
        let updated = UserSkillProfile(
            matchesPlayed: _profile.matchesPlayed + 1,
            lastMatchEstimatedElo: estimatedElo,
            nextOpponentTargetElo: nextTarget,
            lastMatchACPL: acpl,
            lastMatchBlunders: blunders,
            lastMatchMistakes: mistakes,
            lastMatchInaccuracies: inaccuracies,
            recurringFocusNote: focusNote
        )
        _profile = updated
        persistLocked()
        lock.unlock()
        return updated
    }

    public func resetProfile() {
        lock.lock()
        _profile = .initial
        persistLocked()
        lock.unlock()
    }

    private func persistLocked() {
        do {
            let dir = profileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(_profile)
            try data.write(to: profileURL, options: .atomic)
        } catch {
            // Non-fatal persistence failure
        }
    }
}
