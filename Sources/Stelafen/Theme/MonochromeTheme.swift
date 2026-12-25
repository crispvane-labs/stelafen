import AppKit
import StelafenCore
import SwiftUI

public struct MonochromeColors: Sendable {
    public let isDark: Bool

    public var windowBackground: Color { isDark ? .black : .white }
    public var primaryText: Color { isDark ? .white : .black }
    public var border: Color { isDark ? .white : .black }
    public var inverseBackground: Color { isDark ? .white : .black }
    public var inverseText: Color { isDark ? .black : .white }

    public init(isDark: Bool) {
        self.isDark = isDark
    }
}

public struct MonochromeActionButton: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.isEnabled) private var isEnabled

    private let title: String
    private let isSelected: Bool
    private let fullWidth: Bool
    private let action: () -> Void

    @State private var isPressed = false

    public init(
        _ title: String,
        isSelected: Bool = false,
        fullWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.isSelected = isSelected
        self.fullWidth = fullWidth
        self.action = action
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let active = isSelected || isPressed
        let spec = MonochromeButtonStyleSpec.resolve(isDarkMode: isDark, isSelectedOrActive: active)
        let bgColor: Color = spec.background == .pureBlack ? .black : .white
        let fgColor: Color = spec.foreground == .pureBlack ? .black : .white
        let outlineColor: Color? = spec.outline.map { $0 == .pureBlack ? .black : .white }
        let labelText = MonochromeButtonLabel.formatted(title, isActive: active)

        Button(action: action) {
            Text(labelText)
                .font(.system(size: 13, weight: .semibold))
                .strikethrough(!isEnabled)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .foregroundStyle(isEnabled ? fgColor : (isDark ? .white : .black))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(
                    RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
                        .fill(isEnabled ? bgColor : (isDark ? .black : .white))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
                        .strokeBorder(
                            isEnabled ? (outlineColor ?? .clear) : (isDark ? Color.white : Color.black),
                            style: isEnabled
                                ? StrokeStyle(lineWidth: outlineColor == nil ? 0 : 1.5)
                                : StrokeStyle(lineWidth: 1.2, dash: [4, 3])
                        )
                )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if isEnabled { isPressed = true } }
                .onEnded { _ in isPressed = false }
        )
        .accessibilityLabel(title)
        .accessibilityValue(isSelected ? "Selected" : "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

@MainActor
@Observable
public final class AppState {
    public var appearanceMode: AppAppearanceMode {
        didSet {
            AppearancePreferences.save(appearanceMode)
            applyAppearance()
        }
    }

    public var aiDataConsentGranted: Bool {
        didSet {
            UserDefaults.standard.set(aiDataConsentGranted, forKey: "stelafen.aiDataConsentGranted")
        }
    }

    public var isSidebarVisible: Bool {
        didSet {
            SidebarPreferences.save(isSidebarVisible)
        }
    }

    public var showLegalMoveDots: Bool {
        didSet {
            BoardVisualPreferences.saveShowLegalMoveDots(showLegalMoveDots)
        }
    }

    public var showMoveDottedBorders: Bool {
        didSet {
            BoardVisualPreferences.saveShowMoveDottedBorders(showMoveDottedBorders)
        }
    }

    public var opponentNextMoveAsBlue: Bool {
        didSet {
            BoardVisualPreferences.saveOpponentNextMoveAsBlue(opponentNextMoveAsBlue)
            if !opponentNextMoveAsBlue {
                opponentBluePieceSquare = nil
            }
        }
    }

    public var opponentBlueDelaySeconds: Double {
        didSet {
            let clamped = opponentBlueDelaySeconds.isFinite ? min(60.0, max(0.0, opponentBlueDelaySeconds)) : BoardVisualPreferences.defaultOpponentBlueDelaySeconds
            if clamped != opponentBlueDelaySeconds {
                opponentBlueDelaySeconds = clamped
            }
            BoardVisualPreferences.saveOpponentBlueDelaySeconds(clamped)
        }
    }

    public var opponentBluePieceSquare: ChessSquare?

    public func toggleSidebar() {
        isSidebarVisible.toggle()
    }

    public let shortcutStore: ShortcutMappingStore
    public var shortcutRevision: Int = 0
    public let launchAtLogin = LaunchAtLoginManager()

    // Slice 3: Keychain-Backed Top-Down Fallback AI API Key Manager
    public let apiKeyManager = APIKeyManager()
    public let aiClient = AIFallbackClient()
    public var apiKeyRevision: Int = 0

    // Slice 4: Historical Chess Piece Generator & Saved Subfolder Library
    public let pieceGenerator = PieceGeneratorService()
    public var activePieceSet: HistoricalPieceSet = .classicStaunton
    public var cachedPieceSets: [HistoricalPieceSet] = []
    public var savedPieceSetRecords: [ReportFolderManager.SavedPieceSetFolderRecord] = []
    public var countryOfOriginInput: String = ""
    public var yearInput: String = ""
    public var isGeneratingPieces: Bool = false
    public var pieceGeneratorStatus: String?

    // Slice 5: Adaptive Chess Engine & AI Strategist
    public let skillManager = AdaptiveSkillManager()
    public let aiStrategist = AIStrategistService()
    public var isAIOpponentEnabled: Bool = true
    public var userSide: ChessSide = .white
    public var isAIThinking: Bool = false
    public var lastOpponentMoveSource: String?
    public var moveEvaluations: [MoveEvaluationRecord] = []
    public var skillProfileRevision: Int = 0
    private var hasRecordedCurrentMatchSkill: Bool = false
    private var aiMoveTask: Task<Void, Never>?

    // Slice 6: Timestamped Markdown Match Report & Security-Scoped Folder Manager
    public let reportGenerator = MatchReportGeneratorService()
    public let reportFolderManager = ReportFolderManager()
    public var latestGeneratedReport: GeneratedMatchReport?
    public var isGeneratingReport: Bool = false
    public var reportStatusMessage: String?

    // Best Move Highlight, Auto-Move & Grandmaster Recommendation Report
    public let bestMoveService = BestMoveRecommendationService()
    public var highlightedBestMove: BestMoveCandidate?
    public var latestBestMoveReport: GeneratedBestMoveReport?
    public var isGeneratingBestMoveReport: Bool = false
    public var bestMoveStatusMessage: String?

    // Slice 2: Live FIDE Chess Board State
    public var board: ChessBoard = ChessBoard()
    public var isBoardFlipped: Bool = false

    public init() {
        self.appearanceMode = AppearancePreferences.load()
        self.aiDataConsentGranted = UserDefaults.standard.bool(forKey: "stelafen.aiDataConsentGranted")
        self.isSidebarVisible = SidebarPreferences.load()
        self.showLegalMoveDots = BoardVisualPreferences.loadShowLegalMoveDots()
        self.showMoveDottedBorders = BoardVisualPreferences.loadShowMoveDottedBorders()
        self.opponentNextMoveAsBlue = BoardVisualPreferences.loadOpponentNextMoveAsBlue()
        self.opponentBlueDelaySeconds = BoardVisualPreferences.loadOpponentBlueDelaySeconds()
        self.shortcutStore = ShortcutMappingStore()
        self.cachedPieceSets = pieceGenerator.listCachedSets()
        self.savedPieceSetRecords = reportFolderManager.listSavedPieceSets(
            legacyFallbackSets: self.cachedPieceSets,
            renderPNGs: { PiecePNGExporter.renderAllPNGs(for: $0) }
        )
        applyAppearance()
    }

    public func refreshSavedPieceSets() {
        cachedPieceSets = pieceGenerator.listCachedSets()
        savedPieceSetRecords = reportFolderManager.listSavedPieceSets(
            legacyFallbackSets: cachedPieceSets,
            renderPNGs: { PiecePNGExporter.renderAllPNGs(for: $0) }
        )
    }

    public func selectPieceSet(_ set: HistoricalPieceSet) {
        activePieceSet = set
        if !set.countryOfOrigin.isEmpty {
            countryOfOriginInput = set.countryOfOrigin
            yearInput = set.year
        }
        pieceGeneratorStatus = "Active piece skin: \(set.displayTitle) (\(set.generatedByLabel))."
    }

    public func generateHistoricalPieces(bypassCache: Bool = false) async {
        isGeneratingPieces = true
        defer { isGeneratingPieces = false }

        do {
            let outcome = try await pieceGenerator.generatePieceSet(
                countryOfOrigin: countryOfOriginInput,
                year: yearInput,
                keys: apiKeyManager.resolvedFallbackChain(),
                consentGranted: aiDataConsentGranted,
                bypassCache: bypassCache
            )
            activePieceSet = outcome.pieceSet
            let pngImages = PiecePNGExporter.renderAllPNGs(for: outcome.pieceSet)
            var savedFolderName: String?
            if let folderURL = try? reportFolderManager.saveGeneratedPieceSet(outcome.pieceSet, pngImages: pngImages) {
                savedFolderName = folderURL.lastPathComponent
            }
            refreshSavedPieceSets()

            let folderSuffix = savedFolderName.map { " Saved images to Generated Chess Pieces/\($0)." } ?? ""
            if outcome.fromCache {
                pieceGeneratorStatus = "Loaded cached monochrome set: \(outcome.pieceSet.displayTitle).\(folderSuffix)"
            } else if outcome.fallbackPieceCount > 0 {
                pieceGeneratorStatus = "Generated \(outcome.pieceSet.displayTitle) via \(outcome.pieceSet.generatedByLabel) (\(outcome.fallbackPieceCount) piece(s) used Staunton fallback).\(folderSuffix)"
            } else {
                pieceGeneratorStatus = "Generated \(outcome.pieceSet.displayTitle) via \(outcome.pieceSet.generatedByLabel).\(folderSuffix)"
            }
        } catch {
            pieceGeneratorStatus = error.localizedDescription
        }
    }

    public var isUserTurn: Bool {
        if board.status.isGameOver { return false }
        if !isAIOpponentEnabled { return true }
        return board.sideToMove == userSide && !isAIThinking
    }

    public func playMove(_ move: ChessMove, keepOpponentBlueAt blueSquare: ChessSquare? = nil) {
        let boardBefore = board
        let movingSide = boardBefore.sideToMove
        highlightedBestMove = nil
        if let blueSquare {
            opponentBluePieceSquare = blueSquare
        } else if opponentBluePieceSquare == move.to || opponentBluePieceSquare == move.from {
            opponentBluePieceSquare = nil
        }

        let bestBefore = ChessSearchEngine.topCandidateMoves(on: boardBefore, depth: 2, limit: 1).first

        guard board.applyMove(move, at: Date(), timeZone: .current) else { return }

        if let record = board.turnRecords.last {
            let evalAfterWhite = ChessSearchEngine.evaluateWhitePerspective(board, depth: 1)
            let evalAfterMover = movingSide == .white ? evalAfterWhite : -evalAfterWhite
            let bestMoverScore = bestBefore?.centipawns ?? evalAfterMover
            let cpLoss = max(0, bestMoverScore - evalAfterMover)
            moveEvaluations.append(
                MoveEvaluationRecord(
                    plyNumber: record.plyNumber,
                    side: movingSide,
                    san: record.san,
                    centipawnLoss: cpLoss,
                    bestAlternativeUCI: bestBefore?.move.uciString
                )
            )
        }

        if board.status.isGameOver {
            finalizeSkillCalibrationIfNeeded()
            return
        }

        if isAIOpponentEnabled && board.sideToMove != userSide {
            triggerAIOpponentMove()
        }
    }

    public func startNewMatch(userSide: ChessSide? = nil, vsAI: Bool? = nil) {
        aiMoveTask?.cancel()
        aiMoveTask = nil
        isAIThinking = false
        if let userSide { self.userSide = userSide }
        if let vsAI { self.isAIOpponentEnabled = vsAI }
        isBoardFlipped = (self.isAIOpponentEnabled && self.userSide == .black)
        board = ChessBoard(startedAt: Date())
        moveEvaluations = []
        lastOpponentMoveSource = nil
        hasRecordedCurrentMatchSkill = false
        highlightedBestMove = nil
        opponentBluePieceSquare = nil
        bestMoveStatusMessage = nil

        if isAIOpponentEnabled && board.sideToMove != self.userSide {
            triggerAIOpponentMove()
        }
    }

    public func undoLastMove() {
        aiMoveTask?.cancel()
        aiMoveTask = nil
        isAIThinking = false
        highlightedBestMove = nil
        opponentBluePieceSquare = nil

        // Reverses Black and White moves strictly one ply (turn by turn) for both players.
        if board.undoLastMove(), !moveEvaluations.isEmpty {
            moveEvaluations.removeLast()
        }
    }

    public func resignCurrentSide() {
        aiMoveTask?.cancel()
        aiMoveTask = nil
        isAIThinking = false
        highlightedBestMove = nil
        opponentBluePieceSquare = nil
        board.resign(side: isAIOpponentEnabled ? userSide : board.sideToMove)
        finalizeSkillCalibrationIfNeeded()
    }

    /// Highlights the best-move chess piece for the current side to move (AI or human, White or Black)
    /// in contrasting red without moving the piece.
    @discardableResult
    public func highlightBestMove() -> BestMoveCandidate? {
        guard !board.status.isGameOver else {
            highlightedBestMove = nil
            bestMoveStatusMessage = "Match is already finished."
            return nil
        }
        guard let analysis = BestMoveRecommendationService.analyzePosition(on: board, depth: 2) else {
            highlightedBestMove = nil
            bestMoveStatusMessage = "No legal moves available."
            return nil
        }
        highlightedBestMove = analysis.bestCandidate
        bestMoveStatusMessage = "Best Move (\(analysis.bestCandidate.side.displayName)): \(analysis.bestCandidate.san) — \(analysis.bestCandidate.winStats.inlineSummary)"
        return analysis.bestCandidate
    }

    /// Automatically plays the highlighted best move (or computes and plays it immediately)
    /// for whichever player/colour is currently to move (AI or human, White or Black).
    public func makeBestMove() {
        guard !board.status.isGameOver else { return }
        aiMoveTask?.cancel()
        aiMoveTask = nil
        isAIThinking = false

        let legalMoves = board.legalMoves()
        let moveToPlay: ChessMove?
        if let highlighted = highlightedBestMove,
           highlighted.side == board.sideToMove,
           legalMoves.contains(highlighted.move) {
            moveToPlay = highlighted.move
        } else {
            moveToPlay = BestMoveRecommendationService.analyzePosition(on: board, depth: 2)?.bestCandidate.move
        }

        guard let moveToPlay else { return }
        highlightedBestMove = nil
        playMove(moveToPlay)
    }

    /// Computes and highlights the best move, generates the 5-section Grandmaster Best Move
    /// Recommendation Markdown report with dynamic win/loss %, and auto-saves it into
    /// `<Folder>/Best Move Recommendations/<MatchFirstMove_Timestamp_CityTZ> Best Move Recommendations/`.
    public func generateAndSaveBestMoveRecommendation() async {
        guard !board.status.isGameOver else {
            bestMoveStatusMessage = "Match is already finished."
            return
        }
        isGeneratingBestMoveReport = true
        defer { isGeneratingBestMoveReport = false }

        // Immediately highlight the best-move piece in contrasting red while report generates
        _ = highlightBestMove()

        guard let report = await bestMoveService.generateRecommendation(
            board: board,
            evaluations: moveEvaluations,
            keys: apiKeyManager.resolvedFallbackChain(),
            consentGranted: aiDataConsentGranted,
            generatedAt: Date(),
            timeZone: .current
        ) else {
            bestMoveStatusMessage = "Could not compute a Best Move recommendation for this position."
            return
        }

        highlightedBestMove = report.analysis.bestCandidate
        latestBestMoveReport = report

        do {
            let savedURL = try reportFolderManager.saveBestMoveReport(report)
            bestMoveStatusMessage = "Auto-saved \(savedURL.lastPathComponent) (\(report.sourceLabel))."
        } catch {
            bestMoveStatusMessage = "Generated recommendation, but could not write file: \(error.localizedDescription)"
        }
    }

    public func flipBoard() {
        isBoardFlipped.toggle()
    }

    public func keyboardShortcut(for action: AppShortcutAction) -> KeyboardShortcut? {
        _ = shortcutRevision
        guard let binding = shortcutStore.binding(for: action),
              let firstChar = binding.key.lowercased().first else {
            return nil
        }
        var modifiers: EventModifiers = []
        if binding.command { modifiers.insert(.command) }
        if binding.shift { modifiers.insert(.shift) }
        if binding.option { modifiers.insert(.option) }
        if binding.control { modifiers.insert(.control) }
        return KeyboardShortcut(KeyEquivalent(firstChar), modifiers: modifiers)
    }

    private func triggerAIOpponentMove() {
        aiMoveTask?.cancel()
        isAIThinking = true
        let snapshotBoard = board
        let expectedFEN = snapshotBoard.toFEN()
        let expectedPlies = snapshotBoard.turnRecords.count
        let profile = skillManager.profile
        let keys = apiKeyManager.resolvedFallbackChain()
        let consent = aiDataConsentGranted

        aiMoveTask = Task { [weak self] in
            guard let self else { return }
            let decision = await self.aiStrategist.selectOpponentMove(
                on: snapshotBoard,
                profile: profile,
                keys: keys,
                consentGranted: consent
            )
            guard !Task.isCancelled else { return }
            // Apply only if the board is still at the exact position this move was computed for
            guard self.board.toFEN() == expectedFEN,
                  self.board.turnRecords.count == expectedPlies,
                  !self.board.status.isGameOver else {
                self.isAIThinking = false
                return
            }
            if let decision {
                self.lastOpponentMoveSource = decision.sourceDescription
                if self.opponentNextMoveAsBlue {
                    // Turn the opponent's piece contrasting blue (keeping monochrome outline) for the configured wait duration before moving
                    self.opponentBluePieceSquare = decision.move.from
                    let delayNanos = UInt64(max(0.0, self.opponentBlueDelaySeconds) * 1_000_000_000)
                    if delayNanos > 0 {
                        try? await Task.sleep(nanoseconds: delayNanos)
                    }
                    guard !Task.isCancelled,
                          self.board.toFEN() == expectedFEN,
                          self.board.turnRecords.count == expectedPlies,
                          !self.board.status.isGameOver else {
                        self.isAIThinking = false
                        return
                    }
                    self.isAIThinking = false
                    self.playMove(decision.move, keepOpponentBlueAt: decision.move.to)
                } else {
                    self.isAIThinking = false
                    self.playMove(decision.move)
                }
            } else {
                self.isAIThinking = false
            }
        }
    }

    private func finalizeSkillCalibrationIfNeeded() {
        guard !hasRecordedCurrentMatchSkill else { return }
        hasRecordedCurrentMatchSkill = true
        if isAIOpponentEnabled {
            _ = skillManager.recordCompletedMatch(
                userSide: userSide,
                gameStatus: board.status,
                evaluations: moveEvaluations
            )
            skillProfileRevision += 1
        }
        // Automatically generate and save the timestamped Markdown match report on match completion
        if !board.turnRecords.isEmpty {
            Task { [weak self] in
                await self?.generateAndSaveCurrentMatchReport()
            }
        }
    }

    public func generateAndSaveCurrentMatchReport() async {
        guard !board.turnRecords.isEmpty else {
            reportStatusMessage = "Play at least one move before generating a match report."
            return
        }
        isGeneratingReport = true
        defer { isGeneratingReport = false }

        let report = await reportGenerator.generateReport(
            board: board,
            evaluations: moveEvaluations,
            userSide: userSide,
            isAIOpponent: isAIOpponentEnabled,
            pieceSetTitle: activePieceSet.displayTitle,
            skillProfile: skillManager.profile,
            keys: apiKeyManager.resolvedFallbackChain(),
            consentGranted: aiDataConsentGranted,
            generatedAt: Date(),
            timeZone: .current
        )
        latestGeneratedReport = report

        do {
            let savedURL = try reportFolderManager.saveReport(report)
            reportStatusMessage = "Auto-saved \(savedURL.lastPathComponent) (\(report.coachingSource))."
        } catch {
            reportStatusMessage = "Generated report in memory, but could not write file: \(error.localizedDescription)"
        }
    }

    public func applyAppearance() {
        guard let app = NSApp else { return }
        switch appearanceMode {
        case .light:
            app.appearance = NSAppearance(named: .aqua)
        case .dark:
            app.appearance = NSAppearance(named: .darkAqua)
        case .auto:
            app.appearance = nil
        }
    }

    public func assignShortcut(_ binding: ShortcutBinding, to action: AppShortcutAction) -> ShortcutAssignmentResult {
        let result = shortcutStore.assign(binding, to: action)
        shortcutRevision += 1
        return result
    }

    public func clearShortcut(for action: AppShortcutAction) {
        shortcutStore.clear(action: action)
        shortcutRevision += 1
    }

    public func clearAllShortcuts() {
        shortcutStore.clearAll()
        shortcutRevision += 1
    }
}
