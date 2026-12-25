#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

func renderIconPNGData(size: Int) throws -> Data {
    let s = CGFloat(size)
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
        throw NSError(domain: "IconGen", code: 1)
    }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "IconGen", code: 2)
    }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    // Flip to top-left origin for crisp vector coordinates
    cg.translateBy(x: 0, y: s)
    cg.scaleBy(x: 1, y: -1)
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    let inset = s * 0.06
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225

    // Clip to macOS rounded-square squircle
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    cg.saveGState()
    cg.addPath(cardPath)
    cg.clip()

    // 2x2 Pure Monochrome Chessboard Background (#FFFFFF & #000000)
    let halfW = cardRect.width / 2.0
    let halfH = cardRect.height / 2.0
    let ox = cardRect.minX
    let oy = cardRect.minY

    cg.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    cg.fill(CGRect(x: ox, y: oy, width: halfW, height: halfH))
    cg.fill(CGRect(x: ox + halfW, y: oy + halfH, width: halfW, height: halfH))

    cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    cg.fill(CGRect(x: ox + halfW, y: oy, width: halfW, height: halfH))
    cg.fill(CGRect(x: ox, y: oy + halfH, width: halfW, height: halfH))

    // Center Sculpted Stelafen King Silhouette (normalized 0...100 mapped inside card)
    let pieceBox = cardRect.insetBy(dx: cardRect.width * 0.14, dy: cardRect.height * 0.10)
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: pieceBox.minX + (x / 100.0) * pieceBox.width,
                y: pieceBox.minY + (y / 100.0) * pieceBox.height)
    }

    let king = CGMutablePath()
    king.move(to: pt(46, 8))
    king.addLine(to: pt(54, 8))
    king.addLine(to: pt(54, 17))
    king.addLine(to: pt(63, 17))
    king.addLine(to: pt(63, 24))
    king.addLine(to: pt(54, 24))
    king.addLine(to: pt(54, 32))
    king.addLine(to: pt(69, 38))
    king.addLine(to: pt(76, 51))
    king.addLine(to: pt(69, 73))
    king.addLine(to: pt(78, 81))
    king.addLine(to: pt(78, 90))
    king.addLine(to: pt(22, 90))
    king.addLine(to: pt(22, 81))
    king.addLine(to: pt(31, 73))
    king.addLine(to: pt(24, 51))
    king.addLine(to: pt(31, 38))
    king.addLine(to: pt(46, 32))
    king.addLine(to: pt(46, 24))
    king.addLine(to: pt(37, 24))
    king.addLine(to: pt(37, 17))
    king.addLine(to: pt(46, 17))
    king.closeSubpath()

    // Outer white halo so the black king pops sharply against black squares
    cg.addPath(king)
    cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    cg.setLineWidth(s * 0.052)
    cg.setLineJoin(.round)
    cg.setLineCap(.round)
    cg.strokePath()

    // Inner black edge so the halo pops sharply against white squares
    cg.addPath(king)
    cg.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    cg.setLineWidth(s * 0.022)
    cg.setLineJoin(.round)
    cg.strokePath()

    // Solid black carved King fill
    cg.addPath(king)
    cg.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    cg.fillPath()

    // Crisp white carved inner stela lines
    let details = CGMutablePath()
    details.move(to: pt(32, 51)); details.addLine(to: pt(68, 51))
    details.move(to: pt(33, 73)); details.addLine(to: pt(67, 73))
    details.move(to: pt(27, 83)); details.addLine(to: pt(73, 83))
    details.move(to: pt(50, 35)); details.addLine(to: pt(50, 71))

    cg.addPath(details)
    cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    cg.setLineWidth(max(1.0, s * 0.018))
    cg.setLineCap(.round)
    cg.strokePath()

    cg.restoreGState()

    // Crisp monochrome outer border around the rounded squircle
    cg.addPath(cardPath)
    cg.setStrokeColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    cg.setLineWidth(max(1.5, s * 0.024))
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    return pngData
}

func appendUInt32BE(_ value: UInt32, to data: inout Data) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: generate_app_icon.swift <output_icns_path>\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: args[1])

// Standard macOS PNG-backed ICNS OSType chunks covering 16px through 1024px Retina
let chunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),   // 16x16@2x
    ("icp6", 64),
    ("ic12", 64),   // 32x32@2x
    ("ic07", 128),
    ("ic13", 256),  // 128x128@2x
    ("ic08", 256),
    ("ic14", 512),  // 256x256@2x
    ("ic09", 512),
    ("ic10", 1024)  // 512x512@2x
]

var body = Data()
var cache: [Int: Data] = [:]

for (osType, px) in chunks {
    let png = try cache[px] ?? renderIconPNGData(size: px)
    cache[px] = png
    body.append(Data(osType.utf8))
    appendUInt32BE(UInt32(8 + png.count), to: &body)
    body.append(png)
}

var icns = Data("icns".utf8)
appendUInt32BE(UInt32(8 + body.count), to: &icns)
icns.append(body)

try icns.write(to: outputURL, options: .atomic)
print("Wrote valid multi-resolution macOS AppIcon.icns (\(icns.count) bytes) to \(outputURL.path)")
