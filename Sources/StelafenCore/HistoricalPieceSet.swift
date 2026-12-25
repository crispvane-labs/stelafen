import Foundation

public struct HistoricalPieceSet: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let countryOfOrigin: String
    public let year: String
    public let historicalNote: String
    public let generatedByLabel: String
    public let pieces: [ChessPieceType: VectorPieceGlyph]

    public init(
        countryOfOrigin: String,
        year: String,
        historicalNote: String,
        generatedByLabel: String,
        pieces: [ChessPieceType: VectorPieceGlyph]
    ) {
        self.id = Self.cacheKey(country: countryOfOrigin, year: year)
        self.countryOfOrigin = countryOfOrigin
        self.year = year
        self.historicalNote = historicalNote
        self.generatedByLabel = generatedByLabel
        self.pieces = pieces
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
    private static let allowedCommands = Set("MLHVCQZmlhvcqz")

    /// Validates that an SVG path string contains only safe drawing commands and valid numeric
    /// coordinates within a reasonable normalized 0...100 canvas, with at least a move + drawing command.
    public static func isValid(_ rawPath: String) -> Bool {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8, trimmed.count <= 4000 else { return false }

        var hasMove = false
        var hasDraw = false
        var numberCount = 0

        var buffer = ""
        func validateBuffer() -> Bool {
            guard !buffer.isEmpty else { return true }
            defer { buffer = "" }
            guard let val = Double(buffer), val.isFinite, val >= -20, val <= 120 else {
                return false
            }
            numberCount += 1
            return true
        }

        for ch in trimmed {
            if ch.isLetter {
                guard allowedCommands.contains(ch) else { return false }
                guard validateBuffer() else { return false }
                if ch == "M" || ch == "m" { hasMove = true }
                if ch == "L" || ch == "l" || ch == "C" || ch == "c" || ch == "Q" || ch == "q" || ch == "H" || ch == "h" || ch == "V" || ch == "v" {
                    hasDraw = true
                }
            } else if ch == "," || ch.isWhitespace {
                guard validateBuffer() else { return false }
            } else if ch == "-" {
                if !buffer.isEmpty {
                    guard validateBuffer() else { return false }
                }
                buffer.append(ch)
            } else if ch.isNumber || ch == "." {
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
