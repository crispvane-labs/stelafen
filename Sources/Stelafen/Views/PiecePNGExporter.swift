import AppKit
import CoreGraphics
import StelafenCore
import SwiftUI

public enum PiecePNGExporter {
    /// Renders a crisp 256x256 pure monochrome PNG image (zero EXIF metadata) for a piece glyph.
    public static func renderPNGData(for glyph: VectorPieceGlyph, size: Int = 256) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: size,
            pixelsHigh: size,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.current = ctx
        let cg = ctx.cgContext

        let s = CGFloat(size)
        cg.translateBy(x: 0, y: s)
        cg.scaleBy(x: 1, y: -1)
        cg.setAllowsAntialiasing(true)
        cg.setShouldAntialias(true)

        let inset = s * 0.08
        let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
        let scale = max(1.0, s / 64.0)

        let rawSilhouette = SVGPathConverter.makePath(from: glyph.silhouettePath, in: CGRect(x: 0, y: 0, width: 100, height: 100))
        let bounds = rawSilhouette.boundingRect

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

        let silhouetteCG = rawSilhouette.applying(transform).cgPath

        // Outer black inverse outline
        cg.addPath(silhouetteCG)
        cg.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        cg.setLineWidth(3.5 * scale)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.strokePath()

        // Pure white piece fill
        cg.addPath(silhouetteCG)
        cg.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        cg.fillPath()

        // Carved black detail strokes
        for detail in glyph.detailPaths {
            let rawDetail = SVGPathConverter.makePath(from: detail, in: CGRect(x: 0, y: 0, width: 100, height: 100))
            let detailCG = rawDetail.applying(transform).cgPath
            cg.addPath(detailCG)
            cg.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            cg.setLineWidth(1.5 * scale)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            cg.strokePath()
        }

        return rep.representation(using: .png, properties: [:])
    }

    public static func renderAllPNGs(for set: HistoricalPieceSet) -> [ChessPieceType: Data] {
        var result: [ChessPieceType: Data] = [:]
        for type in ChessPieceType.allCases {
            if let png = renderPNGData(for: set.glyph(for: type)) {
                result[type] = png
            }
        }
        return result
    }
}
