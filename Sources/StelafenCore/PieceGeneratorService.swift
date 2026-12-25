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
            maxTokens: 8192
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

        var root: [String: Any]?
        if let jsonStart = cleaned.firstIndex(of: "{"),
           let jsonEnd = cleaned.lastIndex(of: "}"),
           jsonStart < jsonEnd {
            let jsonSlice = String(cleaned[jsonStart...jsonEnd])
            if let data = jsonSlice.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                root = obj
            }
        }

        // Extract piece dictionary flexibly from dictionary, array, or top-level keys
        var normalizedPieceEntries: [ChessPieceType: [String: Any]] = [:]
        var note = "Historical monochrome chess silhouettes inspired by \(country) (\(year))."

        if let root {
            if let rawNote = findString(in: root, keys: ["historicalNote", "historical_note", "note", "description"]) {
                note = rawNote
            }

            // Case 1: nested dictionary under "pieces" / "pieceSet" / "chessPieces"
            if let piecesDict = findDict(in: root, keys: ["pieces", "pieceSet", "piece_set", "chessPieces", "chess_pieces"]) {
                for k in piecesDict.keys.sorted() {
                    if let v = piecesDict[k], let type = matchPieceType(k), let entry = coercePieceEntry(v) {
                        // Prefer exact lowercase key if case-colliding keys exist
                        if normalizedPieceEntries[type] == nil || k == type.rawValue {
                            normalizedPieceEntries[type] = entry
                        }
                    }
                }
            }

            // Case 2: nested array under "pieces" (e.g. [{"type": "king", "silhouettePath": "..."}])
            if normalizedPieceEntries.isEmpty,
               let piecesArray = findArray(in: root, keys: ["pieces", "pieceSet", "chessPieces"]) {
                for item in piecesArray {
                    if let dict = item as? [String: Any],
                       let typeName = findString(in: dict, keys: ["type", "piece", "name", "role"]),
                       let type = matchPieceType(typeName) {
                        normalizedPieceEntries[type] = dict
                    }
                }
            }

            // Case 3: top-level piece keys directly on root (e.g. {"king": {...}, "queen": {...}})
            if normalizedPieceEntries.isEmpty {
                for (k, v) in root {
                    if let type = matchPieceType(k), let entry = coercePieceEntry(v) {
                        normalizedPieceEntries[type] = entry
                    }
                }
            }
        }

        // Case 4: Truncated JSON fallback — recover any complete piece silhouettes via regex
        if normalizedPieceEntries.isEmpty {
            normalizedPieceEntries = recoverPiecesFromTruncatedText(cleaned)
        }

        guard !normalizedPieceEntries.isEmpty else {
            throw PieceGeneratorError.invalidAIResponse
        }

        var validatedPieces: [ChessPieceType: VectorPieceGlyph] = [:]
        var fallbackCount = 0

        for type in ChessPieceType.allCases {
            if let entry = normalizedPieceEntries[type],
               let sil = findString(in: entry, keys: ["silhouettePath", "silhouette_path", "silhouette", "path", "d"]),
               SVGPathValidator.isValid(sil) {
                let rawDetails = findStringArray(in: entry, keys: ["detailPaths", "detail_paths", "details", "innerPaths", "inner_paths"])
                let safeDetails = Array(rawDetails.filter { SVGPathValidator.isValidDetail($0) }.prefix(12))
                validatedPieces[type] = VectorPieceGlyph(silhouettePath: sil, detailPaths: safeDetails)
            } else {
                validatedPieces[type] = ClassicStauntonVectors.glyph(for: type)
                fallbackCount += 1
            }
        }

        // Require at least 1 valid AI-sculpted piece; otherwise treat as unparseable
        guard fallbackCount < ChessPieceType.allCases.count else {
            throw PieceGeneratorError.invalidAIResponse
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

    private static func matchPieceType(_ rawKey: String) -> ChessPieceType? {
        let lower = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ChessPieceType.allCases.first { $0.rawValue == lower }
    }

    private static func coercePieceEntry(_ value: Any) -> [String: Any]? {
        if let dict = value as? [String: Any] {
            return dict
        }
        if let pathString = value as? String {
            return ["silhouettePath": pathString, "detailPaths": [String]()]
        }
        return nil
    }

    /// Collision-safe, deterministic case-insensitive dictionary lookup (never traps on duplicate case-colliding keys).
    private static func caseInsensitiveMap(_ dict: [String: Any]) -> [String: Any] {
        var map: [String: Any] = [:]
        for key in dict.keys.sorted() {
            let lower = key.lowercased()
            if map[lower] == nil, let val = dict[key] {
                map[lower] = val
            }
        }
        return map
    }

    private static func findString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let val = dict[key] as? String {
                let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        let lowerMap = caseInsensitiveMap(dict)
        for key in keys {
            if let val = lowerMap[key.lowercased()] as? String {
                let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func findDict(in dict: [String: Any], keys: [String]) -> [String: Any]? {
        for key in keys {
            if let val = dict[key] as? [String: Any] { return val }
        }
        let lowerMap = caseInsensitiveMap(dict)
        for key in keys {
            if let val = lowerMap[key.lowercased()] as? [String: Any] {
                return val
            }
        }
        return nil
    }

    private static func findArray(in dict: [String: Any], keys: [String]) -> [Any]? {
        for key in keys {
            if let val = dict[key] as? [Any] { return val }
        }
        let lowerMap = caseInsensitiveMap(dict)
        for key in keys {
            if let val = lowerMap[key.lowercased()] as? [Any] {
                return val
            }
        }
        return nil
    }

    private static func findStringArray(in dict: [String: Any], keys: [String]) -> [String] {
        for key in keys {
            if let arr = dict[key] as? [String] { return arr }
            if let single = dict[key] as? String, !single.isEmpty { return [single] }
        }
        let lowerMap = caseInsensitiveMap(dict)
        for key in keys {
            if let arr = lowerMap[key.lowercased()] as? [String] {
                return arr
            }
            if let single = lowerMap[key.lowercased()] as? String, !single.isEmpty {
                return [single]
            }
        }
        return []
    }

    private static func recoverPiecesFromTruncatedText(_ text: String) -> [ChessPieceType: [String: Any]] {
        var recovered: [ChessPieceType: [String: Any]] = [:]
        for type in ChessPieceType.allCases {
            let pattern = #""\#(type.rawValue)"\s*:\s*\{[^{}]*"(?:silhouettePath|silhouette_path|silhouette|path|d)"\s*:\s*"([^"]+)""#
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let pathRange = Range(match.range(at: 1), in: text) {
                recovered[type] = ["silhouettePath": String(text[pathRange]), "detailPaths": [String]()]
            }
        }
        return recovered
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
