#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation

// MARK: - macOS Icon Specification

struct IconEntry {
    let name: String
    let pixels: Int
    let icnsType: String?
}

let iconEntries: [IconEntry] = [
    IconEntry(name: "icon_16x16", pixels: 16, icnsType: nil),
    IconEntry(name: "icon_16x16@2x", pixels: 32, icnsType: "ic11"),
    IconEntry(name: "icon_32x32", pixels: 32, icnsType: nil),
    IconEntry(name: "icon_32x32@2x", pixels: 64, icnsType: "ic12"),
    IconEntry(name: "icon_128x128", pixels: 128, icnsType: "ic07"),
    IconEntry(name: "icon_128x128@2x", pixels: 256, icnsType: "ic13"),
    IconEntry(name: "icon_256x256", pixels: 256, icnsType: "ic08"),
    IconEntry(name: "icon_256x256@2x", pixels: 512, icnsType: "ic14"),
    IconEntry(name: "icon_512x512", pixels: 512, icnsType: "ic09"),
    IconEntry(name: "icon_512x512@2x", pixels: 1024, icnsType: "ic10")
]

// MARK: - CoreGraphics Vector Master Renderer (Normalized to 1024x1024)

func renderIconPNG(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ),
    let nsContext = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsContext
    let cg = nsContext.cgContext

    let scale = CGFloat(pixels) / 1024.0
    cg.saveGState()
    cg.scaleBy(x: scale, y: scale)

    drawAlmostIconMaster(in: cg)

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()

    return rep.representation(using: .png, properties: [:])
}

func makeContinuousSquirclePath(rect: CGRect, cornerRadius: CGFloat) -> CGPath {
    let bezier = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    let path = CGMutablePath()
    var points = [NSPoint](repeating: .zero, count: 3)
    for i in 0..<bezier.elementCount {
        let type = bezier.element(at: i, associatedPoints: &points)
        switch type {
        case .moveTo:
            path.move(to: points[0])
        case .lineTo:
            path.addLine(to: points[0])
        case .curveTo, .cubicCurveTo:
            path.addCurve(to: points[2], control1: points[0], control2: points[1])
        case .quadraticCurveTo:
            path.addQuadCurve(to: points[1], control: points[0])
        case .closePath:
            path.closeSubpath()
        @unknown default:
            break
        }
    }
    return path
}

func drawAlmostIconMaster(in ctx: CGContext) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let canvas = CGRect(x: 0, y: 0, width: 1024, height: 1024)
    ctx.clear(canvas)

    // 1. Apple Icon Grid Squircle Geometry
    let squircleRect = CGRect(x: 96, y: 96, width: 832, height: 832)
    let squircleRadius: CGFloat = 188
    let squirclePath = makeContinuousSquirclePath(rect: squircleRect, cornerRadius: squircleRadius)

    // Outer ambient shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -18),
        blur: 42,
        color: CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.58)
    )
    ctx.addPath(squirclePath)
    ctx.setFillColor(CGColor(red: 0.03, green: 0.04, blue: 0.09, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clip all interior layers to the squircle
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // 2. Deep Space Obsidian Background Gradient
    let bgColors: [CGColor] = [
        CGColor(red: 0.07, green: 0.09, blue: 0.18, alpha: 1.0),
        CGColor(red: 0.03, green: 0.04, blue: 0.09, alpha: 1.0),
        CGColor(red: 0.01, green: 0.015, blue: 0.04, alpha: 1.0)
    ]
    if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors as CFArray, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGrad,
            start: CGPoint(x: 160, y: 900),
            end: CGPoint(x: 860, y: 120),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // 3. Ambient Nebula Refraction Glows (Cyan top-left, Violet bottom-right)
    let cyanNebulaColors: [CGColor] = [
        CGColor(red: 0.08, green: 0.82, blue: 0.98, alpha: 0.36),
        CGColor(red: 0.08, green: 0.82, blue: 0.98, alpha: 0.0)
    ]
    if let cyanGrad = CGGradient(colorsSpace: colorSpace, colors: cyanNebulaColors as CFArray, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            cyanGrad,
            startCenter: CGPoint(x: 330, y: 690),
            startRadius: 10,
            endCenter: CGPoint(x: 330, y: 690),
            endRadius: 430,
            options: []
        )
    }

    let violetNebulaColors: [CGColor] = [
        CGColor(red: 0.54, green: 0.24, blue: 0.98, alpha: 0.40),
        CGColor(red: 0.54, green: 0.24, blue: 0.98, alpha: 0.0)
    ]
    if let violetGrad = CGGradient(colorsSpace: colorSpace, colors: violetNebulaColors as CFArray, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            violetGrad,
            startCenter: CGPoint(x: 700, y: 330),
            startRadius: 10,
            endCenter: CGPoint(x: 700, y: 330),
            endRadius: 450,
            options: []
        )
    }

    let center = CGPoint(x: 512, y: 512)
    let ringTilt: CGFloat = -0.36 // ~ -20.6 degrees

    // 4. Back Half of Refractive Liquid Glass Star-Ring
    drawOrbitalStarRingHalf(
        in: ctx,
        colorSpace: colorSpace,
        center: center,
        tilt: ringTilt,
        isFrontHalf: false
    )

    // 5. Central Liquid Glass Faceted Prism
    drawCentralLiquidGlassPrism(in: ctx, colorSpace: colorSpace, center: center)

    // 6. Front Half of Refractive Liquid Glass Star-Ring (Crosses over Prism)
    drawOrbitalStarRingHalf(
        in: ctx,
        colorSpace: colorSpace,
        center: center,
        tilt: ringTilt,
        isFrontHalf: true
    )

    // 7. Caustic Starlight Sparkles
    drawStarSparkle(in: ctx, at: CGPoint(x: 755, y: 645), radius: 26)
    drawStarSparkle(in: ctx, at: CGPoint(x: 268, y: 382), radius: 19)
    drawStarSparkle(in: ctx, at: CGPoint(x: 512, y: 780), radius: 15)

    // 8. Top Glass Specular Sheen across Squircle
    let sheenPath = CGMutablePath()
    sheenPath.move(to: CGPoint(x: 96, y: 928))
    sheenPath.addLine(to: CGPoint(x: 928, y: 928))
    sheenPath.addLine(to: CGPoint(x: 928, y: 620))
    sheenPath.addQuadCurve(to: CGPoint(x: 96, y: 540), control: CGPoint(x: 512, y: 720))
    sheenPath.closeSubpath()

    ctx.saveGState()
    ctx.addPath(sheenPath)
    ctx.clip()
    let sheenColors: [CGColor] = [
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.14),
        CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
    ]
    if let sheenGrad = CGGradient(colorsSpace: colorSpace, colors: sheenColors as CFArray, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            sheenGrad,
            start: CGPoint(x: 512, y: 928),
            end: CGPoint(x: 512, y: 540),
            options: []
        )
    }
    ctx.restoreGState()

    ctx.restoreGState() // End squircle clip

    // 9. Outer Liquid Glass Squircle Rim Border
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setLineWidth(4.5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let rimColors: [CGColor] = [
        CGColor(red: 0.85, green: 0.96, blue: 1.0, alpha: 0.55),
        CGColor(red: 0.18, green: 0.82, blue: 0.98, alpha: 0.25),
        CGColor(red: 0.56, green: 0.36, blue: 0.98, alpha: 0.35)
    ]
    if let rimGrad = CGGradient(colorsSpace: colorSpace, colors: rimColors as CFArray, locations: [0.0, 0.5, 1.0]) {
        ctx.drawLinearGradient(
            rimGrad,
            start: CGPoint(x: 120, y: 900),
            end: CGPoint(x: 900, y: 120),
            options: []
        )
    }
    ctx.restoreGState()
}

func drawOrbitalStarRingHalf(
    in ctx: CGContext,
    colorSpace: CGColorSpace,
    center: CGPoint,
    tilt: CGFloat,
    isFrontHalf: Bool
) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: tilt)

    // Clip to top half (back) or bottom half (front) in rotated space
    let clipRect = isFrontHalf
        ? CGRect(x: -420, y: -260, width: 840, height: 260)
        : CGRect(x: -420, y: 0, width: 840, height: 260)
    ctx.clip(to: clipRect)

    let ringRect = CGRect(x: -315, y: -118, width: 630, height: 236)

    // Outer neon bloom
    ctx.saveGState()
    ctx.setShadow(
        offset: .zero,
        blur: 32,
        color: isFrontHalf
            ? CGColor(red: 0.16, green: 0.88, blue: 1.0, alpha: 0.78)
            : CGColor(red: 0.55, green: 0.34, blue: 0.98, alpha: 0.55)
    )
    ctx.setLineWidth(isFrontHalf ? 30 : 24)
    ctx.setStrokeColor(
        isFrontHalf
            ? CGColor(red: 0.20, green: 0.85, blue: 1.0, alpha: 0.42)
            : CGColor(red: 0.48, green: 0.36, blue: 0.96, alpha: 0.28)
    )
    ctx.strokeEllipse(in: ringRect)
    ctx.restoreGState()

    // Gradient glass tube body
    ctx.saveGState()
    ctx.setLineWidth(isFrontHalf ? 22 : 18)
    ctx.addEllipse(in: ringRect)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let ringColors: [CGColor] = [
        CGColor(red: 0.12, green: 0.92, blue: 1.0, alpha: isFrontHalf ? 0.95 : 0.65),
        CGColor(red: 0.92, green: 0.98, blue: 1.0, alpha: isFrontHalf ? 0.98 : 0.55),
        CGColor(red: 0.62, green: 0.38, blue: 1.0, alpha: isFrontHalf ? 0.92 : 0.65)
    ]
    if let ringGrad = CGGradient(colorsSpace: colorSpace, colors: ringColors as CFArray, locations: [0.0, 0.5, 1.0]) {
        ctx.drawLinearGradient(
            ringGrad,
            start: CGPoint(x: -315, y: 0),
            end: CGPoint(x: 315, y: 0),
            options: []
        )
    }
    ctx.restoreGState()

    // Specular white filament along ring centerline
    ctx.setLineWidth(isFrontHalf ? 5.0 : 3.0)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: isFrontHalf ? 0.88 : 0.42))
    ctx.strokeEllipse(in: ringRect)

    ctx.restoreGState()
}

func drawCentralLiquidGlassPrism(
    in ctx: CGContext,
    colorSpace: CGColorSpace,
    center: CGPoint
) {
    let top = CGPoint(x: center.x, y: center.y + 245)
    let right = CGPoint(x: center.x + 178, y: center.y)
    let bottom = CGPoint(x: center.x, y: center.y - 245)
    let left = CGPoint(x: center.x - 178, y: center.y)

    let outerDiamond = CGMutablePath()
    outerDiamond.move(to: top)
    outerDiamond.addLine(to: right)
    outerDiamond.addLine(to: bottom)
    outerDiamond.addLine(to: left)
    outerDiamond.closeSubpath()

    // Core glow behind prism
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -10),
        blur: 48,
        color: CGColor(red: 0.15, green: 0.82, blue: 1.0, alpha: 0.52)
    )
    ctx.addPath(outerDiamond)
    ctx.setFillColor(CGColor(red: 0.10, green: 0.16, blue: 0.30, alpha: 0.90))
    ctx.fillPath()
    ctx.restoreGState()

    // 4 Faceted Glass Planes
    // Top-Left Facet (Brightest specular light catch)
    fillTriangleFacet(
        in: ctx,
        colorSpace: colorSpace,
        p1: top,
        p2: left,
        p3: center,
        startColor: CGColor(red: 0.85, green: 0.97, blue: 1.0, alpha: 0.78),
        endColor: CGColor(red: 0.18, green: 0.80, blue: 0.98, alpha: 0.42)
    )

    // Top-Right Facet (Electric cyan refraction)
    fillTriangleFacet(
        in: ctx,
        colorSpace: colorSpace,
        p1: top,
        p2: right,
        p3: center,
        startColor: CGColor(red: 0.25, green: 0.88, blue: 1.0, alpha: 0.62),
        endColor: CGColor(red: 0.38, green: 0.42, blue: 0.96, alpha: 0.35)
    )

    // Bottom-Left Facet (Violet-cyan frost)
    fillTriangleFacet(
        in: ctx,
        colorSpace: colorSpace,
        p1: bottom,
        p2: left,
        p3: center,
        startColor: CGColor(red: 0.14, green: 0.58, blue: 0.92, alpha: 0.50),
        endColor: CGColor(red: 0.46, green: 0.28, blue: 0.92, alpha: 0.28)
    )

    // Bottom-Right Facet (Deep ultraviolet shadow glass)
    fillTriangleFacet(
        in: ctx,
        colorSpace: colorSpace,
        p1: bottom,
        p2: right,
        p3: center,
        startColor: CGColor(red: 0.58, green: 0.32, blue: 0.98, alpha: 0.55),
        endColor: CGColor(red: 0.12, green: 0.16, blue: 0.38, alpha: 0.45)
    )

    // Internal Facet Ridge Lines
    ctx.saveGState()
    ctx.setLineWidth(2.4)
    ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.48))
    ctx.move(to: top)
    ctx.addLine(to: bottom)
    ctx.move(to: left)
    ctx.addLine(to: right)
    ctx.strokePath()

    // Outer Prism Rim Highlight
    ctx.addPath(outerDiamond)
    ctx.setLineWidth(4.0)
    ctx.setStrokeColor(CGColor(red: 0.92, green: 0.98, blue: 1.0, alpha: 0.85))
    ctx.strokePath()
    ctx.restoreGState()
}

func fillTriangleFacet(
    in ctx: CGContext,
    colorSpace: CGColorSpace,
    p1: CGPoint,
    p2: CGPoint,
    p3: CGPoint,
    startColor: CGColor,
    endColor: CGColor
) {
    let path = CGMutablePath()
    path.move(to: p1)
    path.addLine(to: p2)
    path.addLine(to: p3)
    path.closeSubpath()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    if let grad = CGGradient(colorsSpace: colorSpace, colors: [startColor, endColor] as CFArray, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(grad, start: p1, end: p3, options: [])
    }
    ctx.restoreGState()
}

func drawStarSparkle(in ctx: CGContext, at point: CGPoint, radius: CGFloat) {
    let path = CGMutablePath()
    let inner = radius * 0.22
    path.move(to: CGPoint(x: point.x, y: point.y + radius))
    path.addQuadCurve(to: CGPoint(x: point.x + radius, y: point.y), control: CGPoint(x: point.x + inner, y: point.y + inner))
    path.addQuadCurve(to: CGPoint(x: point.x, y: point.y - radius), control: CGPoint(x: point.x + inner, y: point.y - inner))
    path.addQuadCurve(to: CGPoint(x: point.x - radius, y: point.y), control: CGPoint(x: point.x - inner, y: point.y - inner))
    path.addQuadCurve(to: CGPoint(x: point.x, y: point.y + radius), control: CGPoint(x: point.x - inner, y: point.y + inner))
    path.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 10, color: CGColor(red: 0.5, green: 0.95, blue: 1.0, alpha: 0.9))
    ctx.addPath(path)
    ctx.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.92))
    ctx.fillPath()
    ctx.restoreGState()
}

// MARK: - Native ICNS Binary Container Writer

func appendFourCC(_ value: String, to data: inout Data) {
    data.append(contentsOf: value.utf8)
}

func appendUInt32BE(_ value: Int, to data: inout Data) {
    let clamped = UInt32(value)
    data.append(UInt8((clamped >> 24) & 0xff))
    data.append(UInt8((clamped >> 16) & 0xff))
    data.append(UInt8((clamped >> 8) & 0xff))
    data.append(UInt8(clamped & 0xff))
}

func writeICNS(entries: [(type: String, data: Data)], to url: URL) throws {
    let totalLength = 8 + entries.reduce(0) { $0 + 8 + $1.data.count }
    var icns = Data()
    appendFourCC("icns", to: &icns)
    appendUInt32BE(totalLength, to: &icns)
    for entry in entries {
        appendFourCC(entry.type, to: &icns)
        appendUInt32BE(8 + entry.data.count, to: &icns)
        icns.append(entry.data)
    }
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try icns.write(to: url)
}

// MARK: - Entry Point

let outputPath: String = {
    if CommandLine.arguments.count > 1 {
        return CommandLine.arguments[1]
    }
    let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    let projectRoot = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
    return projectRoot.appendingPathComponent("build/AppIcon.icns").path
}()

let outputURL = URL(fileURLWithPath: outputPath)
var icnsChunks: [(type: String, data: Data)] = []

for entry in iconEntries {
    guard let pngData = renderIconPNG(pixels: entry.pixels) else {
        fputs("Error: Failed to render icon size \(entry.pixels)x\(entry.pixels)\n", stderr)
        exit(1)
    }
    if let icnsType = entry.icnsType {
        icnsChunks.append((type: icnsType, data: pngData))
    }
}

do {
    try writeICNS(entries: icnsChunks, to: outputURL)
    print("✓ Generated Liquid Glass AppIcon.icns at \(outputURL.path)")
} catch {
    fputs("Error writing AppIcon.icns: \(error)\n", stderr)
    exit(1)
}
