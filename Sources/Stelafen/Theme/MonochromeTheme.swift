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
                .foregroundStyle(fgColor)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .background(
                    RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
                        .fill(bgColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: spec.cornerRadius, style: .continuous)
                        .strokeBorder(outlineColor ?? .clear, lineWidth: outlineColor == nil ? 0 : 1.5)
                )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in isPressed = true }
                .onEnded { _ in isPressed = false }
        )
        .accessibilityLabel(labelText)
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

    public let shortcutStore: ShortcutMappingStore
    public var shortcutRevision: Int = 0
    public let launchAtLogin = LaunchAtLoginManager()

    // Slice 3: Keychain-Backed Top-Down Fallback AI API Key Manager
    public let apiKeyManager = APIKeyManager()
    public let aiClient = AIFallbackClient()
    public var apiKeyRevision: Int = 0

    // Slice 4: Historical Chess Piece Generator & Cache
    public let pieceGenerator = PieceGeneratorService()
    public var activePieceSet: HistoricalPieceSet = .classicStaunton
    public var cachedPieceSets: [HistoricalPieceSet] = []
    public var countryOfOriginInput: String = ""
    public var yearInput: String = ""
    public var isGeneratingPieces: Bool = false
    public var pieceGeneratorStatus: String?

    // Slice 2: Live FIDE Chess Board State
    public var board: ChessBoard = ChessBoard()
    public var isBoardFlipped: Bool = false

    public init() {
        self.appearanceMode = AppearancePreferences.load()
        self.aiDataConsentGranted = UserDefaults.standard.bool(forKey: "stelafen.aiDataConsentGranted")
        self.shortcutStore = ShortcutMappingStore()
        self.cachedPieceSets = pieceGenerator.listCachedSets()
        applyAppearance()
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
            cachedPieceSets = pieceGenerator.listCachedSets()
            if outcome.fromCache {
                pieceGeneratorStatus = "Loaded cached monochrome set: \(outcome.pieceSet.displayTitle)."
            } else if outcome.fallbackPieceCount > 0 {
                pieceGeneratorStatus = "Generated \(outcome.pieceSet.displayTitle) via \(outcome.pieceSet.generatedByLabel) (\(outcome.fallbackPieceCount) piece(s) used Staunton fallback)."
            } else {
                pieceGeneratorStatus = "Generated \(outcome.pieceSet.displayTitle) via \(outcome.pieceSet.generatedByLabel)."
            }
        } catch {
            pieceGeneratorStatus = error.localizedDescription
        }
    }

    public func playMove(_ move: ChessMove) {
        _ = board.applyMove(move, at: Date(), timeZone: .current)
    }

    public func startNewMatch() {
        board = ChessBoard(startedAt: Date())
    }

    public func undoLastMove() {
        _ = board.undoLastMove()
    }

    public func resignCurrentSide() {
        board.resign(side: board.sideToMove)
    }

    public func flipBoard() {
        isBoardFlipped.toggle()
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
