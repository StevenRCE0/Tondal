#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation

// Renders the Tondal DMG Finder background at 1x (660x440) and 2x (1320x880),
// then combines both into a multi-resolution Retina TIFF via `tiffutil`.
//
// Finder layout geometry (synchronized with scripts/package-dmg.sh):
//   Window bounds:          660 x 440 pt (titlebar ~28-32pt, content ~408-412pt)
//   Header band:            y = 0..62 pt
//   Drop frames (184x184):  left  x = 96..280,  y = 112..296 (center x = 188)
//                           right x = 380..564, y = 112..296 (center x = 472)
//   Icon center positions:  Tondal.app   -> {188, 188} (icon size 128pt)
//                           Applications -> {472, 188} (icon size 128pt)
//   Arrow center:           {330, 188}

enum Layout {
    static let width: CGFloat = 660
    static let height: CGFloat = 440
    static let headerHeight: CGFloat = 62
    static let boxSize: CGFloat = 184
    static let boxY: CGFloat = 112
    static let leftBoxX: CGFloat = 96
    static let rightBoxX: CGFloat = 380
    static let iconCenterY: CGFloat = 188
    static let hintY: CGFloat = 342
}

func drawArtwork(in ctx: CGContext) {
    ctx.saveGState()
    ctx.translateBy(x: 0, y: Layout.height)
    ctx.scaleBy(x: 1, y: -1)

    // 1. Crisp pure-white editorial canvas (--bg-app: #ffffff)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: Layout.width, height: Layout.height))

    // 2. Subtle architectural column & row rails aligned with the square tiles
    ctx.setStrokeColor(NSColor(white: 0.0, alpha: 0.045).cgColor)
    ctx.setLineWidth(1.0)
    for gx in [
        Layout.leftBoxX,
        Layout.leftBoxX + Layout.boxSize,
        Layout.rightBoxX,
        Layout.rightBoxX + Layout.boxSize,
    ] {
        ctx.move(to: CGPoint(x: gx + 0.5, y: Layout.headerHeight))
        ctx.addLine(to: CGPoint(x: gx + 0.5, y: Layout.height))
        ctx.strokePath()
    }
    for gy in [Layout.boxY, Layout.boxY + Layout.boxSize] {
        ctx.move(to: CGPoint(x: 0, y: gy + 0.5))
        ctx.addLine(to: CGPoint(x: Layout.width, y: gy + 0.5))
        ctx.strokePath()
    }

    // 3. Top editorial header band & 1px hairline divider (--divider: rgba(0,0,0,0.10))
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: Layout.width, height: Layout.headerHeight))

    ctx.setFillColor(NSColor(white: 0.0, alpha: 0.10).cgColor)
    ctx.fill(CGRect(x: 0, y: Layout.headerHeight, width: Layout.width, height: 1.0))

    // 4. Two 1:1 architectural square drop frames (--outline: rgba(0,0,0,0.14))
    let frameRects = [
        CGRect(x: Layout.leftBoxX, y: Layout.boxY, width: Layout.boxSize, height: Layout.boxSize),
        CGRect(x: Layout.rightBoxX, y: Layout.boxY, width: Layout.boxSize, height: Layout.boxSize),
    ]
    let navyAccent = NSColor(srgbRed: 0.055, green: 0.183, blue: 0.318, alpha: 1.0) // #0e2f51

    for rect in frameRects {
        ctx.setFillColor(NSColor(srgbRed: 0.990, green: 0.991, blue: 0.994, alpha: 1.0).cgColor)
        ctx.fill(rect)

        let insetRect = rect.insetBy(dx: 0.5, dy: 0.5)
        ctx.setStrokeColor(NSColor(white: 0.0, alpha: 0.14).cgColor)
        ctx.setLineWidth(1.0)
        ctx.stroke(insetRect)

        // Subtle corner registration ticks in Tondal deep navy-indigo
        let tick: CGFloat = 6.0
        ctx.setStrokeColor(navyAccent.withAlphaComponent(0.38).cgColor)
        ctx.setLineWidth(1.25)

        ctx.move(to: CGPoint(x: insetRect.minX, y: insetRect.minY + tick))
        ctx.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.minY))
        ctx.addLine(to: CGPoint(x: insetRect.minX + tick, y: insetRect.minY))

        ctx.move(to: CGPoint(x: insetRect.maxX - tick, y: insetRect.minY))
        ctx.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY))
        ctx.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.minY + tick))

        ctx.move(to: CGPoint(x: insetRect.minX, y: insetRect.maxY - tick))
        ctx.addLine(to: CGPoint(x: insetRect.minX, y: insetRect.maxY))
        ctx.addLine(to: CGPoint(x: insetRect.minX + tick, y: insetRect.maxY))

        ctx.move(to: CGPoint(x: insetRect.maxX - tick, y: insetRect.maxY))
        ctx.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY))
        ctx.addLine(to: CGPoint(x: insetRect.maxX, y: insetRect.maxY - tick))

        ctx.strokePath()
    }

    // 5. Minimalist directional arrow centered between the two square frames
    let arrowCenterX: CGFloat = (Layout.leftBoxX + Layout.boxSize + Layout.rightBoxX) / 2.0
    let shaftHalf: CGFloat = 18
    let headSize: CGFloat = 6.5

    ctx.setStrokeColor(navyAccent.withAlphaComponent(0.72).cgColor)
    ctx.setLineWidth(1.5)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    ctx.move(to: CGPoint(x: arrowCenterX - shaftHalf, y: Layout.iconCenterY))
    ctx.addLine(to: CGPoint(x: arrowCenterX + shaftHalf, y: Layout.iconCenterY))
    ctx.move(to: CGPoint(x: arrowCenterX + shaftHalf - headSize, y: Layout.iconCenterY - headSize))
    ctx.addLine(to: CGPoint(x: arrowCenterX + shaftHalf, y: Layout.iconCenterY))
    ctx.addLine(to: CGPoint(x: arrowCenterX + shaftHalf - headSize, y: Layout.iconCenterY + headSize))
    ctx.strokePath()

    // 6. Typography (New York serif wordmark + SF Pro Text metadata/instruction)
    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    let baseSerif = NSFont.systemFont(ofSize: 25, weight: .semibold)
    let serifDesc = baseSerif.fontDescriptor.withDesign(.serif) ?? baseSerif.fontDescriptor
    let titleFont = NSFont(descriptor: serifDesc, size: 25)
        ?? NSFont(name: "NewYork-Semibold", size: 25)
        ?? baseSerif

    let primaryInk = NSColor(srgbRed: 0.114, green: 0.114, blue: 0.122, alpha: 1.0) // #1d1d1f
    let secondaryInk = NSColor(srgbRed: 0.431, green: 0.431, blue: 0.451, alpha: 1.0) // #6e6e73
    let tertiaryInk = NSColor(srgbRed: 0.557, green: 0.557, blue: 0.576, alpha: 1.0) // #8e8e93

    let titleStr = NSAttributedString(
        string: "Tondal",
        attributes: [
            .font: titleFont,
            .foregroundColor: primaryInk,
            .kern: -0.45,
        ]
    )
    let titleSize = titleStr.size()
    titleStr.draw(at: NSPoint(x: 28, y: (Layout.headerHeight - titleSize.height) / 2.0))

    let metaFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
    let metaStr = NSAttributedString(
        string: "macOS 15+",
        attributes: [
            .font: metaFont,
            .foregroundColor: tertiaryInk,
        ]
    )
    let metaSize = metaStr.size()
    metaStr.draw(
        at: NSPoint(
            x: Layout.width - 28 - metaSize.width,
            y: (Layout.headerHeight - metaSize.height) / 2.0 + 1
        )
    )

    let hintRegular = NSFont.systemFont(ofSize: 12.5, weight: .regular)
    let hintMedium = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    let hint = NSMutableAttributedString(
        string: "Drag ",
        attributes: [.font: hintRegular, .foregroundColor: secondaryInk]
    )
    hint.append(NSAttributedString(string: "Tondal", attributes: [.font: hintMedium, .foregroundColor: primaryInk]))
    hint.append(NSAttributedString(string: " to ", attributes: [.font: hintRegular, .foregroundColor: secondaryInk]))
    hint.append(NSAttributedString(string: "Applications", attributes: [.font: hintMedium, .foregroundColor: primaryInk]))
    hint.append(NSAttributedString(string: " to install", attributes: [.font: hintRegular, .foregroundColor: secondaryInk]))
    let hintSize = hint.size()
    hint.draw(at: NSPoint(x: (Layout.width - hintSize.width) / 2.0, y: Layout.hintY))

    NSGraphicsContext.restoreGraphicsState()
    ctx.restoreGState()
}

func renderPNG(scale: Int, to url: URL) throws {
    let pixelsWide = Int(Layout.width) * scale
    let pixelsHigh = Int(Layout.height) * scale
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelsWide,
        pixelsHigh: pixelsHigh,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Failed to create NSBitmapImageRep")
    }
    rep.size = NSSize(width: Layout.width, height: Layout.height)

    NSGraphicsContext.saveGraphicsState()
    guard let gctx = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("Failed to create NSGraphicsContext")
    }
    NSGraphicsContext.current = gctx
    drawArtwork(in: gctx.cgContext)
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to encode PNG")
    }
    try pngData.write(to: url)
}

let args = CommandLine.arguments
let outputDir: URL
if args.count > 1 {
    outputDir = URL(fileURLWithPath: args[1], isDirectory: true)
} else {
    let scriptURL = URL(fileURLWithPath: #filePath)
    outputDir = scriptURL.deletingLastPathComponent()
}

let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("tondal-dmg-bg-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

let png1x = tempDir.appendingPathComponent("background.png")
let png2x = tempDir.appendingPathComponent("background@2x.png")
try renderPNG(scale: 1, to: png1x)
try renderPNG(scale: 2, to: png2x)

let tiffOut = outputDir.appendingPathComponent("background.tiff")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
process.arguments = ["-cathidpicheck", png1x.path, png2x.path, "-out", tiffOut.path]
try process.run()
process.waitUntilExit()

if process.terminationStatus != 0 {
    fputs("tiffutil failed with status \(process.terminationStatus)\n", stderr)
    exit(process.terminationStatus)
}

print("Generated \(tiffOut.path)")
