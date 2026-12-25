#!/usr/bin/env swift
// Renders the macOS release DMG background (Resources/DMGBackground.tiff) at
// 1x (660x400, 72 DPI) and 2x (1320x800, 144 DPI) in Spinnet's minimalist
// Soft Pearl Mist style, then packs both resolutions with tiffutil.
//
//   swift script/render_dmg_background.swift [OUTPUT_TIFF]
//
// Matches script/dmg_settings.py: window 660x400, icon_size 128, icons at
// (186, 192) and (474, 192), glass arrow centered at (330, 192).
import Accelerate
import AppKit
import CoreGraphics
import Foundation

let width = 660
let height = 400
let arrowCenter = CGPoint(x: 330, y: 192)

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let repoRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputURL: URL = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
    : repoRoot.appendingPathComponent("Resources/DMGBackground.tiff")

// MARK: - Drawing Primitives

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(srgbRed: r / 255.0, green: g / 255.0, blue: b / 255.0, alpha: a)
}

func hexColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func nsColor(_ hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

func drawLinearGradient(
    _ ctx: CGContext,
    colors: [CGColor],
    locations: [CGFloat],
    start: CGPoint,
    end: CGPoint
) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations)!
    ctx.drawLinearGradient(
        grad,
        start: start,
        end: end,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
}

func drawRadialGradient(
    _ ctx: CGContext,
    colors: [CGColor],
    locations: [CGFloat],
    center: CGPoint,
    startRadius: CGFloat,
    endRadius: CGFloat
) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let grad = CGGradient(colorsSpace: cs, colors: colors as CFArray, locations: locations)!
    ctx.drawRadialGradient(
        grad,
        startCenter: center,
        startRadius: startRadius,
        endCenter: center,
        endRadius: endRadius,
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
}

/// Exact StatusItem.svg mark (Resources/IconDesign/StatusItem.svg, viewBox -24 -24 432 432).
func drawStatusItemMark(_ ctx: CGContext, in rect: CGRect, fill: CGColor) {
    ctx.saveGState()
    let s = min(rect.width, rect.height) / 432.0
    ctx.translateBy(x: rect.minX + 24 * s, y: rect.minY + 24 * s)
    ctx.scaleBy(x: s, y: s)
    ctx.setFillColor(fill)

    let p1 = CGMutablePath()
    p1.move(to: CGPoint(x: 102, y: 51))
    p1.addCurve(to: CGPoint(x: 90, y: 49), control1: CGPoint(x: 99, y: 46), control2: CGPoint(x: 94, y: 46))
    p1.addCurve(to: CGPoint(x: 12, y: 194), control1: CGPoint(x: 41, y: 82), control2: CGPoint(x: 12, y: 135))
    p1.addCurve(to: CGPoint(x: 168, y: 374), control1: CGPoint(x: 12, y: 285), control2: CGPoint(x: 78, y: 362))
    p1.addCurve(to: CGPoint(x: 184, y: 362), control1: CGPoint(x: 177, y: 376), control2: CGPoint(x: 184, y: 371))
    p1.addLine(to: CGPoint(x: 184, y: 313))
    p1.addCurve(to: CGPoint(x: 174, y: 301), control1: CGPoint(x: 184, y: 306), control2: CGPoint(x: 180, y: 302))
    p1.addCurve(to: CGPoint(x: 82, y: 194), control1: CGPoint(x: 121, y: 292), control2: CGPoint(x: 82, y: 247))
    p1.addCurve(to: CGPoint(x: 127, y: 106), control1: CGPoint(x: 82, y: 158), control2: CGPoint(x: 99, y: 126))
    p1.addCurve(to: CGPoint(x: 130, y: 91), control1: CGPoint(x: 132, y: 102), control2: CGPoint(x: 133, y: 97))
    p1.closeSubpath()
    ctx.addPath(p1)
    ctx.fillPath()

    let p2 = CGMutablePath()
    p2.move(to: CGPoint(x: 282, y: 51))
    p2.addCurve(to: CGPoint(x: 294, y: 49), control1: CGPoint(x: 285, y: 46), control2: CGPoint(x: 290, y: 46))
    p2.addCurve(to: CGPoint(x: 372, y: 194), control1: CGPoint(x: 343, y: 82), control2: CGPoint(x: 372, y: 135))
    p2.addCurve(to: CGPoint(x: 216, y: 374), control1: CGPoint(x: 372, y: 285), control2: CGPoint(x: 306, y: 362))
    p2.addCurve(to: CGPoint(x: 200, y: 362), control1: CGPoint(x: 207, y: 376), control2: CGPoint(x: 200, y: 371))
    p2.addLine(to: CGPoint(x: 200, y: 313))
    p2.addCurve(to: CGPoint(x: 210, y: 301), control1: CGPoint(x: 200, y: 306), control2: CGPoint(x: 204, y: 302))
    p2.addCurve(to: CGPoint(x: 302, y: 194), control1: CGPoint(x: 263, y: 292), control2: CGPoint(x: 302, y: 247))
    p2.addCurve(to: CGPoint(x: 257, y: 106), control1: CGPoint(x: 302, y: 158), control2: CGPoint(x: 285, y: 126))
    p2.addCurve(to: CGPoint(x: 254, y: 91), control1: CGPoint(x: 252, y: 102), control2: CGPoint(x: 251, y: 97))
    p2.closeSubpath()
    ctx.addPath(p2)
    ctx.fillPath()

    let p3 = CGMutablePath()
    p3.move(to: CGPoint(x: 130, y: 12))
    p3.addCurve(to: CGPoint(x: 254, y: 12), control1: CGPoint(x: 169, y: -2), control2: CGPoint(x: 215, y: -2))
    p3.addCurve(to: CGPoint(x: 260, y: 31), control1: CGPoint(x: 263, y: 15), control2: CGPoint(x: 265, y: 22))
    p3.addLine(to: CGPoint(x: 204, y: 130))
    p3.addCurve(to: CGPoint(x: 180, y: 130), control1: CGPoint(x: 199, y: 139), control2: CGPoint(x: 185, y: 139))
    p3.addLine(to: CGPoint(x: 124, y: 31))
    p3.addCurve(to: CGPoint(x: 130, y: 12), control1: CGPoint(x: 119, y: 22), control2: CGPoint(x: 121, y: 15))
    p3.closeSubpath()
    ctx.addPath(p3)
    ctx.fillPath()

    ctx.fillEllipse(in: CGRect(x: 166, y: 164, width: 52, height: 52))
    ctx.restoreGState()
}

/// Applies a 3-pass box blur (accurate Gaussian approximation) in sRGB via Accelerate.
func gaussianBlurRGBA(data: UnsafeMutablePointer<UInt8>, width: Int, height: Int, kernelSize: UInt32) {
    let k = (kernelSize % 2 == 0) ? kernelSize + 1 : kernelSize
    let rowBytes = width * 4
    let temp = UnsafeMutablePointer<UInt8>.allocate(capacity: height * rowBytes)
    defer { temp.deallocate() }
    var bufA = vImage_Buffer(data: data, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: rowBytes)
    var bufB = vImage_Buffer(data: temp, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: rowBytes)
    let flags = vImage_Flags(kvImageEdgeExtend)
    vImageBoxConvolve_ARGB8888(&bufA, &bufB, nil, 0, 0, k, k, nil, flags)
    vImageBoxConvolve_ARGB8888(&bufB, &bufA, nil, 0, 0, k, k, nil, flags)
    vImageBoxConvolve_ARGB8888(&bufA, &bufB, nil, 0, 0, k, k, nil, flags)
    memcpy(data, temp, height * rowBytes)
}

/// Synthesizes Spinnet's soft Pearl mist silk field procedurally in sRGB so the
/// DMG background stays 100% self-contained with zero external image assets.
func makePearlMistImage(scale: Int) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let pw = width * scale
    let ph = height * scale
    let ctx = CGContext(
        data: nil,
        width: pw,
        height: ph,
        bitsPerComponent: 8,
        bytesPerRow: pw * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high

    // Base luminous porcelain
    ctx.setFillColor(hexColor(0xFAFBFE))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // Upper-left warm pearl-cream air
    drawRadialGradient(
        ctx,
        colors: [rgba(255, 244, 224, 0.50), rgba(255, 244, 224, 0.0)],
        locations: [0, 1],
        center: CGPoint(x: 120, y: 110),
        startRadius: 10,
        endRadius: 270
    )

    // Upper-right cool sky-cyan breath
    drawRadialGradient(
        ctx,
        colors: [rgba(146, 212, 255, 0.48), rgba(146, 212, 255, 0.0)],
        locations: [0, 1],
        center: CGPoint(x: 560, y: 60),
        startRadius: 10,
        endRadius: 310
    )

    // Sweeping diagonal Pearl silk wave (bottom-left -> top-right)
    ctx.saveGState()
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: -50, y: 315))
    wave.addCurve(
        to: CGPoint(x: 710, y: 64),
        control1: CGPoint(x: 205, y: 252),
        control2: CGPoint(x: 395, y: 118)
    )
    wave.addLine(to: CGPoint(x: 710, y: 245))
    wave.addCurve(
        to: CGPoint(x: -50, y: 420),
        control1: CGPoint(x: 435, y: 266),
        control2: CGPoint(x: 215, y: 356)
    )
    wave.closeSubpath()
    ctx.addPath(wave)
    ctx.clip()
    drawLinearGradient(
        ctx,
        colors: [
            rgba(128, 178, 250, 0.40),
            rgba(150, 204, 252, 0.34),
            rgba(178, 224, 252, 0.28),
        ],
        locations: [0.0, 0.52, 1.0],
        start: CGPoint(x: 60, y: 340),
        end: CGPoint(x: 620, y: 96)
    )
    ctx.restoreGState()

    // Soft periwinkle-lavender depth fold at lower-right
    drawRadialGradient(
        ctx,
        colors: [rgba(166, 184, 248, 0.34), rgba(166, 184, 248, 0.0)],
        locations: [0, 1],
        center: CGPoint(x: 565, y: 360),
        startRadius: 10,
        endRadius: 270
    )

    // Bright pearl highlight crest along the diagonal fold
    ctx.saveGState()
    let crest = CGMutablePath()
    crest.move(to: CGPoint(x: -30, y: 300))
    crest.addCurve(
        to: CGPoint(x: 690, y: 54),
        control1: CGPoint(x: 215, y: 236),
        control2: CGPoint(x: 385, y: 102)
    )
    ctx.addPath(crest)
    ctx.setStrokeColor(rgba(255, 255, 255, 0.85))
    ctx.setLineWidth(34)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Full-resolution optical Gaussian blur (zero blockiness at 1x and 2x)
    if let ptr = ctx.data?.assumingMemoryBound(to: UInt8.self) {
        gaussianBlurRGBA(data: ptr, width: pw, height: ph, kernelSize: UInt32(51 * scale))
    }
    return ctx.makeImage()!
}

// MARK: - Render 1x / 2x Opaque sRGB PNG

func renderBackground(scale: Int, to url: URL) {
    let pw = width * scale
    let ph = height * scale
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pw,
        pixelsHigh: ph,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    // Rep size in points encodes DPI: 660x400 points @ 660x400 px = 72 DPI, @ 1320x800 px = 144 DPI.
    rep.size = NSSize(width: width, height: height)

    // Render into an explicit sRGB CGContext, then write an opaque sRGB PNG with DPI metadata.
    let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    let cg = CGContext(
        data: nil,
        width: pw,
        height: ph,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: srgb,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    cg.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
    cg.translateBy(x: 0, y: CGFloat(height))
    cg.scaleBy(x: 1, y: -1)
    cg.interpolationQuality = .high
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)

    // 1. Porcelain white base + delicate Pearl mist veil
    cg.setFillColor(hexColor(0xFAFBFE))
    cg.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let mist = makePearlMistImage(scale: scale)
    cg.saveGState()
    cg.setAlpha(0.54)
    cg.translateBy(x: 0, y: CGFloat(height))
    cg.scaleBy(x: 1, y: -1)
    cg.draw(mist, in: CGRect(x: 0, y: 0, width: width, height: height))
    cg.restoreGState()

    // Calm porcelain radial cushion across center/lower label zone
    drawRadialGradient(
        cg,
        colors: [rgba(255, 255, 255, 0.70), rgba(255, 255, 255, 0.08)],
        locations: [0, 1],
        center: CGPoint(x: CGFloat(width) / 2, y: 228),
        startRadius: 36,
        endRadius: 360
    )

    // 2. Quiet top-left bookplate watermark (StatusItem.svg mark + Spinnet)
    drawStatusItemMark(
        cg,
        in: CGRect(x: 24, y: 20, width: 15, height: 15),
        fill: rgba(15, 22, 41, 0.36)
    )
    let wordmark = NSAttributedString(
        string: "Spinnet",
        attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
            .foregroundColor: nsColor(0x1D1D1F, alpha: 0.42),
            .kern: -0.1,
        ]
    )
    wordmark.draw(at: NSPoint(x: 45, y: 19.5))

    // 3. Center Liquid Glass circle arrow (42pt diameter, matching DESIGN.md Light glass hairline + shadow)
    let r: CGFloat = 21
    let circleRect = CGRect(x: arrowCenter.x - r, y: arrowCenter.y - r, width: r * 2, height: r * 2)

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: 4), blur: 14, color: rgba(15, 35, 80, 0.085))
    cg.setFillColor(rgba(255, 255, 255, 0.80))
    cg.fillEllipse(in: circleRect)
    cg.restoreGState()

    // Subtle top-to-bottom glass sheen inside circle
    cg.saveGState()
    cg.addEllipse(in: circleRect)
    cg.clip()
    drawLinearGradient(
        cg,
        colors: [rgba(255, 255, 255, 0.90), rgba(246, 250, 255, 0.70)],
        locations: [0, 1],
        start: CGPoint(x: arrowCenter.x, y: circleRect.minY),
        end: CGPoint(x: arrowCenter.x, y: circleRect.maxY)
    )
    cg.restoreGState()

    // Inner specular highlight + 0.5pt outer hairline (DESIGN.md Elevation & Depth)
    cg.setStrokeColor(rgba(255, 255, 255, 0.96))
    cg.setLineWidth(1.0)
    cg.strokeEllipse(in: circleRect.insetBy(dx: 0.5, dy: 0.5))

    cg.setStrokeColor(rgba(15, 22, 41, 0.08))
    cg.setLineWidth(0.5)
    cg.strokeEllipse(in: circleRect)

    // Minimalist cobalt right arrow
    cg.saveGState()
    cg.setStrokeColor(hexColor(0x0A6CF0, alpha: 0.80))
    cg.setLineWidth(1.75)
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    let arrow = CGMutablePath()
    arrow.move(to: CGPoint(x: arrowCenter.x - 6.5, y: arrowCenter.y))
    arrow.addLine(to: CGPoint(x: arrowCenter.x + 6.5, y: arrowCenter.y))
    arrow.move(to: CGPoint(x: arrowCenter.x + 1.5, y: arrowCenter.y - 5.0))
    arrow.addLine(to: CGPoint(x: arrowCenter.x + 6.5, y: arrowCenter.y))
    arrow.addLine(to: CGPoint(x: arrowCenter.x + 1.5, y: arrowCenter.y + 5.0))
    cg.addPath(arrow)
    cg.strokePath()
    cg.restoreGState()

    // Encode opaque 3-channel sRGB PNG with explicit DPI via ImageIO
    let image = cg.makeImage()!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    let dpi = 72 * scale
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
        kCGImageDestinationLossyCompressionQuality: 1.0,
    ]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        fatalError("Failed to write PNG to \(url.path)")
    }
    _ = rep
}

// MARK: - Pack Multi-Resolution TIFF

let tempDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("spinnet-dmg-bg-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

let png1x = tempDir.appendingPathComponent("bg.png")
let png2x = tempDir.appendingPathComponent("bg@2x.png")
renderBackground(scale: 1, to: png1x)
renderBackground(scale: 2, to: png2x)

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/tiffutil")
proc.arguments = ["-cathidpicheck", png1x.path, png2x.path, "-out", outputURL.path]
try proc.run()
proc.waitUntilExit()
guard proc.terminationStatus == 0 else {
    fatalError("tiffutil failed with status \(proc.terminationStatus)")
}

print("Wrote \(outputURL.path)")
