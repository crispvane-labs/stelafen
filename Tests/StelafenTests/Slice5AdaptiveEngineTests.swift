import Foundation
import Testing
@testable import StelafenCore

private struct FixedReplyTransport: AITransport {
    let replyText: String

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let wrapped = [
            "candidates": [
                ["content": ["parts": [["text": replyText]]]]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: wrapped)
        return (data, 200)
    }
}

@Suite("Slice 5 Adaptive Chess Engine & AI Strategist Tests")
struct Slice5AdaptiveEngineTests {

    @Test("ChessSearchEngine immediately finds forced checkmate in 1")
    func findsForcedMateInOne() {
        // White Queen on g6 + White King on f6 vs Black King on h8 -> Qg7# is mate in 1
        let board = ChessBoard(fen: "7k/8/5KQ1/8/8/8/8/8 w - - 0 1")!
        let candidates = ChessSearchEngine.topCandidateMoves(on: board, depth: 2, limit: 3)
        guard let best = candidates.first else {
            Issue.record("Expected at least one candidate move")
            return
        }
        var next = board
        let applied = next.applyMove(best.move)
        #expect(applied)
        #expect(next.status == .checkmate(winner: .white))
        #expect(best.centipawns >= 18_000)
    }

    @Test("AdaptiveSkillManager calibrates next match to +50..+100 Elo above last match and persists")
    func adaptiveSkillCalibrationAndPersistence() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("stelafen-skill-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let manager = AdaptiveSkillManager(profileURL: tempURL)
        let evals = [
            MoveEvaluationRecord(plyNumber: 1, side: .white, san: "e4", centipawnLoss: 15),
            MoveEvaluationRecord(plyNumber: 3, side: .white, san: "Nf3", centipawnLoss: 35),
            MoveEvaluationRecord(plyNumber: 5, side: .white, san: "Bc4", centipawnLoss: 85),
            MoveEvaluationRecord(plyNumber: 7, side: .white, san: "O-O", centipawnLoss: 25)
        ]

        let updated = manager.recordCompletedMatch(
            userSide: .white,
            gameStatus: .checkmate(winner: .white),
            evaluations: evals
        )
        #expect(updated.matchesPlayed == 1)
        let delta = updated.nextOpponentTargetElo - updated.lastMatchEstimatedElo
        #expect(delta >= 50 && delta <= 100)

        // Reload from disk and verify persistence
        let reloaded = AdaptiveSkillManager(profileURL: tempURL)
        #expect(reloaded.profile == updated)
    }

    @Test("AIStrategistService honors valid AI candidate selection and rejects illegal AI replies safely")
    func aiStrategistLegalSelectionAndGuardrail() async {
        let board = ChessBoard()
        let candidates = ChessSearchEngine.topCandidateMoves(on: board, depth: 2, limit: 4)
        #expect(candidates.count >= 2)
        let secondCandidateUCI = candidates[1].move.uciString

        let key = ResolvedAPIKey(id: UUID(), label: "Gemini Primary", provider: .gemini, secret: "AIzaMock")

        // 1. Valid candidate returned by AI -> strategist uses AI's chosen legal move
        let validClient = AIFallbackClient(transport: FixedReplyTransport(replyText: secondCandidateUCI))
        let validStrategist = AIStrategistService(aiClient: validClient)
        let decision1 = await validStrategist.selectOpponentMove(
            on: board,
            profile: .initial,
            keys: [key],
            consentGranted: true
        )
        #expect(decision1?.move.uciString == secondCandidateUCI)
        #expect(decision1?.sourceDescription.contains("AI Strategist") == true)

        // 2. Illegal move returned by AI -> strategist falls back to calibrated legal engine move
        let illegalClient = AIFallbackClient(transport: FixedReplyTransport(replyText: "e1e8"))
        let guardedStrategist = AIStrategistService(aiClient: illegalClient)
        let decision2 = await guardedStrategist.selectOpponentMove(
            on: board,
            profile: .initial,
            keys: [key],
            consentGranted: true
        )
        #expect(decision2 != nil)
        #expect(board.legalMoves().contains(decision2!.move))
        #expect(decision2?.sourceDescription.contains("Calibrated Local Engine") == true)
    }
}
