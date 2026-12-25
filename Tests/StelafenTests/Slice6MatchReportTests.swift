import Foundation
import Testing
@testable import StelafenCore

private struct MockCoachTransport: AITransport {
    let coachingMarkdown: String

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let wrapped = [
            "candidates": [
                ["content": ["parts": [["text": coachingMarkdown]]]]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: wrapped)
        return (data, 200)
    }
}

@Suite("Slice 6 Timestamped Markdown Match Report Tests")
struct Slice6MatchReportTests {

    @Test("Report filename includes date, timestamp, and timezone code")
    func reportFilenameFormatting() {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        // 2026-12-25T07:05:12Z == 2026-12-25 18:05:12 AEDT
        let fixedDate = Date(timeIntervalSince1970: 1_798_182_312)
        let name = MatchReportGeneratorService.makeFilename(date: fixedDate, timeZone: sydney)
        #expect(name.hasSuffix("_Stelafen_Match_Report.md"))
        #expect(name.contains("2026-12-25"))
        #expect(name.contains("AEDT") || name.contains("GMT+11"))
    }

    @Test("Offline match report includes both players' turn-by-turn notation, timezone, duration, and plain-English coaching")
    func offlineMatchReportContent() async {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let start = Date(timeIntervalSince1970: 1_798_182_300)
        var board = ChessBoard(startedAt: start)

        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e2")!, to: ChessSquare(algebraic: "e4")!), at: start.addingTimeInterval(3.0), timeZone: sydney)
        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e7")!, to: ChessSquare(algebraic: "e5")!), at: start.addingTimeInterval(7.5), timeZone: sydney)

        let evals = [
            MoveEvaluationRecord(plyNumber: 1, side: .white, san: "e4", centipawnLoss: 10),
            MoveEvaluationRecord(plyNumber: 2, side: .black, san: "e5", centipawnLoss: 180, bestAlternativeUCI: "c7c5")
        ]

        let service = MatchReportGeneratorService()
        let report = await service.generateReport(
            board: board,
            evaluations: evals,
            userSide: .white,
            isAIOpponent: true,
            pieceSetTitle: "Japan · 1600",
            skillProfile: .initial,
            keys: [],
            consentGranted: false,
            generatedAt: start.addingTimeInterval(10.0),
            timeZone: sydney
        )

        #expect(report.markdown.contains("# Stelafen Match Report"))
        #expect(report.markdown.contains("Japan · 1600"))
        #expect(report.markdown.contains("| 1 | 1 | White | `e4` |"))
        #expect(report.markdown.contains("| 2 | 1 | Black | `e5` |"))
        #expect(report.markdown.contains("Sydney"))
        #expect(report.markdown.contains("00:03.0"))
        #expect(report.markdown.contains("00:04.5"))
        #expect(report.markdown.contains("## What You Did Well"))
        #expect(report.markdown.contains("## Mistakes & Turning Points"))
        #expect(report.markdown.contains("## How to Fix Those Mistakes"))
        #expect(report.markdown.contains("## How to Improve Future Plays"))
        #expect(report.markdown.contains("## Additional Analytical Areas"))
    }

    @Test("AI-assisted match report embeds AI coaching output and cites the key label")
    func aiAssistedMatchReport() async {
        let start = Date(timeIntervalSince1970: 1_798_182_300)
        var board = ChessBoard(startedAt: start)
        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "d2")!, to: ChessSquare(algebraic: "d4")!), at: start.addingTimeInterval(2.0))

        let aiBody = """
        ## What You Did Well
        - Solid central opening with 1. d4.
        ## Mistakes & Turning Points
        - None yet.
        ## How to Fix Those Mistakes
        - Keep developing knights next.
        ## How to Improve Future Plays
        - Practice central pawn tension.
        ## Additional Analytical Areas
        - Clean opening pacing.
        """
        let transport = MockCoachTransport(coachingMarkdown: aiBody)
        let service = MatchReportGeneratorService(aiClient: AIFallbackClient(transport: transport))
        let key = ResolvedAPIKey(id: UUID(), label: "Gemini Coach", provider: .gemini, secret: "AIzaMock")

        let report = await service.generateReport(
            board: board,
            evaluations: [MoveEvaluationRecord(plyNumber: 1, side: .white, san: "d4", centipawnLoss: 5)],
            userSide: .white,
            isAIOpponent: true,
            pieceSetTitle: "Classic Staunton",
            skillProfile: .initial,
            keys: [key],
            consentGranted: true,
            generatedAt: start.addingTimeInterval(5.0)
        )

        #expect(report.coachingSource.contains("Gemini Coach"))
        #expect(report.markdown.contains("Solid central opening with 1. d4."))
    }
}
