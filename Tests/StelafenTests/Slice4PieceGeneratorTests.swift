import Foundation
import Testing
@testable import StelafenCore

private actor CountingMockTransport: AITransport {
    private(set) var callCount = 0
    private let responseJSON: String

    init(responseJSON: String) {
        self.responseJSON = responseJSON
    }

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        callCount += 1
        let wrapped = [
            "candidates": [
                ["content": ["parts": [["text": responseJSON]]]]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: wrapped)
        return (data, 200)
    }
}

@Suite("Slice 4 Historical Piece Generator & SVG Sanitizer Tests")
struct Slice4PieceGeneratorTests {

    @Test("SVGPathValidator accepts clean vector paths including arcs/smooth curves and rejects malformed/out-of-bounds strings")
    func svgPathValidation() {
        #expect(SVGPathValidator.isValid("M 20 85 L 80 85 L 65 20 L 35 20 Z") == true)
        #expect(SVGPathValidator.isValid("M 50 15 C 65 15 70 30 60 50 L 75 85 L 25 85 Z") == true)
        #expect(SVGPathValidator.isValid("M 50 20 A 15 15 0 1 0 65 35 L 70 85 L 30 85 Z") == true)
        #expect(SVGPathValidator.isValid("") == false)
        #expect(SVGPathValidator.isValid("M 10 10") == false)
        #expect(SVGPathValidator.isValid("M 0 0 L 9999 9999 Z") == false)
        #expect(SVGPathValidator.isValid("<script>alert(1)</script>") == false)
    }

    @Test("PieceGeneratorService parses code-fenced AI JSON, sanitizes invalid pieces, and caches locally")
    func generateParseFallbackAndCache() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("stelafen-piece-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let validSilhouette = "M 30 85 L 70 85 L 60 25 L 40 25 Z"
        let validDetail = "M 38 60 L 62 60"
        let aiJSON = """
        ```json
        {
          "historicalNote": "Edo-period lacquer and kabuto helmet silhouettes from 1600 Japan.",
          "pieces": {
            "king": { "silhouettePath": "\(validSilhouette)", "detailPaths": ["\(validDetail)"] },
            "queen": { "silhouettePath": "\(validSilhouette)", "detailPaths": ["\(validDetail)"] },
            "rook": { "silhouettePath": "\(validSilhouette)", "detailPaths": ["\(validDetail)"] },
            "bishop": { "silhouettePath": "\(validSilhouette)", "detailPaths": ["\(validDetail)"] },
            "knight": { "silhouettePath": "INVALID GARBAGE", "detailPaths": [] },
            "pawn": { "silhouettePath": "\(validSilhouette)", "detailPaths": ["\(validDetail)"] }
          }
        }
        ```
        """

        let transport = CountingMockTransport(responseJSON: aiJSON)
        let service = PieceGeneratorService(
            aiClient: AIFallbackClient(transport: transport),
            cache: PieceSetCacheStore(directory: tempDir)
        )
        let key = ResolvedAPIKey(id: UUID(), label: "Gemini Primary", provider: .gemini, secret: "AIzaMock")

        // First call hits AI transport
        let outcome1 = try await service.generatePieceSet(
            countryOfOrigin: "Japan",
            year: "1600",
            keys: [key],
            consentGranted: true
        )
        #expect(outcome1.fromCache == false)
        #expect(outcome1.fallbackPieceCount == 1) // knight fell back cleanly to Staunton
        #expect(outcome1.pieceSet.displayTitle == "Japan · 1600")
        #expect(outcome1.pieceSet.glyph(for: .king).silhouettePath == validSilhouette)
        #expect(outcome1.pieceSet.glyph(for: .knight) == ClassicStauntonVectors.glyph(for: .knight))
        #expect(await transport.callCount == 1)

        // Second call with same Country + Year returns instantly from local cache (zero extra API calls)
        let outcome2 = try await service.generatePieceSet(
            countryOfOrigin: "  japan ",
            year: "1600",
            keys: [key],
            consentGranted: true
        )
        #expect(outcome2.fromCache == true)
        #expect(outcome2.pieceSet == outcome1.pieceSet)
        #expect(await transport.callCount == 1)
    }

    @Test("PieceGeneratorService rejects empty Country of Origin or Year")
    func missingInputsRejected() async {
        let service = PieceGeneratorService()
        do {
            _ = try await service.generatePieceSet(countryOfOrigin: "", year: "1600", keys: [], consentGranted: true)
            Issue.record("Expected missingCountryOrYear error")
        } catch let err as PieceGeneratorError {
            #expect(err == .missingCountryOrYear)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("PieceGeneratorService parses alternate JSON shapes, truncated JSON, and strips Gemini thought parts")
    func resilientParsingAndThoughtFiltering() throws {
        // 1. Gemini thought-part filtering
        let geminiPayload = """
        {
          "candidates": [{
            "content": {
              "parts": [
                {"thought": true, "text": "Let me think about {USA 1981} motifs..."},
                {"text": "{\\"king\\": {\\"path\\": \\"M 30 85 L 70 85 L 60 20 L 40 20 Z\\"}}"}
              ]
            }
          }]
        }
        """
        let extracted = AIFallbackClient.extractText(from: Data(geminiPayload.utf8), provider: .gemini)
        #expect(extracted?.contains("Let me think") == false)

        // 2. Top-level capitalized keys with alternate field names ("path", "details")
        let altJSON = """
        {
          "description": "1981 USA modernist skyline silhouettes.",
          "King": { "path": "M 30 85 L 70 85 L 60 15 L 40 15 Z", "details": ["M 40 50 L 60 50"] },
          "Queen": { "silhouette": "M 25 85 L 75 85 L 65 20 L 35 20 Z" }
        }
        """
        let (set1, fallbacks1) = try PieceGeneratorService.parseAIResponse(altJSON, country: "USA", year: "1981", usedKeyLabel: "Test")
        #expect(set1.historicalNote == "1981 USA modernist skyline silhouettes.")
        #expect(fallbacks1 == 4) // 2 valid AI pieces + 4 Staunton fallbacks

        // 3. Truncated JSON recovery (missing closing braces)
        let truncated = """
        {"historicalNote":"USA 1981","pieces":{"king":{"silhouettePath":"M 30 85 L 70 85 L 60 20 L 40 20 Z","detailPaths":[]},"pawn":{"silhouettePath":"M 35 85 L 65 85 L 55 30 L 45 30 Z"
        """
        let (set2, fallbacks2) = try PieceGeneratorService.parseAIResponse(truncated, country: "USA", year: "1981", usedKeyLabel: "Test")
        #expect(fallbacks2 == 4)
        #expect(set2.glyph(for: .king).silhouettePath == "M 30 85 L 70 85 L 60 20 L 40 20 Z")
        #expect(set2.glyph(for: .pawn).silhouettePath == "M 35 85 L 65 85 L 55 30 L 45 30 Z")
    }

    @Test("Subfolder naming, SVG image export, and natural-language piece library search work cleanly")
    func subfolderNamingSVGExportAndNaturalLanguageSearch() {
        let sydney = TimeZone(identifier: "Australia/Sydney")!
        let fixedDate = Date(timeIntervalSince1970: 1_798_185_594)
        let folder = HistoricalPieceSet.makeSubfolderName(country: "Singapore", year: "1981", date: fixedDate, timeZone: sydney)
        #expect(folder.hasPrefix("Singapore_1981_2026-12-25_"))

        let sgSet = HistoricalPieceSet(
            countryOfOrigin: "Singapore",
            year: "1981",
            historicalNote: "Singapore modernist skyline silhouettes.",
            generatedByLabel: "Gemini",
            generatedAt: fixedDate,
            pieces: HistoricalPieceSet.classicStaunton.pieces
        )
        let usaSet = HistoricalPieceSet(
            countryOfOrigin: "USA",
            year: "1981",
            historicalNote: "1981 American architectural chess pieces.",
            generatedByLabel: "Gemini",
            generatedAt: fixedDate,
            pieces: HistoricalPieceSet.classicStaunton.pieces
        )

        let svg = sgSet.svgDocument(for: .king)
        #expect(svg.contains("<svg"))
        #expect(svg.contains("viewBox=\"0 0 100 100\""))

        let sets = [sgSet, usaSet]
        #expect(GeneratedPiecesSearchEngine.search("chess pieces from Singapore in 1981", in: sets) == [sgSet])
        #expect(GeneratedPiecesSearchEngine.search("USA 1981", in: sets) == [usaSet])
        #expect(GeneratedPiecesSearchEngine.search("1981", in: sets).count == 2)
        #expect(GeneratedPiecesSearchEngine.search("1981 -USA", in: sets) == [sgSet])
    }
}
