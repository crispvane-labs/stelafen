import StelafenCore
import SwiftUI

public enum SVGPathConverter {
    /// Parses a safe subset of SVG path commands (`M/m`, `L/l`, `H/h`, `V/v`, `C/c`, `Q/q`, `Z/z`)
    /// in normalized `0...100` coordinates into a scaled SwiftUI `Path`.
    public static func makePath(from svg: String, in rect: CGRect) -> Path {
        var path = Path()
        let tokens = tokenize(svg)
        guard !tokens.isEmpty else { return path }

        let scaleX = rect.width / 100.0
        let scaleY = rect.height / 100.0
        let originX = rect.minX
        let originY = rect.minY

        func pt(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: originX + x * scaleX, y: originY + y * scaleY)
        }

        var idx = 0
        var currentX = 0.0
        var currentY = 0.0
        var startX = 0.0
        var startY = 0.0
        var command: Character = "M"

        func nextDouble() -> Double? {
            guard idx < tokens.count, let val = Double(tokens[idx]) else { return nil }
            idx += 1
            return val
        }

        while idx < tokens.count {
            let token = tokens[idx]
            if token.count == 1, let ch = token.first, ch.isLetter {
                command = ch
                idx += 1
                if command == "Z" || command == "z" {
                    path.closeSubpath()
                    currentX = startX
                    currentY = startY
                }
                continue
            }

            switch command {
            case "M", "m":
                guard let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let nx = (command == "m") ? currentX + x : x
                let ny = (command == "m") ? currentY + y : y
                path.move(to: pt(nx, ny))
                currentX = nx
                currentY = ny
                startX = nx
                startY = ny
                command = (command == "m") ? "l" : "L"

            case "L", "l":
                guard let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let nx = (command == "l") ? currentX + x : x
                let ny = (command == "l") ? currentY + y : y
                path.addLine(to: pt(nx, ny))
                currentX = nx
                currentY = ny

            case "H", "h":
                guard let x = nextDouble() else { idx += 1; continue }
                let nx = (command == "h") ? currentX + x : x
                path.addLine(to: pt(nx, currentY))
                currentX = nx

            case "V", "v":
                guard let y = nextDouble() else { idx += 1; continue }
                let ny = (command == "v") ? currentY + y : y
                path.addLine(to: pt(currentX, ny))
                currentY = ny

            case "C", "c":
                guard let x1 = nextDouble(), let y1 = nextDouble(),
                      let x2 = nextDouble(), let y2 = nextDouble(),
                      let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let isRel = (command == "c")
                let c1 = pt(isRel ? currentX + x1 : x1, isRel ? currentY + y1 : y1)
                let c2 = pt(isRel ? currentX + x2 : x2, isRel ? currentY + y2 : y2)
                let nx = isRel ? currentX + x : x
                let ny = isRel ? currentY + y : y
                path.addCurve(to: pt(nx, ny), control1: c1, control2: c2)
                currentX = nx
                currentY = ny

            case "Q", "q":
                guard let x1 = nextDouble(), let y1 = nextDouble(),
                      let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let isRel = (command == "q")
                let c = pt(isRel ? currentX + x1 : x1, isRel ? currentY + y1 : y1)
                let nx = isRel ? currentX + x : x
                let ny = isRel ? currentY + y : y
                path.addQuadCurve(to: pt(nx, ny), control: c)
                currentX = nx
                currentY = ny

            default:
                idx += 1
            }
        }

        return path
    }

    private static func tokenize(_ svg: String) -> [String] {
        var tokens: [String] = []
        var buffer = ""

        func flush() {
            if !buffer.isEmpty {
                tokens.append(buffer)
                buffer = ""
            }
        }

        for ch in svg {
            if ch.isLetter {
                flush()
                tokens.append(String(ch))
            } else if ch == "," || ch.isWhitespace {
                flush()
            } else if ch == "-" && !buffer.isEmpty && !buffer.hasSuffix("e") && !buffer.hasSuffix("E") {
                flush()
                buffer.append(ch)
            } else {
                buffer.append(ch)
            }
        }
        flush()
        return tokens
    }
}

public struct PieceGlyphView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let piece: ChessPiece
    public let glyph: VectorPieceGlyph
    public let isLightSquare: Bool

    public init(piece: ChessPiece, glyph: VectorPieceGlyph, isLightSquare: Bool) {
        self.piece = piece
        self.glyph = glyph
        self.isLightSquare = isLightSquare
    }

    public var body: some View {
        let spec = PieceContrastSpec.resolve(
            pieceSide: piece.side,
            isLightSquare: isLightSquare,
            isDarkMode: colorScheme == .dark
        )
        let fillColor: Color = spec.fill == .pureBlack ? .black : .white
        let outerColor: Color = spec.outerOutline == .pureBlack ? .black : .white
        let detailColor: Color = spec.innerDetailStroke == .pureBlack ? .black : .white

        Canvas { context, size in
            let inset = min(size.width, size.height) * 0.08
            let rect = CGRect(
                x: inset,
                y: inset,
                width: size.width - inset * 2,
                height: size.height - inset * 2
            )
            let scale = max(0.6, min(size.width, size.height) / 64.0)

            let silhouette = SVGPathConverter.makePath(from: glyph.silhouettePath, in: rect)

            // 1. Bold inverse outline stroke
            context.stroke(
                silhouette,
                with: .color(outerColor),
                style: StrokeStyle(
                    lineWidth: spec.outerLineWidth * scale * 1.4,
                    lineCap: .round,
                    lineJoin: .round
                )
            )

            // 2. Monochrome piece fill
            context.fill(silhouette, with: .color(fillColor))

            // 3. Crisp inner carved details
            for detail in glyph.detailPaths {
                let detailPath = SVGPathConverter.makePath(from: detail, in: rect)
                context.stroke(
                    detailPath,
                    with: .color(detailColor),
                    style: StrokeStyle(
                        lineWidth: 1.5 * scale,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )
            }
        }
        .allowsHitTesting(false)
    }
}
