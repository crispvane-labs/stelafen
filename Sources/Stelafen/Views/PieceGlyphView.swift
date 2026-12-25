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

            case "S", "s":
                guard let x2 = nextDouble(), let y2 = nextDouble(),
                      let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let isRel = (command == "s")
                let c1 = pt(currentX, currentY)
                let c2 = pt(isRel ? currentX + x2 : x2, isRel ? currentY + y2 : y2)
                let nx = isRel ? currentX + x : x
                let ny = isRel ? currentY + y : y
                path.addCurve(to: pt(nx, ny), control1: c1, control2: c2)
                currentX = nx
                currentY = ny

            case "T", "t":
                guard let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let nx = (command == "t") ? currentX + x : x
                let ny = (command == "t") ? currentY + y : y
                path.addLine(to: pt(nx, ny))
                currentX = nx
                currentY = ny

            case "A", "a":
                guard let rx = nextDouble(), let ry = nextDouble(),
                      let _ = nextDouble(), let _ = nextDouble(), let sweep = nextDouble(),
                      let x = nextDouble(), let y = nextDouble() else { idx += 1; continue }
                let nx = (command == "a") ? currentX + x : x
                let ny = (command == "a") ? currentY + y : y
                // Approximate elliptical arc smoothly with a quadratic curve peaking perpendicular to chord
                let midX = (currentX + nx) / 2.0
                let midY = (currentY + ny) / 2.0
                let dx = nx - currentX
                let dy = ny - currentY
                let chord = max(0.001, hypot(dx, dy))
                let bulge = min(max(abs(rx), abs(ry)), chord * 0.6) * (sweep >= 0.5 ? 1.0 : -1.0)
                let ctrlX = midX - (dy / chord) * bulge * 0.5
                let ctrlY = midY + (dx / chord) * bulge * 0.5
                path.addQuadCurve(to: pt(nx, ny), control: pt(ctrlX, ctrlY))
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

public enum PieceHighlightTint: Equatable, Sendable {
    case none
    case bestMoveRed
    case opponentBlue
}

public struct PieceGlyphView: View {
    @Environment(\.colorScheme) private var colorScheme

    public let piece: ChessPiece
    public let glyph: VectorPieceGlyph
    public let isLightSquare: Bool
    public let highlightTint: PieceHighlightTint

    public init(
        piece: ChessPiece,
        glyph: VectorPieceGlyph,
        isLightSquare: Bool,
        highlightTint: PieceHighlightTint = .none
    ) {
        self.piece = piece
        self.glyph = glyph
        self.isLightSquare = isLightSquare
        self.highlightTint = highlightTint
    }

    public var body: some View {
        let isDarkMode = colorScheme == .dark
        let spec = PieceContrastSpec.resolve(
            pieceSide: piece.side,
            isLightSquare: isLightSquare,
            isDarkMode: isDarkMode
        )
        let monochromeFill: Color = spec.fill == .pureBlack ? .black : .white
        let contrastingRed: Color = isDarkMode
            ? Color(red: 1.0, green: 0.24, blue: 0.20)
            : Color(red: 0.86, green: 0.12, blue: 0.12)
        let contrastingBlue: Color = isDarkMode
            ? Color(red: 0.22, green: 0.56, blue: 1.0)
            : Color(red: 0.0, green: 0.38, blue: 0.90)
        let fillColor: Color = {
            switch highlightTint {
            case .none: return monochromeFill
            case .bestMoveRed: return contrastingRed
            case .opponentBlue: return contrastingBlue
            }
        }()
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

            let rawSilhouette = SVGPathConverter.makePath(from: glyph.silhouettePath, in: CGRect(x: 0, y: 0, width: 100, height: 100))
            let bounds = rawSilhouette.boundingRect

            // Auto-normalize any coordinate range cleanly into the target square rect
            let transform: CGAffineTransform
            if bounds.width > 1 && bounds.height > 1 && (bounds.minX < 0 || bounds.minY < 0 || bounds.maxX > 105 || bounds.maxY > 105) {
                let fitScale = min(rect.width / bounds.width, rect.height / bounds.height)
                let offsetX = rect.midX - bounds.midX * fitScale
                let offsetY = rect.midY - bounds.midY * fitScale
                transform = CGAffineTransform(translationX: offsetX, y: offsetY).scaledBy(x: fitScale, y: fitScale)
            } else {
                transform = CGAffineTransform(translationX: rect.minX, y: rect.minY)
                    .scaledBy(x: rect.width / 100.0, y: rect.height / 100.0)
            }

            let silhouette = rawSilhouette.applying(transform)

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
                let rawDetail = SVGPathConverter.makePath(from: detail, in: CGRect(x: 0, y: 0, width: 100, height: 100))
                let detailPath = rawDetail.applying(transform)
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
