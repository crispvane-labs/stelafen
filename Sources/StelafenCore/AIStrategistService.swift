import Foundation

public struct OpponentMoveDecision: Equatable, Sendable {
    public let move: ChessMove
    public let sourceDescription: String
    public let targetElo: Int

    public init(move: ChessMove, sourceDescription: String, targetElo: Int) {
        self.move = move
        self.sourceDescription = sourceDescription
        self.targetElo = targetElo
    }
}

public final class AIStrategistService: Sendable {
    private let aiClient: AIFallbackClient

    public init(aiClient: AIFallbackClient = AIFallbackClient()) {
        self.aiClient = aiClient
    }

    /// Selects a 100% legal move calibrated slightly above the user's last-match skill level.
    /// When an AI API key and consent are active, asks the AI to choose the most instructive move
    /// from the calibrated top candidate band; otherwise falls back cleanly to the local engine.
    public func selectOpponentMove(
        on board: ChessBoard,
        profile: UserSkillProfile,
        keys: [ResolvedAPIKey],
        consentGranted: Bool
    ) async -> OpponentMoveDecision? {
        let calibration = OpponentCalibration.forTargetElo(profile.nextOpponentTargetElo)
        let candidates = ChessSearchEngine.topCandidateMoves(
            on: board,
            depth: calibration.searchDepth,
            limit: 5
        )
        guard let best = candidates.first else { return nil }

        // Always take forced checkmate immediately
        if best.centipawns >= 18_000 {
            return OpponentMoveDecision(
                move: best.move,
                sourceDescription: "Local Engine (Forced Mate)",
                targetElo: calibration.targetElo
            )
        }

        // Filter candidates within the calibrated centipawn band (never plays a terrible blunder,
        // yet stays in the "slightly more difficult" zone)
        let calibratedPool = candidates.filter { best.centipawns - $0.centipawns <= calibration.centipawnBand }
        let activePool = calibratedPool.isEmpty ? [best] : calibratedPool

        // If AI key + consent are active and there are multiple calibrated candidates, let the AI Strategist choose
        if consentGranted && !keys.isEmpty && activePool.count > 1 {
            let candidateList = activePool
                .map { "\($0.move.uciString) (eval \($0.centipawns) cp)" }
                .joined(separator: ", ")

            let prompt = AIRequestPrompt(
                systemPrompt: """
                You are an adaptive chess sparring partner calibrated slightly above the player's last match skill level.
                Choose EXACTLY ONE UCI move from the provided legal candidate list that creates an instructive, fair challenge tailored to the player's focus area.
                Reply with ONLY the chosen 4- or 5-character UCI move string (e.g. e7e5) and nothing else.
                """,
                userPrompt: """
                FEN: \(board.toFEN())
                Target opponent Elo: \(calibration.targetElo)
                Player focus area from last match: \(profile.recurringFocusNote)
                Legal calibrated candidates: \(candidateList)
                """,
                expectJSON: false,
                maxTokens: 24
            )

            if let result = try? await aiClient.complete(prompt: prompt, keys: keys, consentGranted: consentGranted) {
                let tokens = result.text
                    .lowercased()
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                if let firstMatchedToken = tokens.first(where: { tok in
                    activePool.contains(where: { $0.move.uciString.lowercased() == tok })
                }),
                   let matched = activePool.first(where: { $0.move.uciString.lowercased() == firstMatchedToken }) {
                    return OpponentMoveDecision(
                        move: matched.move,
                        sourceDescription: "AI Strategist (\(result.usedKeyLabel))",
                        targetElo: calibration.targetElo
                    )
                }
            }
        }

        // Deterministic calibrated local fallback (picks best or near-best within calibrated band)
        let chosenIndex: Int
        if activePool.count > 1 && calibration.targetElo < 1400 {
            // Mix lightly between #1 and #2 within the calibrated band so games feel varied and fair
            chosenIndex = (board.turnRecords.count % 3 == 0) ? 1 : 0
        } else {
            chosenIndex = 0
        }

        return OpponentMoveDecision(
            move: activePool[chosenIndex].move,
            sourceDescription: "Calibrated Local Engine (~\(calibration.targetElo) Elo)",
            targetElo: calibration.targetElo
        )
    }
}
