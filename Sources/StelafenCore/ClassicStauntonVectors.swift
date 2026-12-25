import Foundation

public struct VectorPieceGlyph: Codable, Equatable, Sendable {
    public let silhouettePath: String
    public let detailPaths: [String]

    public init(silhouettePath: String, detailPaths: [String]) {
        self.silhouettePath = silhouettePath
        self.detailPaths = detailPaths
    }
}

public struct PieceContrastSpec: Equatable, Sendable {
    public let fill: MonochromeColorSpec
    public let outerOutline: MonochromeColorSpec
    public let innerDetailStroke: MonochromeColorSpec
    public let outerLineWidth: Double

    /// Resolves deterministic monochrome fill + inverse outline depending on piece side,
    /// board square color, and Light/Dark mode.
    public static func resolve(
        pieceSide: ChessSide,
        isLightSquare: Bool,
        isDarkMode: Bool
    ) -> PieceContrastSpec {
        let fill: MonochromeColorSpec = pieceSide == .white ? .pureWhite : .pureBlack
        let inverseOfSquare: MonochromeColorSpec = isLightSquare ? .pureBlack : .pureWhite
        let inverseOfPiece: MonochromeColorSpec = pieceSide == .white ? .pureBlack : .pureWhite

        // When a piece sits on a same-colored square (e.g. white on white, black on black),
        // boost the inverse outline thickness so the silhouette remains unmistakably crisp.
        let sameToneAsSquare = (pieceSide == .white && isLightSquare) || (pieceSide == .black && !isLightSquare)
        let outlineWidth: Double = sameToneAsSquare ? (isDarkMode ? 3.2 : 3.0) : 2.0

        return PieceContrastSpec(
            fill: fill,
            outerOutline: inverseOfSquare,
            innerDetailStroke: inverseOfPiece,
            outerLineWidth: outlineWidth
        )
    }
}

public enum ClassicStauntonVectors {
    /// Clean normalized 0...100 vector silhouettes and carved detail lines for all 6 chess pieces.
    public static func glyph(for type: ChessPieceType) -> VectorPieceGlyph {
        switch type {
        case .king:
            return VectorPieceGlyph(
                silhouettePath: "M 47 8 L 53 8 L 53 16 L 61 16 L 61 22 L 53 22 L 53 30 L 66 36 L 73 48 L 68 72 L 76 80 L 76 88 L 24 88 L 24 80 L 32 72 L 27 48 L 34 36 L 47 30 L 47 22 L 39 22 L 39 16 L 47 16 Z",
                detailPaths: [
                    "M 32 48 L 68 48",
                    "M 33 72 L 67 72",
                    "M 27 82 L 73 82",
                    "M 50 32 L 50 70"
                ]
            )
        case .queen:
            return VectorPieceGlyph(
                silhouettePath: "M 18 30 L 32 52 L 36 22 L 50 48 L 64 22 L 68 52 L 82 30 L 72 72 L 77 80 L 77 88 L 23 88 L 23 80 L 28 72 Z",
                detailPaths: [
                    "M 30 66 L 70 66",
                    "M 28 74 L 72 74",
                    "M 26 82 L 74 82"
                ]
            )
        case .rook:
            return VectorPieceGlyph(
                silhouettePath: "M 26 18 L 38 18 L 38 28 L 44 28 L 44 18 L 56 18 L 56 28 L 62 28 L 62 18 L 74 18 L 74 38 L 66 44 L 68 72 L 76 80 L 76 88 L 24 88 L 24 80 L 32 72 L 34 44 L 26 38 Z",
                detailPaths: [
                    "M 32 40 L 68 40",
                    "M 34 72 L 66 72",
                    "M 27 82 L 73 82"
                ]
            )
        case .bishop:
            return VectorPieceGlyph(
                silhouettePath: "M 50 12 L 56 20 L 50 26 L 65 40 L 67 58 L 62 72 L 74 80 L 74 88 L 26 88 L 26 80 L 38 72 L 33 58 L 35 40 L 50 26 L 44 20 Z",
                detailPaths: [
                    "M 42 42 L 58 58",
                    "M 36 68 L 64 68",
                    "M 29 82 L 71 82"
                ]
            )
        case .knight:
            return VectorPieceGlyph(
                silhouettePath: "M 36 22 L 46 14 L 54 22 L 70 30 L 76 46 L 68 56 L 56 50 L 66 72 L 76 80 L 76 88 L 24 88 L 24 80 L 34 70 L 30 48 L 24 38 L 34 32 Z",
                detailPaths: [
                    "M 40 34 L 46 34",
                    "M 36 72 L 66 72",
                    "M 27 82 L 73 82"
                ]
            )
        case .pawn:
            return VectorPieceGlyph(
                silhouettePath: "M 50 22 C 60 22 64 30 64 38 C 64 46 58 50 56 52 L 66 74 L 74 80 L 74 88 L 26 88 L 26 80 L 34 74 L 44 52 C 42 50 36 46 36 38 C 36 30 40 22 50 22 Z",
                detailPaths: [
                    "M 38 74 L 62 74",
                    "M 29 82 L 71 82"
                ]
            )
        }
    }
}
