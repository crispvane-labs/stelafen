import Foundation
import Testing
@testable import StelafenCore

private final class MockKeychainBackend: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    var mode: OSStatus = errSecSuccess
    private var items: [String: Data] = [:]

    func copyMatching(service: String, account: String) -> (OSStatus, Data?) {
        lock.lock(); defer { lock.unlock() }
        if mode != errSecSuccess { return (mode, nil) }
        guard let data = items[account] else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, data)
    }

    func update(service: String, account: String, data: Data) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        if mode != errSecSuccess { return mode }
        guard items[account] != nil else { return errSecItemNotFound }
        items[account] = data
        return errSecSuccess
    }

    func add(service: String, account: String, data: Data) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        if mode != errSecSuccess { return mode }
        items[account] = data
        return errSecSuccess
    }

    func delete(service: String, account: String) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        items.removeValue(forKey: account)
        return errSecSuccess
    }
}

private actor CountingCancelTransport: AITransport {
    private(set) var calls = 0

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        calls += 1
        throw CancellationError()
    }
}

private actor CapturingReportTransport: AITransport {
    private(set) var lastBody: String = ""

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        if let body = request.httpBody, let str = String(data: body, encoding: .utf8) {
            lastBody = str
        }
        let ok = """
        ## Key Mistakes & Turning Points
        - None yet.
        ## Improvement Recommendations
        - Keep developing smoothly.
        ## How to Fix Those Mistakes
        - Check captures before moving.
        ## What You Did Well
        - Clean opening control.
        ## Additional Analytical Areas
        - Balanced pacing and development.
        """
        let wrapped = ["candidates": [["content": ["parts": [["text": ok]]]]]]
        return (try JSONSerialization.data(withJSONObject: wrapped), 200)
    }
}

@Suite("4-Way Audit Regression Tests")
struct AuditRegressionTests {

    @Test("Keychain success never duplicates secrets into fallback vault and clears stale vault copies")
    func keychainZeroDuplicationAndVaultFallback() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("stelafen-vault-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let backend = MockKeychainBackend()
        let store = MacOSKeychainSecretStore(service: "test.svc", backend: backend, vaultDirectory: dir)
        let id = UUID()

        // 1. Simulate ad-hoc missing entitlement -> writes to owner-only 0600 vault
        backend.mode = errSecMissingEntitlement
        try store.writeSecret("AIzaVaultFallback", for: id)
        #expect(store.readSecret(for: id) == "AIzaVaultFallback")
        let vaultPath = dir.appendingPathComponent(".apikeys.gcm").path
        #expect(FileManager.default.fileExists(atPath: vaultPath))

        // 2. When Keychain becomes available -> write succeeds and removes vault copy cleanly
        backend.mode = errSecSuccess
        try store.writeSecret("AIzaKeychainOnly", for: id)
        #expect(store.readSecret(for: id) == "AIzaKeychainOnly")
        #expect(!FileManager.default.fileExists(atPath: vaultPath))

        // 3. Unexpected Keychain error throws instead of silently falling back
        backend.mode = errSecIO
        #expect(throws: KeychainStoreError.osStatus(errSecIO)) {
            try store.writeSecret("AIzaShouldThrow", for: id)
        }
    }

    @Test("Case-colliding AI JSON keys do not trap or crash PieceGeneratorService")
    func caseCollidingJSONKeysSafe() throws {
        let json = """
        {
          "pieces": {
            "king": { "silhouettePath": "M 30 85 L 70 85 L 60 20 L 40 20 Z", "detailPaths": ["M 35 60 L 65 60"] },
            "King": { "silhouettePath": "M 20 80 L 80 80 L 50 10 Z" }
          },
          "Pieces": { "king": { "silhouettePath": "BAD" } }
        }
        """
        let (set, fallbacks) = try PieceGeneratorService.parseAIResponse(json, country: "Australia", year: "1901", usedKeyLabel: "Test")
        #expect(fallbacks == 5)
        #expect(set.glyph(for: .king).detailPaths == ["M 35 60 L 65 60"])
    }

    @Test("Tampered piece_set.json is re-sanitized on decode and SVG export, and Unicode cache keys stay distinct")
    func tamperedPieceSetSanitizedAndUnicodeCacheKeys() throws {
        var tamperedPieces = HistoricalPieceSet.classicStaunton.pieces
        tamperedPieces[.king] = VectorPieceGlyph(
            silhouettePath: #"M 0 0" /><script>alert(1)</script>"#,
            detailPaths: ["M 10 10 L 90 10"]
        )
        let original = HistoricalPieceSet(
            countryOfOrigin: "Japan\nInjected",
            year: "1600",
            historicalNote: "Safe note",
            generatedByLabel: "Test",
            pieces: tamperedPieces
        )
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(HistoricalPieceSet.self, from: encoded)
        #expect(decoded.id == "japan_injected__1600")
        #expect(decoded.glyph(for: .king) == ClassicStauntonVectors.glyph(for: .king))
        #expect(!decoded.svgDocument(for: .king).contains("<script>"))

        // Unicode country names must not collapse to the same key
        let k1 = HistoricalPieceSet.cacheKey(country: "日本", year: "1600")
        let k2 = HistoricalPieceSet.cacheKey(country: "한국", year: "1600")
        #expect(k1 != k2)
        #expect(k1 != "classic_staunton")
    }

    @Test("FEN validator rejects illegal boards, ghost EP, and trims impossible castling rights")
    func strictFENValidation() {
        #expect(ChessBoard(fen: "8/8/8/8/8/8/8/8 w - - 0 1") == nil) // no kings
        #expect(ChessBoard(fen: "4k2k/8/8/8/8/8/8/4K3 w - - 0 1") == nil) // two black kings
        #expect(ChessBoard(fen: "4k3/8/8/8/8/8/8/P3K3 w - - 0 1") == nil) // pawn on rank 1
        #expect(ChessBoard(fen: "4k3/8/8/8/8/8/4R3/4K3 w - - 0 1") == nil) // black king in check on white's turn

        // Ghost en passant (no black pawn on d5) must produce 0 EP moves
        let ghostEP = ChessBoard(fen: "4k3/8/8/4P3/8/8/8/4K3 w - d6 0 2")!
        #expect(ghostEP.enPassantTarget == nil)
        #expect(ghostEP.legalMoves().filter(\.isEnPassant).isEmpty)

        // Castling rights without rooks on a1/h1 are cleanly trimmed
        let trimmed = ChessBoard(fen: "4k3/8/8/8/8/8/8/4K3 w KQkq - 0 1")!
        #expect(trimmed.castlingRights == .none)
    }

    @Test("Depth-3 Perft matches exact FIDE counts (20 / 400 / 8,902) and same-colored bishops are drawn")
    func perftAndGeneralizedDeadPosition() {
        func perft(_ board: ChessBoard, depth: Int) -> Int {
            if depth == 0 { return 1 }
            let moves = board.legalMoves()
            if depth == 1 { return moves.count }
            var total = 0
            for m in moves {
                var next = board
                if next.applySearchMove(m) {
                    total += perft(next, depth: depth - 1)
                }
            }
            return total
        }

        let start = ChessBoard()
        #expect(perft(start, depth: 1) == 20)
        #expect(perft(start, depth: 2) == 400)
        #expect(perft(start, depth: 3) == 8_902)

        // K+B+B (both on light squares) vs K is a dead position
        let sameColorBishops = ChessBoard(fen: "4k3/8/8/8/8/8/8/3BK2B w - - 0 1")!
        #expect(sameColorBishops.status == .drawInsufficientMaterial)
    }

    @Test("AIFallbackClient stops immediately on CancellationError and never hits fallback keys")
    func cancellationStopsFallback() async {
        let transport = CountingCancelTransport()
        let client = AIFallbackClient(transport: transport)
        let keys = [
            ResolvedAPIKey(id: UUID(), label: "K1", provider: .gemini, secret: "AIza1"),
            ResolvedAPIKey(id: UUID(), label: "K2", provider: .openAI, secret: "sk-2")
        ]
        do {
            _ = try await client.complete(
                prompt: AIRequestPrompt(systemPrompt: "Sys", userPrompt: "Hi"),
                keys: keys,
                consentGranted: true
            )
            Issue.record("Expected CancellationError")
        } catch is CancellationError {
            #expect(await transport.calls == 1)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("Coaching AI prompt omits date/time/city timezone and completeness requires all 5 headings in order")
    func privacyMinimizedCoachingAndFiveHeadingCheck() async {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let start = Date(timeIntervalSince1970: 1_798_182_300)
        var board = ChessBoard(startedAt: start)
        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e2")!, to: ChessSquare(algebraic: "e4")!), at: start.addingTimeInterval(2.0), timeZone: sydney)

        let transport = CapturingReportTransport()
        let service = MatchReportGeneratorService(aiClient: AIFallbackClient(transport: transport))
        let key = ResolvedAPIKey(id: UUID(), label: "Gemini", provider: .gemini, secret: "AIzaMock")

        // Duplicate plies must not trap
        let evals = [
            MoveEvaluationRecord(plyNumber: 1, side: .white, san: "e4", centipawnLoss: 15),
            MoveEvaluationRecord(plyNumber: 1, side: .white, san: "e4", centipawnLoss: 10)
        ]

        let report = await service.generateReport(
            board: board,
            evaluations: evals,
            userSide: .white,
            isAIOpponent: true,
            pieceSetTitle: "Classic",
            skillProfile: .initial,
            keys: [key],
            consentGranted: true,
            generatedAt: start.addingTimeInterval(5.0),
            timeZone: sydney
        )
        let sentBody = await transport.lastBody
        #expect(!sentBody.contains("Sydney"))
        #expect(!sentBody.contains("2026-12-25"))
        #expect(report.markdown.contains("Sydney")) // Local report still keeps city timezone

        // Missing "How to Fix Those Mistakes" or "What You Did Well" must fail completeness check
        let missingTwo = "## Key Mistakes & Turning Points\n- M1.\n## Improvement Recommendations\n- R1.\n## Additional Analytical Areas\n- A1."
        #expect(MatchReportGeneratorService.isCompleteCoachingMarkdown(missingTwo) == false)
    }

    @Test("Duration formatting rounds cleanly before splitting and shortcuts enforce modifiers/reserved keys")
    func durationRoundingAndShortcutRules() {
        #expect(TurnClockFormatter.formattedDuration(59.96) == "01:00.0")
        #expect(TurnClockFormatter.formattedDuration(.nan) == "00:00.0")

        let suiteName = "stelafen.tests.shortcut.rules.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = ShortcutMappingStore(defaults: defaults)
        // Bare letter without modifier rejected
        if case .invalid = store.assign(ShortcutBinding(key: "n"), to: .newMatch) {} else {
            Issue.record("Expected bare letter shortcut to be rejected")
        }
        // Reserved macOS Cmd+Q rejected
        if case .invalid = store.assign(ShortcutBinding(key: "q", command: true), to: .newMatch) {} else {
            Issue.record("Expected Cmd+Q to be rejected")
        }
    }

    @Test("Sidebar visibility preference defaults to visible and persists hide/unhide state")
    func sidebarVisibilityPersistence() {
        let suiteName = "stelafen.tests.sidebar.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(SidebarPreferences.load(from: defaults) == true)
        SidebarPreferences.save(false, to: defaults)
        #expect(SidebarPreferences.load(from: defaults) == false)
        SidebarPreferences.save(true, to: defaults)
        #expect(SidebarPreferences.load(from: defaults) == true)
    }

    @Test("Best Move analysis, dynamic win %, 5-section GM report, match subfolder, filename, and shortcuts")
    func bestMoveRecommendationSuite() async {
        // 1. Dynamic win/draw/loss probabilities sum to 100% and shift with evaluation
        let equalStats = WinProbabilityStats.fromWhiteCentipawns(0)
        #expect(abs((equalStats.whiteWinPercent + equalStats.drawPercent + equalStats.blackWinPercent) - 100.0) < 0.2)
        let whiteAdv = WinProbabilityStats.fromWhiteCentipawns(350)
        #expect(whiteAdv.whiteWinPercent > equalStats.whiteWinPercent)
        let blackAdv = WinProbabilityStats.fromWhiteCentipawns(-350)
        #expect(blackAdv.blackWinPercent > equalStats.blackWinPercent)

        // 2. Works for both White and Black turns
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let firstMoveTime = Date(timeIntervalSince1970: 1_798_224_213) // 2026-12-26 AEDT
        var board = ChessBoard(startedAt: firstMoveTime)
        let whiteAnalysis = BestMoveRecommendationService.analyzePosition(on: board, depth: 2)
        #expect(whiteAnalysis?.sideToMove == .white)
        #expect(whiteAnalysis?.bestCandidate.san.isEmpty == false)

        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e2")!, to: ChessSquare(algebraic: "e4")!), at: firstMoveTime, timeZone: sydney)
        let blackAnalysis = BestMoveRecommendationService.analyzePosition(on: board, depth: 2)
        #expect(blackAnalysis?.sideToMove == .black)
        #expect(blackAnalysis?.bestCandidate.san.isEmpty == false)

        // 3. Offline GM report has all 5 required sections, filename template, and match-scoped subfolder
        let service = BestMoveRecommendationService()
        let report = await service.generateRecommendation(
            board: board,
            evaluations: [],
            keys: [],
            consentGranted: false,
            generatedAt: firstMoveTime.addingTimeInterval(15),
            timeZone: sydney
        )
        #expect(report != nil)
        if let report {
            #expect(report.filename.hasSuffix("_Stelafen_Best_Move.md"))
            #expect(report.matchSubfolderName.hasSuffix(" Best Move Recommendations"))
            #expect(BestMoveRecommendationService.isCompleteRecommendationMarkdown(report.markdown) == true)
            #expect(report.markdown.contains("White Win:"))
            #expect(report.markdown.contains("Black Win:"))
        }

        // 4. All three new shortcut actions exist and are unassigned by default
        let suiteName = "stelafen.tests.bestmove.shortcuts.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = ShortcutMappingStore(defaults: defaults)
        #expect(store.binding(for: .bestMove) == nil)
        #expect(store.binding(for: .makeBestMove) == nil)
        #expect(store.binding(for: .bestMoveRecommendation) == nil)
    }

    @Test("Board visual preferences (move dots, opponent blue), window frame/display persistence, and turn-by-turn undo")
    func boardVisualsWindowPersistenceAndTurnByTurnUndo() {
        let suiteName = "stelafen.tests.visuals.window.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 1. Move dots & Opponent Next Move as Blue persistence
        #expect(BoardVisualPreferences.loadShowLegalMoveDots(from: defaults) == true)
        BoardVisualPreferences.saveShowLegalMoveDots(false, to: defaults)
        #expect(BoardVisualPreferences.loadShowLegalMoveDots(from: defaults) == false)

        #expect(BoardVisualPreferences.loadShowMoveDottedBorders(from: defaults) == true)
        BoardVisualPreferences.saveShowMoveDottedBorders(false, to: defaults)
        #expect(BoardVisualPreferences.loadShowMoveDottedBorders(from: defaults) == false)

        #expect(BoardVisualPreferences.loadOpponentNextMoveAsBlue(from: defaults) == false)
        BoardVisualPreferences.saveOpponentNextMoveAsBlue(true, to: defaults)
        #expect(BoardVisualPreferences.loadOpponentNextMoveAsBlue(from: defaults) == true)

        #expect(BoardVisualPreferences.loadOpponentBlueDelaySeconds(from: defaults) == 2.0)
        BoardVisualPreferences.saveOpponentBlueDelaySeconds(4.5, to: defaults)
        #expect(BoardVisualPreferences.loadOpponentBlueDelaySeconds(from: defaults) == 4.5)
        BoardVisualPreferences.saveOpponentBlueDelaySeconds(999, to: defaults)
        #expect(BoardVisualPreferences.loadOpponentBlueDelaySeconds(from: defaults) == 60.0)
        #expect(BoardVisualPreferences.sanitizeNumericDelayInput("3abc.5x.2") == "3.52")

        // 2. Window frame + displayID persistence & safe clamping
        let saved = PersistedWindowFrame(x: 1920, y: 120, width: 1024, height: 700, displayID: 42)
        WindowFrameStore.save(saved, for: "Stelafen", to: defaults)
        let loaded = WindowFrameStore.load(for: "Stelafen", from: defaults)
        #expect(loaded == saved)

        let clamped = WindowFrameStore.clampedFrame(
            saved,
            visibleMinX: 0,
            visibleMinY: 50,
            visibleWidth: 1440,
            visibleHeight: 850,
            minWidth: 420,
            minHeight: 480
        )
        #expect(clamped.x >= 0 && clamped.x + clamped.width <= 1440)
        #expect(clamped.y >= 50 && clamped.y + clamped.height <= 900)

        // 3. Turn-by-turn undo reverses Black then White one ply at a time
        var board = ChessBoard()
        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e2")!, to: ChessSquare(algebraic: "e4")!))
        _ = board.applyMove(ChessMove(from: ChessSquare(algebraic: "e7")!, to: ChessSquare(algebraic: "e5")!))
        #expect(board.turnRecords.count == 2)
        #expect(board.sideToMove == .white)

        #expect(board.undoLastMove() == true) // Reverses Black's e5 only
        #expect(board.turnRecords.count == 1)
        #expect(board.sideToMove == .black)

        #expect(board.undoLastMove() == true) // Reverses White's e4 only
        #expect(board.turnRecords.count == 0)
        #expect(board.sideToMove == .white)
    }
}
