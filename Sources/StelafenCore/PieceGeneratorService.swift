import Foundation

public enum PieceGeneratorError: Error, LocalizedError, Equatable, Sendable {
    case missingCountryOrYear
    case invalidAIResponse
    case aiFailure(String)

    public var errorDescription: String? {
        switch self {
        case .missingCountryOrYear:
            return "Please enter both a Chess Pieces Country of Origin and a Year."
        case .invalidAIResponse:
            return "The AI response could not be parsed into valid monochrome chess piece vectors."
        case .aiFailure(let message):
            return message
        }
    }
}

public struct PieceGenerationOutcome: Equatable, Sendable {
    public let pieceSet: HistoricalPieceSet
    public let fromCache: Bool
    public let fallbackPieceCount: Int

    public init(pieceSet: HistoricalPieceSet, fromCache: Bool, fallbackPieceCount: Int) {
        self.pieceSet = pieceSet
        self.fromCache = fromCache
        self.fallbackPieceCount = fallbackPieceCount
    }
}

public final class PieceGeneratorService: Sendable {
    private let aiClient: AIFallbackClient
    private let cache: PieceSetCacheStore

    public init(
        aiClient: AIFallbackClient = AIFallbackClient(),
        cache: PieceSetCacheStore = PieceSetCacheStore()
    ) {
        self.aiClient = aiClient
        self.cache = cache
    }

    public func listCachedSets() -> [HistoricalPieceSet] {
        cache.loadAllCachedSets()
    }

    public func generatePieceSet(
        countryOfOrigin: String,
        year: String,
        keys: [ResolvedAPIKey],
        consentGranted: Bool,
        bypassCache: Bool = false
    ) async throws -> PieceGenerationOutcome {
        let country = countryOfOrigin.trimmingCharacters(in: .whitespacesAndNewlines)
        let yr = year.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !country.isEmpty, !yr.isEmpty else {
            throw PieceGeneratorError.missingCountryOrYear
        }

        if !bypassCache, let cached = cache.load(country: country, year: yr) {
            return PieceGenerationOutcome(pieceSet: cached, fromCache: true, fallbackPieceCount: 0)
        }

        let prompt = AIRequestPrompt(
            systemPrompt: """
            You are a master historical chess sculptor and SVG vector designer.
            Output ONLY valid raw JSON (no markdown fences, no commentary) describing 6 distinctive, culturally authentic monochrome chess piece silhouettes inspired by the requested country of origin and historical year.
            Every silhouettePath and detailPath MUST use normalized 0..100 coordinates and ONLY standard SVG commands M, L, H, V, C, Q, Z.
            Ensure each piece (king, queen, rook, bishop, knight, pawn) has a recognizable chess hierarchy and bold closed silhouettePath ending in Z, plus 2-4 crisp interior carved detailPaths.
            JSON schema:
            {
              "historicalNote": "1-2 sentence explanation of the architectural/artistic motifs from that country and year.",
              "pieces": {
                "king": { "silhouettePath": "M ... Z", "detailPaths": ["M ..."] },
                "queen": { "silhouettePath": "M ... Z", "detailPaths": ["M ..."] },
                "rook": { "silhouettePath": "M ... Z", "detailPaths": ["M ..."] },
                "bishop": { "silhouettePath": "M ... Z", "detailPaths": ["M ..."] },
                "knight": { "silhouettePath": "M ... Z", "detailPaths": ["M ..."] },
                "pawn": { "silhouettePath": "M ... Z", "detailPaths": ["M ..."] }
              }
            }
            """,
            userPrompt: "Generate a complete 6-piece monochrome vector chess set in JSON format inspired by Country of Origin: \(country), Year: \(yr).",
            expectJSON: true,
            maxTokens: 4096
        )

        let result: AICompletionResult
        do {
            result = try await aiClient.complete(prompt: prompt, keys: keys, consentGranted: consentGranted)
        } catch {
            throw PieceGeneratorError.aiFailure(error.localizedDescription)
        }

        let (parsedSet, fallbackCount) = try Self.parseAIResponse(
            result.text,
            country: country,
            year: yr,
            usedKeyLabel: "\(result.usedKeyLabel) (\(result.usedProvider.displayName))"
        )

        cache.save(parsedSet)
        return PieceGenerationOutcome(pieceSet: parsedSet, fromCache: false, fallbackPieceCount: fallbackCount)
    }

    public static func parseAIResponse(
        _ rawText: String,
        country: String,
        year: String,
        usedKeyLabel: String
    ) throws -> (HistoricalPieceSet, Int) {
        let cleaned = stripCodeFences(rawText)
        guard let jsonStart = cleaned.firstIndex(of: "{"),
              let jsonEnd = cleaned.lastIndex(of: "}") else {
            throw PieceGeneratorError.invalidAIResponse
        }
        let jsonSlice = String(cleaned[jsonStart...jsonEnd])
        guard let data = jsonSlice.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let piecesDict = root["pieces"] as? [String: Any] else {
            throw PieceGeneratorError.invalidAIResponse
        }

        let note = (root["historicalNote"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? "Historical monochrome chess silhouettes inspired by \(country) (\(year))."

        var validatedPieces: [ChessPieceType: VectorPieceGlyph] = [:]
        var fallbackCount = 0

        for type in ChessPieceType.allCases {
            if let entry = piecesDict[type.rawValue] as? [String: Any],
               let sil = entry["silhouettePath"] as? String,
               SVGPathValidator.isValid(sil) {
                let rawDetails = entry["detailPaths"] as? [String] ?? []
                let safeDetails = rawDetails.filter { SVGPathValidator.isValid($0) }
                validatedPieces[type] = VectorPieceGlyph(silhouettePath: sil, detailPaths: safeDetails)
            } else {
                validatedPieces[type] = ClassicStauntonVectors.glyph(for: type)
                fallbackCount += 1
            }
        }

        let set = HistoricalPieceSet(
            countryOfOrigin: country,
            year: year,
            historicalNote: note,
            generatedByLabel: usedKeyLabel,
            pieces: validatedPieces
        )
        return (set, fallbackCount)
    }

    private static func stripCodeFences(_ input: String) -> String {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```") {
            if let firstNewline = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: firstNewline)...])
            }
            if let lastFence = text.range(of: "```", options: .backwards) {
                text = String(text[..<lastFence.lowerBound])
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
