import Foundation

public struct HistoricalPieceSet: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let countryOfOrigin: String
    public let year: String
    public let historicalNote: String
    public let generatedByLabel: String
    public let generatedAt: Date
    public let pieces: [ChessPieceType: VectorPieceGlyph]

    public init(
        countryOfOrigin: String,
        year: String,
        historicalNote: String,
        generatedByLabel: String,
        generatedAt: Date = Date(),
        pieces: [ChessPieceType: VectorPieceGlyph]
    ) {
        self.id = Self.cacheKey(country: countryOfOrigin, year: year)
        self.countryOfOrigin = countryOfOrigin
        self.year = year
        self.historicalNote = historicalNote
        self.generatedByLabel = generatedByLabel
        self.generatedAt = generatedAt
        self.pieces = pieces
    }

    private enum CodingKeys: String, CodingKey {
        case id, countryOfOrigin, year, historicalNote, generatedByLabel, generatedAt, pieces
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.countryOfOrigin = try c.decode(String.self, forKey: .countryOfOrigin)
        self.year = try c.decode(String.self, forKey: .year)
        self.historicalNote = try c.decode(String.self, forKey: .historicalNote)
        self.generatedByLabel = try c.decode(String.self, forKey: .generatedByLabel)
        self.generatedAt = try c.decodeIfPresent(Date.self, forKey: .generatedAt) ?? Date()
        self.pieces = try c.decode([ChessPieceType: VectorPieceGlyph].self, forKey: .pieces)
    }

    public var displayTitle: String {
        if countryOfOrigin.isEmpty && year.isEmpty {
            return "Classic Staunton"
        }
        return "\(countryOfOrigin) · \(year)"
    }

    public func glyph(for type: ChessPieceType) -> VectorPieceGlyph {
        pieces[type] ?? ClassicStauntonVectors.glyph(for: type)
    }

    /// Generates an appropriately named subfolder including country, year, and date/timestamp.
    public static func makeSubfolderName(
        country: String,
        year: String,
        date: Date = Date(),
        timeZone: TimeZone = .current
    ) -> String {
        let safeCountry = sanitizePathSegment(country.isEmpty ? "UnknownCountry" : country)
        let safeYear = sanitizePathSegment(year.isEmpty ? "UnknownYear" : year)
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let stamp = df.string(from: date)
        let tz = (timeZone.abbreviation(for: date) ?? "UTC")
            .replacingOccurrences(of: "[^A-Za-z0-9+-]", with: "", options: .regularExpression)
        return "\(safeCountry)_\(safeYear)_\(stamp)_\(tz)"
    }

    private static func sanitizePathSegment(_ raw: String) -> String {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "[^A-Za-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return cleaned.isEmpty ? "PieceSet" : cleaned
    }

    /// Exports a standalone crisp monochrome SVG image file for a piece type.
    public func svgDocument(for type: ChessPieceType) -> String {
        let g = glyph(for: type)
        let detailTags = g.detailPaths
            .map { #"  <path d="\#($0)" fill="none" stroke="\#("#000000")" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>"# }
            .joined(separator: "\n")
        return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="256" height="256">
          <path d="\(g.silhouettePath)" fill="#FFFFFF" stroke="#000000" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round"/>
        \(detailTags)
        </svg>
        """
    }

    public static let classicStaunton: HistoricalPieceSet = {
        var map: [ChessPieceType: VectorPieceGlyph] = [:]
        for type in ChessPieceType.allCases {
            map[type] = ClassicStauntonVectors.glyph(for: type)
        }
        return HistoricalPieceSet(
            countryOfOrigin: "",
            year: "",
            historicalNote: "Classic high-contrast monochrome Staunton silhouettes.",
            generatedByLabel: "Built-in",
            pieces: map
        )
    }()

    public static func cacheKey(country: String, year: String) -> String {
        let normCountry = country
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let normYear = year
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        if normCountry.isEmpty && normYear.isEmpty {
            return "classic_staunton"
        }
        return "\(normCountry)__\(normYear)"
    }
}

public enum SVGPathValidator {
    private static let allowedCommands = Set("MLHVCQSTAZmlhvcqstaz")

    /// Validates that an SVG path string contains only safe drawing commands and valid finite
    /// numeric coordinates, with at least a move + drawing command.
    public static func isValid(_ rawPath: String) -> Bool {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8, trimmed.count <= 8000 else { return false }

        var hasMove = false
        var hasDraw = false
        var numberCount = 0

        var buffer = ""
        func validateBuffer() -> Bool {
            guard !buffer.isEmpty else { return true }
            defer { buffer = "" }
            guard let val = Double(buffer), val.isFinite, val >= -2000, val <= 2000 else {
                return false
            }
            numberCount += 1
            return true
        }

        for ch in trimmed {
            if ch.isLetter && ch != "e" && ch != "E" {
                guard allowedCommands.contains(ch) else { return false }
                guard validateBuffer() else { return false }
                if ch == "M" || ch == "m" { hasMove = true }
                if "LlCcQqSsTtHhVvAa".contains(ch) {
                    hasDraw = true
                }
            } else if ch == "," || ch.isWhitespace {
                guard validateBuffer() else { return false }
            } else if ch == "-" || ch == "+" {
                if !buffer.isEmpty && !buffer.hasSuffix("e") && !buffer.hasSuffix("E") {
                    guard validateBuffer() else { return false }
                }
                buffer.append(ch)
            } else if ch.isNumber || ch == "." || ch == "e" || ch == "E" {
                buffer.append(ch)
            } else {
                return false
            }
        }
        guard validateBuffer() else { return false }

        return hasMove && hasDraw && numberCount >= 6
    }
}

public final class PieceSetCacheStore: Sendable {
    private let cacheDirectory: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.cacheDirectory = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.cacheDirectory = appSupport
                .appendingPathComponent("Stelafen", isDirectory: true)
                .appendingPathComponent("PieceCache", isDirectory: true)
        }
    }

    public func load(country: String, year: String) -> HistoricalPieceSet? {
        let key = HistoricalPieceSet.cacheKey(country: country, year: year)
        let fileURL = cacheDirectory.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(HistoricalPieceSet.self, from: data)
    }

    public func save(_ set: HistoricalPieceSet) {
        do {
            try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            let fileURL = cacheDirectory.appendingPathComponent("\(set.id).json")
            let data = try JSONEncoder().encode(set)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Non-fatal cache write error
        }
    }

    public func loadAllCachedSets() -> [HistoricalPieceSet] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: nil
        ) else {
            return []
        }
        return urls
            .filter { $0.pathExtension == "json" }
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap { try? JSONDecoder().decode(HistoricalPieceSet.self, from: $0) }
            .sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
    }
}

public enum GeneratedPiecesSearchEngine {
    private static let naturalLanguageStopWords: Set<String> = [
        "a", "an", "and", "chess", "country", "era", "for", "from", "generated",
        "in", "made", "of", "origin", "piece", "pieces", "set", "sets", "shape",
        "shapes", "show", "skin", "skins", "style", "the", "year"
    ]

    /// Searches saved historical chess piece sets using natural-language queries (e.g.
    /// "chess pieces from Singapore in 1981") as well as Boolean operators (`AND`, `OR`, `NOT`, `-exclude`, `"phrase"`).
    public static func search(_ query: String, in sets: [HistoricalPieceSet]) -> [HistoricalPieceSet] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sets }

        let tokens = tokenize(trimmed)
        guard !tokens.isEmpty else { return sets }

        return sets.filter { set in
            let haystack = "\(set.countryOfOrigin) \(set.year) \(set.displayTitle) \(set.historicalNote)".lowercased()
            return evaluate(tokens: tokens, against: haystack)
        }
    }

    private enum Token {
        case term(String)
        case excluded(String)
        case andOp
        case orOp
        case notOp
    }

    private static func tokenize(_ query: String) -> [Token] {
        var result: [Token] = []
        var idx = query.startIndex
        while idx < query.endIndex {
            let ch = query[idx]
            if ch.isWhitespace || ch == "," || ch == "·" {
                idx = query.index(after: idx)
                continue
            }
            if ch == "\"" {
                let start = query.index(after: idx)
                if let end = query[start...].firstIndex(of: "\"") {
                    let phrase = String(query[start..<end]).lowercased().trimmingCharacters(in: .whitespaces)
                    if !phrase.isEmpty { result.append(.term(phrase)) }
                    idx = query.index(after: end)
                } else {
                    let phrase = String(query[start...]).lowercased().trimmingCharacters(in: .whitespaces)
                    if !phrase.isEmpty { result.append(.term(phrase)) }
                    break
                }
                continue
            }

            var end = idx
            while end < query.endIndex && !query[end].isWhitespace && query[end] != "," && query[end] != "·" {
                end = query.index(after: end)
            }
            let raw = String(query[idx..<end])
            switch raw {
            case "AND":
                result.append(.andOp)
            case "OR":
                result.append(.orOp)
            case "NOT":
                result.append(.notOp)
            default:
                if raw.hasPrefix("-") && raw.count > 1 {
                    result.append(.excluded(String(raw.dropFirst()).lowercased()))
                } else {
                    let lower = raw.lowercased()
                    if !naturalLanguageStopWords.contains(lower) {
                        result.append(.term(lower))
                    }
                }
            }
            idx = end
        }
        return result
    }

    private static func evaluate(tokens: [Token], against haystack: String) -> Bool {
        var acc: Bool?
        var pendingOr = false
        var negateNext = false

        for token in tokens {
            switch token {
            case .andOp:
                pendingOr = false
            case .orOp:
                pendingOr = true
            case .notOp:
                negateNext = true
            case .excluded(let word):
                let match = !haystack.contains(word)
                acc = combine(acc, with: match, useOr: false)
                pendingOr = false
                negateNext = false
            case .term(let word):
                let rawMatch = haystack.contains(word)
                let match = negateNext ? !rawMatch : rawMatch
                acc = combine(acc, with: match, useOr: pendingOr)
                pendingOr = false
                negateNext = false
            }
        }
        return acc ?? true
    }

    private static func combine(_ lhs: Bool?, with rhs: Bool, useOr: Bool) -> Bool {
        guard let lhs else { return rhs }
        return useOr ? (lhs || rhs) : (lhs && rhs)
    }
}
