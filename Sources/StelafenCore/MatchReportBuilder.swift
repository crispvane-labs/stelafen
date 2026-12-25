import Foundation

public struct GeneratedMatchReport: Equatable, Sendable {
    public let filename: String
    public let markdown: String
    public let generatedAt: Date
    public let coachingSource: String

    public init(filename: String, markdown: String, generatedAt: Date, coachingSource: String) {
        self.filename = filename
        self.markdown = markdown
        self.generatedAt = generatedAt
        self.coachingSource = coachingSource
    }
}

public final class MatchReportGeneratorService: Sendable {
    private let aiClient: AIFallbackClient

    public init(aiClient: AIFallbackClient = AIFallbackClient()) {
        self.aiClient = aiClient
    }

    public static func makeFilename(date: Date = Date(), timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = formatter.string(from: date)
        let tzCode = (timeZone.abbreviation(for: date) ?? "UTC")
            .replacingOccurrences(of: "[^A-Za-z0-9+-]", with: "", options: .regularExpression)
        return "\(stamp)_\(tzCode)_Stelafen_Match_Report.md"
    }

    public func generateReport(
        board: ChessBoard,
        evaluations: [MoveEvaluationRecord],
        userSide: ChessSide,
        isAIOpponent: Bool,
        pieceSetTitle: String,
        skillProfile: UserSkillProfile,
        keys: [ResolvedAPIKey],
        consentGranted: Bool,
        generatedAt: Date = Date(),
        timeZone: TimeZone = .current
    ) async -> GeneratedMatchReport {
        let filename = Self.makeFilename(date: generatedAt, timeZone: timeZone)
        let dateStr = TurnClockFormatter.dateString(from: generatedAt, timeZone: timeZone)
        let timeStr = TurnClockFormatter.timeString(from: generatedAt, timeZone: timeZone)
        let cityTZ = TurnClockFormatter.cityTimezoneCode(for: generatedAt, timeZone: timeZone)

        // Collision-safe evaluation map (keeps latest evaluation per ply if duplicates occur)
        var evalByPly: [Int: MoveEvaluationRecord] = [:]
        for ev in evaluations {
            evalByPly[ev.plyNumber] = ev
        }

        let turnTable = buildTurnByTurnTable(records: board.turnRecords, evalByPly: evalByPly)
        let minimizedAILog = buildPrivacyMinimizedAILog(records: board.turnRecords, evalByPly: evalByPly)
        let safePieceSetTitle = pieceSetTitle
            .replacingOccurrences(of: "[\r\n\t]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let headerSection = """
        # Stelafen Match Report

        - **Generated:** \(dateStr) \(timeStr) — \(cityTZ)
        - **Result:** \(board.status.displayText)
        - **Match Mode:** \(isAIOpponent ? "Player (\(userSide.displayName)) vs Adaptive AI" : "2-Player Local")
        - **Piece Skin:** \(safePieceSetTitle)
        - **Total Plies:** \(board.turnRecords.count)
        - **Estimated Last-Match Skill:** ~\(skillProfile.lastMatchEstimatedElo) Elo (Avg Centipawn Loss: \(String(format: "%.1f", skillProfile.lastMatchACPL)))
        - **Next Match Adaptive Target:** ~\(skillProfile.nextOpponentTargetElo) Elo
        """

        // Attempt AI plain-English coaching synthesis if consent + API keys are available
        var coachingMarkdown: String?
        var source = "Local Analytical Coach (Offline)"

        if consentGranted && !keys.isEmpty && !board.turnRecords.isEmpty {
            let prompt = AIRequestPrompt(
                systemPrompt: """
                You are an encouraging, clear, plain-English chess coach writing a complete post-match report for an everyday player.
                Use Markdown headings and concrete move numbers from the provided game log. Avoid dense chess jargon; explain ideas simply.
                Put the most important actionable insights first using these exact 5 headings in this exact order:
                ## Key Mistakes & Turning Points
                ## Improvement Recommendations
                ## How to Fix Those Mistakes
                ## What You Did Well
                ## Additional Analytical Areas
                Under "Additional Analytical Areas", briefly cover Opening & Development, Time Management & Pacing, Tactical Awareness, and Endgame/Material Control.
                Keep each section concise (2–4 bullet points) so the entire report completes cleanly without truncation.
                Do NOT repeat the full turn-by-turn notation table (it is automatically placed at the bottom of the report).
                """,
                userPrompt: """
                Player Side: \(userSide.displayName)
                Result: \(board.status.displayText)
                Estimated Skill: \(skillProfile.lastMatchEstimatedElo) Elo (Next Target: \(skillProfile.nextOpponentTargetElo) Elo)
                Move Log & Engine Quality:
                \(minimizedAILog)
                """,
                expectJSON: false,
                maxTokens: 8192
            )

            if let result = try? await aiClient.complete(prompt: prompt, keys: keys, consentGranted: consentGranted) {
                let candidate = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if Self.isCompleteCoachingMarkdown(candidate) {
                    coachingMarkdown = candidate
                    source = "AI Coach via \(result.usedKeyLabel) (\(result.usedProvider.displayName))"
                } else {
                    // Guard against truncated AI output: fall back to complete local analytical report
                    // (while noting the partial AI attempt was rejected for completeness)
                    source = "Local Analytical Coach (AI output truncated — auto-completed)"
                }
            }
        }

        let finalCoaching = coachingMarkdown ?? buildOfflineCoachingMarkdown(
            board: board,
            evaluations: evaluations,
            userSide: userSide,
            skillProfile: skillProfile
        )

        let fullMarkdown = """
        \(headerSection)
        - **Coaching Source:** \(source)

        ---

        \(finalCoaching)

        ---

        ## Turn-by-Turn Chess Notation (Both Players)

        \(turnTable)
        """

        return GeneratedMatchReport(
            filename: filename,
            markdown: fullMarkdown,
            generatedAt: generatedAt,
            coachingSource: source
        )
    }

    /// Requires all 5 exact required headings in order with non-empty content under the final heading and a clean sentence ending.
    public static func isCompleteCoachingMarkdown(_ text: String) -> Bool {
        let lower = text.lowercased()
        let requiredHeadings = [
            "## key mistakes & turning points",
            "## improvement recommendations",
            "## how to fix those mistakes",
            "## what you did well",
            "## additional analytical areas"
        ]

        var previousIndex = lower.startIndex
        var lastHeadingRange: Range<String.Index>?
        for heading in requiredHeadings {
            guard let range = lower.range(of: heading, range: previousIndex..<lower.endIndex) else {
                return false
            }
            previousIndex = range.upperBound
            lastHeadingRange = range
        }

        guard let lastRange = lastHeadingRange else { return false }
        let trailingContent = text[lastRange.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard trailingContent.count >= 12 else { return false }

        let endsCleanly = text.hasSuffix(".") || text.hasSuffix("!") || text.hasSuffix(")") || text.hasSuffix("`") || text.hasSuffix("*")
        return endsCleanly
    }

    /// Privacy-minimized move log sent to third-party AI providers (omits calendar date, wall-clock time, and city/timezone).
    private func buildPrivacyMinimizedAILog(
        records: [TurnRecord],
        evalByPly: [Int: MoveEvaluationRecord]
    ) -> String {
        guard !records.isEmpty else { return "No moves played." }
        return records.map { rec in
            let dur = TurnClockFormatter.formattedDuration(rec.durationSeconds)
            let quality: String
            if let ev = evalByPly[rec.plyNumber] {
                if let alt = ev.bestAlternativeUCI, ev.quality == .mistake || ev.quality == .blunder {
                    quality = "\(ev.quality.rawValue) (cp loss \(ev.centipawnLoss); best: \(alt))"
                } else {
                    quality = "\(ev.quality.rawValue) (cp loss \(ev.centipawnLoss))"
                }
            } else {
                quality = "Recorded"
            }
            return "Ply \(rec.plyNumber) (Move \(rec.moveNumber) \(rec.side.displayName)): \(rec.san) [\(dur)] — \(quality)"
        }.joined(separator: "\n")
    }

    private func buildTurnByTurnTable(
        records: [TurnRecord],
        evalByPly: [Int: MoveEvaluationRecord]
    ) -> String {
        guard !records.isEmpty else {
            return "_No moves were played in this match._"
        }

        var lines: [String] = [
            "| Ply | Move # | Side | Notation (SAN) | Date | Timestamp | City Timezone | Duration Between Turns | Quality |",
            "| :---: | :---: | :---: | :--- | :---: | :---: | :--- | :---: | :--- |"
        ]

        for rec in records {
            let qualityText: String
            if let ev = evalByPly[rec.plyNumber] {
                if let alt = ev.bestAlternativeUCI, ev.quality == .mistake || ev.quality == .blunder {
                    qualityText = "\(ev.quality.rawValue) (cp loss \(ev.centipawnLoss); best: `\(alt)`)"
                } else {
                    qualityText = "\(ev.quality.rawValue) (cp loss \(ev.centipawnLoss))"
                }
            } else {
                qualityText = "Recorded"
            }

            let duration = TurnClockFormatter.formattedDuration(rec.durationSeconds)
            lines.append(
                "| \(rec.plyNumber) | \(rec.moveNumber) | \(rec.side.displayName) | `\(rec.san)` | \(rec.dateString) | \(rec.timeString) | \(rec.cityTimezoneCode) | \(duration) | \(qualityText) |"
            )
        }
        return lines.joined(separator: "\n")
    }

    private func buildOfflineCoachingMarkdown(
        board: ChessBoard,
        evaluations: [MoveEvaluationRecord],
        userSide: ChessSide,
        skillProfile: UserSkillProfile
    ) -> String {
        let userEvals = evaluations.filter { $0.side == userSide }
        let strongMoves = userEvals.filter { $0.quality == .best || $0.quality == .good }
        let mistakes = userEvals.filter { $0.quality == .mistake || $0.quality == .blunder }
        let inaccuracies = userEvals.filter { $0.quality == .inaccuracy }

        let userTurns = board.turnRecords.filter { $0.side == userSide }
        let avgDuration = userTurns.isEmpty
            ? 0.0
            : userTurns.reduce(0.0) { $0 + $1.durationSeconds } / Double(userTurns.count)
        let longestTurn = userTurns.max(by: { $0.durationSeconds < $1.durationSeconds })

        let wellSection: String
        if strongMoves.isEmpty {
            wellSection = "- You completed \(userTurns.count) moves and built practical experience with the position."
        } else {
            let examples = strongMoves.prefix(4).map { "Ply \($0.plyNumber) (`\($0.san)` — \($0.quality.rawValue))" }.joined(separator: ", ")
            wellSection = "- You played **\(strongMoves.count)** strong moves (\(examples)), keeping your pieces active and limiting tactical concessions."
        }

        let mistakeSection: String
        let fixSection: String
        if mistakes.isEmpty {
            mistakeSection = "- No major mistakes or blunders were detected (\(inaccuracies.count) minor inaccuracies)."
            fixSection = "- Continue double-checking opponent checks and captures before each move to convert small inaccuracies into best moves."
        } else {
            mistakeSection = mistakes.prefix(5).map { ev in
                "- **Ply \(ev.plyNumber) (`\(ev.san)`):** Flagged as a **\(ev.quality.rawValue)** (centipawn loss: \(ev.centipawnLoss))."
            }.joined(separator: "\n")

            fixSection = mistakes.prefix(5).map { ev in
                if let alt = ev.bestAlternativeUCI {
                    return "- On **Ply \(ev.plyNumber)**, instead of `\(ev.san)`, consider **`\(alt)`** to preserve material and keep your king and minor pieces better coordinated."
                }
                return "- On **Ply \(ev.plyNumber)**, pause to scan all opponent forcing moves (checks, captures, and threats) before committing to `\(ev.san)`."
            }.joined(separator: "\n")
        }

        let longestNote = longestTurn.map {
            "Longest think was **\(TurnClockFormatter.formattedDuration($0.durationSeconds))** on Move \($0.moveNumber) (`\($0.san)`)."
        } ?? "No turns recorded yet."

        return """
        ## Key Mistakes & Turning Points
        \(mistakeSection)

        ## Improvement Recommendations
        - **Primary Habit to Build:** \(skillProfile.recurringFocusNote)
        - **Pre-Move Prevention Checklist:** Before committing to each move, scan (1) opponent checks, (2) undefended pieces on both sides, and (3) tactical forks/pins created by your move.
        - **Adaptive Challenge:** Your next Stelafen match is calibrated to **~\(skillProfile.nextOpponentTargetElo) Elo** (slightly stronger than your estimated **~\(skillProfile.lastMatchEstimatedElo) Elo** last match) to reinforce these habits without feeling overwhelming.

        ## How to Fix Those Mistakes
        \(fixSection)

        ## What You Did Well
        \(wellSection)

        ## Additional Analytical Areas
        - **Opening & Development:** Aim to develop knights and bishops toward the center and castle within the first 8–10 moves.
        - **Time Management & Pacing:** Your average time per move was **\(TurnClockFormatter.formattedDuration(avgDuration))**. \(longestNote)
        - **Tactical Awareness:** Recorded **\(userEvals.filter { $0.quality == .blunder }.count)** blunders, **\(userEvals.filter { $0.quality == .mistake }.count)** mistakes, and **\(inaccuracies.count)** inaccuracies.
        - **Endgame & Material Control:** Before trading down into an endgame, check pawn structure and king proximity to passed pawns.
        """
    }
}
