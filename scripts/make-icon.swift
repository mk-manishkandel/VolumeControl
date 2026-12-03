// Draws the VolumeControl app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift
//
// Original artwork drawn with Core Graphics (SF Symbols may not be used in app icons):
// a display with a speaker and sound waves, on a blue Liquid Glass-style tile that
// follows the macOS icon grid (824-point tile on a 1024-point canvas).
import AppKit
import Foundation

let canvas: CGFloat = 1024
let tileInset: CGFloat = 100
let tileCorner: CGFloat = 185

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

func drawIcon(in ctx: CGContext) {
    // Core Graphics puts the origin at the bottom left; flip so y grows downward.
    ctx.translateBy(x: 0, y: canvas)
    ctx.scaleBy(x: 1, y: -1)

    let tile = CGRect(x: tileInset, y: tileInset, width: canvas - 2 * tileInset, height: canvas - 2 * tileInset)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: tileCorner, cornerHeight: tileCorner, transform: nil)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Soft shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: color(0x000000, 0.35))
    ctx.addPath(tilePath)
    ctx.setFillColor(color(0x3A4FD8))
    ctx.fillPath()
    ctx.restoreGState()

    // Tile: deep blue to indigo.
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    let background = CGGradient(colorsSpace: space, colors: [color(0x5B8CFF), color(0x3A4FD8), color(0x2A2A8C)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(background, start: CGPoint(x: 0, y: tile.minY), end: CGPoint(x: 0, y: tile.maxY), options: [])

    // Glass light: a bright sheen across the top, fading out.
    let sheen = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.38), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: 380, y: 140), startRadius: 0,
                           endCenter: CGPoint(x: 380, y: 140), endRadius: 560, options: [])
    ctx.restoreGState()

    // Glass edge: a thin light rim.
    ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 3, dy: 3), cornerWidth: tileCorner - 3, cornerHeight: tileCorner - 3, transform: nil))
    ctx.setStrokeColor(color(0xFFFFFF, 0.45))
    ctx.setLineWidth(6)
    ctx.strokePath()

    drawDisplay(in: ctx)
}

/// A frosted display with a stand, holding a speaker and two sound waves.
func drawDisplay(in ctx: CGContext) {
    let screen = CGRect(x: 232, y: 292, width: 560, height: 360)
    let screenPath = CGPath(roundedRect: screen, cornerWidth: 56, cornerHeight: 56, transform: nil)

    // Frosted glass panel with a soft shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: color(0x10124A, 0.45))
    ctx.addPath(screenPath)
    ctx.setFillColor(color(0xFFFFFF, 0.22))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.addPath(screenPath)
    ctx.setStrokeColor(color(0xFFFFFF, 0.95))
    ctx.setLineWidth(26)
    ctx.strokePath()

    // Stand: neck and base.
    ctx.setFillColor(color(0xFFFFFF, 0.95))
    ctx.fill(CGRect(x: 482, y: 652, width: 60, height: 58))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 392, y: 704, width: 240, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil))
    ctx.fillPath()

    // Speaker: a box and a cone.
    let speaker = CGMutablePath()
    speaker.addRoundedRect(in: CGRect(x: 352, y: 432, width: 62, height: 80), cornerWidth: 12, cornerHeight: 12)
    speaker.move(to: CGPoint(x: 404, y: 436))
    speaker.addLine(to: CGPoint(x: 486, y: 372))
    speaker.addQuadCurve(to: CGPoint(x: 506, y: 384), control: CGPoint(x: 506, y: 364))
    speaker.addLine(to: CGPoint(x: 506, y: 560))
    speaker.addQuadCurve(to: CGPoint(x: 486, y: 572), control: CGPoint(x: 506, y: 580))
    speaker.addLine(to: CGPoint(x: 404, y: 508))
    speaker.closeSubpath()
    ctx.addPath(speaker)
    ctx.setFillColor(color(0xFFFFFF))
    ctx.fillPath()

    // Two sound waves.
    ctx.setLineCap(.round)
    ctx.setLineWidth(26)
    for (radius, alpha) in [(70.0, 1.0), (132.0, 0.75)] as [(CGFloat, CGFloat)] {
        ctx.setStrokeColor(color(0xFFFFFF, alpha))
        ctx.addArc(center: CGPoint(x: 516, y: 472), radius: radius, startAngle: -.pi / 3.6, endAngle: .pi / 3.6, clockwise: false)
        ctx.strokePath()
    }
}

func renderPNG(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    let ctx = context.cgContext
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawIcon(in: ctx)
    context.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    try renderPNG(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
    try renderPNG(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let preview = root.appendingPathComponent("Resources/AppIcon-preview.png")
try renderPNG(pixels: 1024).write(to: preview)

let icns = root.appendingPathComponent("Resources/AppIcon.icns")
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write("iconutil failed with status \(iconutil.terminationStatus)\n".data(using: .utf8)!)
    exit(1)
}
print("Wrote \(icns.path)")
print("Wrote \(preview.path)")
