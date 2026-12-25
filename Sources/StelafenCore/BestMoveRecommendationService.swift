import Foundation

public struct WinProbabilityStats: Equatable, Sendable {
    public let whiteWinPercent: Double
    public let drawPercent: Double
    public let blackWinPercent: Double

    public init(whiteWinPercent: Double, drawPercent: Double, blackWinPercent: Double) {
        self.whiteWinPercent = whiteWinPercent
        self.drawPercent = drawPercent
        self.blackWinPercent = blackWinPercent
    }

    /// Computes dynamic White Win / Draw / Black Win percentages (summing to 100.0%)
    /// from an evaluation score in centipawns from White's perspective.
    public static func fromWhiteCentipawns(_ whiteCentipawns: Int) -> WinProbabilityStats {
        let clamped = max(-2000, min(2000, whiteCentipawns))
        let cp = Double(clamped)

        // Expected score in [0, 1] using standard logistic chess curve
        let expectedWhite = 1.0 / (1.0 + pow(10.0, -cp / 400.0))
        // Draw probability peaks near equal positions (~30%) and tapers off smoothly as advantage grows
        let rawDraw = 0.30 * exp(-abs(cp) / 380.0)
        let maxDraw = min(rawDraw, 2.0 * min(expectedWhite, 1.0 - expectedWhite))
        let whiteWin = max(0.0, expectedWhite - maxDraw / 2.0)
        let blackWin = max(0.0, (1.0 - expectedWhite) - maxDraw / 2.0)

        let wPct = (whiteWin * 1000.0).rounded() / 10.0
        let bPct = (blackWin * 1000.0).rounded() / 10.0
        let dPct = max(0.0, ((100.0 - wPct - bPct) * 10.0).rounded() / 10.0)
        return WinProbabilityStats(whiteWinPercent: wPct, drawPercent: dPct, blackWinPercent: bPct)
    }

    public var inlineSummary: String {
        String(
            format: "White Win: %.1f%% | Draw: %.1f%% | Black Win: %.1f%%",
            whiteWinPercent,
            drawPercent,
            blackWinPercent
        )
    }
}

public struct BestMoveCandidate: Equatable, Sendable {
    public let move: ChessMove
    public let san: String
    public let side: ChessSide
    /// Centipawns from the side-to-move's perspective.
    public let moverCentipawns: Int
    /// Centipawns from White's perspective (+ favors White, - favors Black).
    public let whiteCentipawns: Int
    public let winStats: WinProbabilityStats
    public let principalVariationSAN: [String]
    public let classification: String

    public init(
        move: ChessMove,
        san: String,
        side: ChessSide,
        moverCentipawns: Int,
        whiteCentipawns: Int,
        winStats: WinProbabilityStats,
        principalVariationSAN: [String],
        classification: String
    ) {
        self.move = move
        self.san = san
        self.side = side
        self.moverCentipawns = moverCentipawns
        self.whiteCentipawns = whiteCentipawns
        self.winStats = winStats
        self.principalVariationSAN = principalVariationSAN
        self.classification = classification
    }

    public var formattedWhiteScore: String {
        if abs(whiteCentipawns) >= 18_000 {
            return whiteCentipawns > 0 ? "+M" : "-M"
        }
        let pawns = Double(whiteCentipawns) / 100.0
        return String(format: "%+.2f", pawns)
    }
}

public struct BestMovePositionAnalysis: Equatable, Sendable {
    public let sideToMove: ChessSide
    public let bestCandidate: BestMoveCandidate
    public let candidates: [BestMoveCandidate]

    public init(sideToMove: ChessSide, bestCandidate: BestMoveCandidate, candidates: [BestMoveCandidate]) {
        self.sideToMove = sideToMove
        self.bestCandidate = bestCandidate
        self.candidates = candidates
    }
}

public struct GeneratedBestMoveReport: Equatable, Sendable {
    public let filename: String
    public let matchSubfolderName: String
    public let markdown: String
    public let analysis: BestMovePositionAnalysis
    public let sourceLabel: String
    public let generatedAt: Date

    public init(
        filename: String,
        matchSubfolderName: String,
        markdown: String,
        analysis: BestMovePositionAnalysis,
        sourceLabel: String,
        generatedAt: Date
    ) {
        self.filename = filename
        self.matchSubfolderName = matchSubfolderName
        self.markdown = markdown
        self.analysis = analysis
        self.sourceLabel = sourceLabel
        self.generatedAt = generatedAt
    }
}

public final class BestMoveRecommendationService: @unchecked Sendable {
    private let aiClient: AIFallbackClient

    public init(aiClient: AIFallbackClient = AIFallbackClient()) {
        self.aiClient = aiClient
    }

    /// Filename template: `2026-12-26_05-43-33_AEDT_Stelafen_Best_Move.md`
    public static func makeFilename(date: Date, timeZone: TimeZone = .current) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = df.string(from: date)
        let tzCode = sanitizePathComponent(timeZone.abbreviation(for: date) ?? "UTC")
        return "\(stamp)_\(tzCode)_Stelafen_Best_Move.md"
    }

    /// Match-scoped subfolder name nested under `Best Move Recommendations/`:
    /// Based on the date, timestamp, and city timezone when the first chess move was made.
    /// Example: `2026-12-26_05-43-33_Melbourne_AEDT Best Move Recommendations`
    public static func makeMatchSubfolderName(
        firstMoveRecord: TurnRecord?,
        matchStartedAt: Date,
        timeZone: TimeZone = .current
    ) -> String {
        if let first = firstMoveRecord {
            let safeDate = sanitizePathComponent(first.dateString)
            let safeTime = sanitizePathComponent(first.timeString.replacingOccurrences(of: ":", with: "-"))
            let safeCityTZ = sanitizePathComponent(first.cityTimezoneCode)
            return "\(safeDate)_\(safeTime)_\(safeCityTZ) Best Move Recommendations"
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = df.string(from: matchStartedAt)
        let cityTZ = sanitizePathComponent(TurnClockFormatter.cityTimezoneCode(for: matchStartedAt, timeZone: timeZone))
        return "\(stamp)_\(cityTZ) Best Move Recommendations"
    }

    private static func sanitizePathComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .unicodeScalars
            .map { allowed.contains($0) ? String($0) : "_" }
            .joined()
        let collapsed = cleaned.replacingOccurrences(of: "_+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return collapsed.isEmpty ? "Unknown" : collapsed
    }

    /// Computes the best move and up to 4 top candidate moves with principal variations and dynamic win %.
    public static func analyzePosition(on board: ChessBoard, depth: Int = 2) -> BestMovePositionAnalysis? {
        guard !board.status.isGameOver else { return nil }
        let scored = ChessSearchEngine.topCandidateMoves(on: board, depth: depth, limit: 4)
        guard let top = scored.first else { return nil }

        let side = board.sideToMove
        let bestMoverCP = top.centipawns

        var candidates: [BestMoveCandidate] = []
        for (idx, item) in scored.enumerated() {
            var copy = board
            guard copy.applyMove(item.move, at: Date(), timeZone: .current),
                  let san = copy.turnRecords.last?.san else {
                continue
            }
            let whiteCP = (side == .white) ? item.centipawns : -item.centipawns
            let stats = WinProbabilityStats.fromWhiteCentipawns(whiteCP)
            let pv = buildPrincipalVariation(startingAfter: copy, firstSAN: san, plies: 3)
            let delta = max(0, bestMoverCP - item.centipawns)
            let classification: String
            if idx == 0 {
                classification = (scored.count > 1 && (bestMoverCP - scored[1].centipawns) >= 120)
                    ? "Great !"
                    : "Best ★"
            } else if delta <= 35 {
                classification = "Good"
            } else if delta <= 110 {
                classification = "Inaccuracy ?!"
            } else if delta <= 250 {
                classification = "Mistake ?"
            } else {
                classification = "Blunder ??"
            }

            candidates.append(
                BestMoveCandidate(
                    move: item.move,
                    san: san,
                    side: side,
                    moverCentipawns: item.centipawns,
                    whiteCentipawns: whiteCP,
                    winStats: stats,
                    principalVariationSAN: pv,
                    classification: classification
                )
            )
        }

        guard let bestCandidate = candidates.first else { return nil }
        return BestMovePositionAnalysis(
            sideToMove: side,
            bestCandidate: bestCandidate,
            candidates: candidates
        )
    }

    private static func buildPrincipalVariation(startingAfter boardAfterFirst: ChessBoard, firstSAN: String, plies: Int) -> [String] {
        var pv = [firstSAN]
        var cursor = boardAfterFirst
        for _ in 0..<plies {
            guard !cursor.status.isGameOver,
                  let nextBest = ChessSearchEngine.topCandidateMoves(on: cursor, depth: 1, limit: 1).first else {
                break
            }
            if cursor.applyMove(nextBest.move, at: Date(), timeZone: .current),
               let san = cursor.turnRecords.last?.san {
                pv.append(san)
            } else {
                break
            }
        }
        return pv
    }

    public static func isCompleteRecommendationMarkdown(_ text: String) -> Bool {
        let requiredHeadings = [
            "## 1. Position Assessment",
            "## 2. Candidate Moves & Calculation",
            "## 3. Objective Evaluation & Move Classification",
            "## 4. Strategic Plan & Practical Takeaway",
            "## 5. Three Possible End Game Outcomes"
        ]
        var lastIndex = text.startIndex
        for heading in requiredHeadings {
            guard let range = text.range(of: heading, options: [.caseInsensitive], range: lastIndex..<text.endIndex) else {
                return false
            }
            lastIndex = range.upperBound
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lastChar = trimmed.last, !trimmed.hasSuffix("...") else { return false }
        return ".!?)\"`*".contains(lastChar)
    }

    public func generateRecommendation(
        board: ChessBoard,
        evaluations: [MoveEvaluationRecord],
        keys: [ResolvedAPIKey],
        consentGranted: Bool,
        generatedAt: Date = Date(),
        timeZone: TimeZone = .current
    ) async -> GeneratedBestMoveReport? {
        guard let analysis = Self.analyzePosition(on: board, depth: 2) else { return nil }
        let filename = Self.makeFilename(date: generatedAt, timeZone: timeZone)
        let subfolder = Self.makeMatchSubfolderName(
            firstMoveRecord: board.turnRecords.first,
            matchStartedAt: board.matchStartedAt,
            timeZone: timeZone
        )

        var bodySection: String?
        var sourceLabel = "Offline Grandmaster Engine"

        if consentGranted && !keys.isEmpty {
            let prompt = buildAIPrompt(board: board, analysis: analysis, evaluations: evaluations)
            if let outcome = try? await aiClient.complete(
                prompt: prompt,
                keys: keys,
                consentGranted: consentGranted
            ) {
                let candidate = outcome.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count > 200 && Self.isCompleteRecommendationMarkdown(candidate) {
                    bodySection = candidate
                    sourceLabel = "AI Grandmaster Coach via \(outcome.usedKeyLabel) (\(outcome.usedProvider.displayName))"
                }
            }
        }

        let finalBody = bodySection ?? buildOfflineGrandmasterBody(board: board, analysis: analysis, evaluations: evaluations)
        let header = buildHeader(
            board: board,
            analysis: analysis,
            sourceLabel: sourceLabel,
            generatedAt: generatedAt,
            timeZone: timeZone
        )
        let markdown = header + "\n" + finalBody + "\n"

        return GeneratedBestMoveReport(
            filename: filename,
            matchSubfolderName: subfolder,
            markdown: markdown,
            analysis: analysis,
            sourceLabel: sourceLabel,
            generatedAt: generatedAt
        )
    }

    private func buildHeader(
        board: ChessBoard,
        analysis: BestMovePositionAnalysis,
        sourceLabel: String,
        generatedAt: Date,
        timeZone: TimeZone
    ) -> String {
        let best = analysis.bestCandidate
        let stamp = TurnClockFormatter.dateString(from: generatedAt, timeZone: timeZone)
            + " "
            + TurnClockFormatter.timeString(from: generatedAt, timeZone: timeZone)
        let tzLabel = TurnClockFormatter.cityTimezoneCode(for: generatedAt, timeZone: timeZone)

        return """
        # Stelafen Best Move Recommendation

        - **Best Move:** `\(best.san)` (\(best.side.displayName)) — **\(best.winStats.inlineSummary)**
        - **Objective Evaluation:** `\(best.formattedWhiteScore)` (`\(best.classification)`)
        - **Move Number / Turn:** Move \(board.fullmoveNumber) (\(board.sideToMove.displayName) to move)
        - **Generated:** \(stamp) — \(tzLabel)
        - **Analysis Source:** \(sourceLabel)

        ---
        """
    }

    private func buildAIPrompt(
        board: ChessBoard,
        analysis: BestMovePositionAnalysis,
        evaluations: [MoveEvaluationRecord]
    ) -> AIRequestPrompt {
        let best = analysis.bestCandidate
        let candidateSummary = analysis.candidates.enumerated().map { idx, c in
            "\(idx + 1). \(c.san) (Eval: \(c.formattedWhiteScore), \(c.classification), \(c.winStats.inlineSummary), PV: \(c.principalVariationSAN.joined(separator: " ")))"
        }.joined(separator: "\n")

        let recentMoves = board.turnRecords.suffix(10).map { r in
            "\(r.moveNumber). \(r.side == .white ? "W" : "B") \(r.san)"
        }.joined(separator: ", ")

        let avgCPL: Double = evaluations.isEmpty ? 0 :
            Double(evaluations.reduce(0) { $0 + $1.centipawnLoss }) / Double(evaluations.count)

        let system = """
        You are an International Chess Grandmaster writing a clear, practical, plain-English Best Move Recommendation with standard algebraic chess notation.
        You MUST include ALL FIVE markdown headings in this exact order and complete every sentence:
        ## 1. Position Assessment
        ## 2. Candidate Moves & Calculation
        ## 3. Objective Evaluation & Move Classification
        ## 4. Strategic Plan & Practical Takeaway
        ## 5. Three Possible End Game Outcomes (Highest Probabilities)
        Do not include any preamble before ## 1. Position Assessment. Keep every section concise, concrete, and grounded strictly in the provided FEN and engine candidates.
        """

        let user = """
        Current FEN: \(board.toFEN())
        Side to Move: \(board.sideToMove.displayName) (Move \(board.fullmoveNumber))
        Recent Moves: \(recentMoves.isEmpty ? "Opening position (no moves played yet)" : recentMoves)
        Engine Best Move: \(best.san) — \(best.winStats.inlineSummary) (Eval: \(best.formattedWhiteScore), Grade: \(best.classification))
        Average Centipawn Loss So Far: \(String(format: "%.1f", avgCPL))
        Top Candidate Moves & Principal Variations:
        \(candidateSummary)

        Write the 5-section Grandmaster analysis now:
        1. Position Assessment: King Safety, Material & Piece Activity, Pawn Structure & Weaknesses, Opponent's Last Move & Threats.
        2. Candidate Moves & Calculation: Forcing Moves First, Principal Variation (PV), and why alternative candidate moves are less effective.
        3. Objective Evaluation & Move Classification: Evaluation score (\(best.formattedWhiteScore)), dynamic win/draw/loss percentages (\(best.winStats.inlineSummary)), move grade (\(best.classification)), and accuracy context.
        4. Strategic Plan & Practical Takeaway: Next-phase plan and practical human advice.
        5. Three Possible End Game Outcomes (Highest Probabilities): Three concrete most likely endgame scenarios with estimated probability percentages summing to 100% and how each side reaches or avoids them.
        """

        return AIRequestPrompt(systemPrompt: system, userPrompt: user, maxTokens: 1600)
    }

    private func buildOfflineGrandmasterBody(
        board: ChessBoard,
        analysis: BestMovePositionAnalysis,
        evaluations: [MoveEvaluationRecord]
    ) -> String {
        let best = analysis.bestCandidate
        let side = analysis.sideToMove
        let opponent = side.opposite
        let inCheck = board.isInCheck(side: side)
        let lastTurn = board.turnRecords.last

        // Material balance from White's perspective
        var whiteMaterial = 0
        var blackMaterial = 0
        for piece in board.squares.compactMap({ $0 }) where piece.type != .king {
            if piece.side == .white { whiteMaterial += piece.type.materialValue }
            else { blackMaterial += piece.type.materialValue }
        }
        let matDiff = whiteMaterial - blackMaterial
        let matSummary: String
        if matDiff == 0 {
            matSummary = "Material is level (\(whiteMaterial / 100) points each), so piece activity and initiative decide the position."
        } else if matDiff > 0 {
            matSummary = "White holds a +\(String(format: "%.1f", Double(matDiff) / 100.0)) pawn material edge; White should simplify cleanly while Black seeks active counterplay."
        } else {
            matSummary = "Black holds a +\(String(format: "%.1f", Double(-matDiff) / 100.0)) pawn material edge; Black should consolidate while White looks for tactical activity."
        }

        let lastMoveNote = lastTurn.map {
            "The last move played was `\($0.san)` by \($0.side.displayName). Check for immediate tactical consequences, newly opened lines, or undefended pieces created by `\($0.san)`."
        } ?? "This is the opening position with no prior moves played yet; prioritize central control, rapid minor-piece development, and early king safety."

        let kingSafetyNote = inCheck
            ? "\(side.displayName)'s king is currently **in check**, so neutralizing the check takes absolute priority over slower positional plans."
            : "Both kings should be evaluated for pawn-shield integrity, open files nearby, and whether castling or king centralization is safer."

        var candidateBullets = ""
        for (idx, c) in analysis.candidates.enumerated() {
            let pvLine = c.principalVariationSAN.joined(separator: " ")
            candidateBullets += "- **Option \(idx + 1) — `\(c.san)`** (\(c.classification), Eval `\(c.formattedWhiteScore)`, \(c.winStats.inlineSummary)): Expected continuation `\(pvLine)`.\n"
        }

        let avgCPL: Double = evaluations.isEmpty ? 0 :
            Double(evaluations.reduce(0) { $0 + $1.centipawnLoss }) / Double(evaluations.count)
        let accuracyPct = max(0.0, min(100.0, 100.0 - avgCPL * 0.45))

        // Three highest-probability endgame outcomes anchored to dynamic win/draw/loss stats
        let outcomes: [(String, Double, String)] = [
            (
                "White Converts an Advantageous Endgame",
                best.winStats.whiteWinPercent,
                "Following `\(best.san)` and disciplined piece coordination, White trades into a favorable pawn or rook endgame and promotes a passed pawn or wins decisive material."
            ),
            (
                "Balanced Drawn Endgame",
                best.winStats.drawPercent,
                "Both sides neutralize tactical threats accurately, liquidate minor pieces into a symmetrical rook or opposite-colored bishop endgame, and split the point."
            ),
            (
                "Black Seizes Initiative and Wins the Endgame",
                best.winStats.blackWinPercent,
                "Black activates heavy pieces along open files, targets weak pawns or an exposed king, and converts an extra pawn or mating attack in the final phase."
            )
        ].sorted { $0.1 > $1.1 }

        let outcomeLines = outcomes.enumerated().map { idx, item in
            "\(idx + 1). **\(item.0) (\(String(format: "%.1f", item.1))%):** \(item.2)"
        }.joined(separator: "\n")

        return """
        ## 1. Position Assessment
        - **King Safety:** \(kingSafetyNote)
        - **Material & Piece Activity:** \(matSummary)
        - **Pawn Structure & Weaknesses:** Watch for isolated or backward pawns and protect key central outposts before launching flank attacks.
        - **Opponent's Last Move & Threats:** \(lastMoveNote)

        ## 2. Candidate Moves & Calculation
        - **Forcing Moves First:** Always scan checks, captures, and direct threats before quiet positional improvements.
        \(candidateBullets.trimmingCharacters(in: .newlines))
        - **Principal Variation (PV):** `\(best.principalVariationSAN.joined(separator: " "))` keeps maximum control for \(side.displayName) while limiting \(opponent.displayName)'s counterplay.

        ## 3. Objective Evaluation & Move Classification
        - **Recommended Move:** `\(best.san)` — **\(best.winStats.inlineSummary)**
        - **Evaluation Score:** `\(best.formattedWhiteScore)` (White perspective)
        - **Move Grade:** **\(best.classification)**
        - **Match Accuracy Context:** Average centipawn loss across recorded turns is `\(String(format: "%.1f", avgCPL))` (estimated accuracy `\(String(format: "%.1f", accuracyPct))%`).

        ## 4. Strategic Plan & Practical Takeaway
        - **Next-Phase Plan:** After playing `\(best.san)`, coordinate your remaining undeveloped pieces toward the center, connect rooks, and prepare a timely pawn break or favorable simplification.
        - **Practical Advice:** Favor low-risk, forcing moves that improve your worst-placed piece while keeping your king shielded against sudden tactical counter-strikes.

        ## 5. Three Possible End Game Outcomes (Highest Probabilities)
        \(outcomeLines)
        """
    }
}
