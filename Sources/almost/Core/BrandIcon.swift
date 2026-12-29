import AppKit
import SwiftUI

// MARK: - High-Resolution Vector Brand Icon Renderer

public enum BrandIconRenderer {
    public static func makeIconImage(size: CGFloat = 128) -> NSImage {
        let targetSize = NSSize(width: size, height: size)
        return NSImage(size: targetSize, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let scale = min(rect.width, rect.height) / 1024.0
            ctx.saveGState()
            ctx.scaleBy(x: scale, y: scale)
            drawMasterCanvas(in: ctx)
            ctx.restoreGState()
            return true
        }
    }

    private static func drawMasterCanvas(in ctx: CGContext) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let squircleRect = CGRect(x: 72, y: 72, width: 880, height: 880)
        let squirclePath = CGPath(
            roundedRect: squircleRect,
            cornerWidth: 204,
            cornerHeight: 204,
            transform: nil
        )

        ctx.saveGState()
        ctx.addPath(squirclePath)
        ctx.clip()

        let bgColors: [CGColor] = [
            CGColor(red: 0.08, green: 0.11, blue: 0.22, alpha: 1.0),
            CGColor(red: 0.03, green: 0.04, blue: 0.10, alpha: 1.0),
            CGColor(red: 0.01, green: 0.015, blue: 0.04, alpha: 1.0)
        ]
        if let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors as CFArray, locations: [0.0, 0.55, 1.0]) {
            ctx.drawLinearGradient(
                bgGrad,
                start: CGPoint(x: 140, y: 920),
                end: CGPoint(x: 880, y: 100),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
            )
        }

        let cyanGlow: [CGColor] = [
            CGColor(red: 0.10, green: 0.84, blue: 0.98, alpha: 0.42),
            CGColor(red: 0.10, green: 0.84, blue: 0.98, alpha: 0.0)
        ]
        if let cyanGrad = CGGradient(colorsSpace: colorSpace, colors: cyanGlow as CFArray, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                cyanGrad,
                startCenter: CGPoint(x: 320, y: 700),
                startRadius: 10,
                endCenter: CGPoint(x: 320, y: 700),
                endRadius: 440,
                options: []
            )
        }

        let violetGlow: [CGColor] = [
            CGColor(red: 0.56, green: 0.28, blue: 0.98, alpha: 0.44),
            CGColor(red: 0.56, green: 0.28, blue: 0.98, alpha: 0.0)
        ]
        if let violetGrad = CGGradient(colorsSpace: colorSpace, colors: violetGlow as CFArray, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                violetGrad,
                startCenter: CGPoint(x: 700, y: 320),
                startRadius: 10,
                endCenter: CGPoint(x: 700, y: 320),
                endRadius: 460,
                options: []
            )
        }

        let center = CGPoint(x: 512, y: 512)
        let tilt: CGFloat = -0.36

        drawRingHalf(in: ctx, center: center, tilt: tilt, isFront: false)

        let top = CGPoint(x: center.x, y: center.y + 250)
        let right = CGPoint(x: center.x + 182, y: center.y)
        let bottom = CGPoint(x: center.x, y: center.y - 250)
        let left = CGPoint(x: center.x - 182, y: center.y)

        let diamond = CGMutablePath()
        diamond.move(to: top)
        diamond.addLine(to: right)
        diamond.addLine(to: bottom)
        diamond.addLine(to: left)
        diamond.closeSubpath()

        ctx.saveGState()
        ctx.addPath(diamond)
        ctx.clip()
        let prismColors: [CGColor] = [
            CGColor(red: 0.86, green: 0.98, blue: 1.0, alpha: 0.88),
            CGColor(red: 0.18, green: 0.82, blue: 0.98, alpha: 0.70),
            CGColor(red: 0.56, green: 0.36, blue: 0.98, alpha: 0.78)
        ]
        if let prismGrad = CGGradient(colorsSpace: colorSpace, colors: prismColors as CFArray, locations: [0.0, 0.5, 1.0]) {
            ctx.drawLinearGradient(prismGrad, start: top, end: bottom, options: [])
        }
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setLineWidth(3.0)
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.52))
        ctx.move(to: top)
        ctx.addLine(to: bottom)
        ctx.move(to: left)
        ctx.addLine(to: right)
        ctx.strokePath()

        ctx.addPath(diamond)
        ctx.setLineWidth(4.5)
        ctx.setStrokeColor(CGColor(red: 0.94, green: 0.99, blue: 1.0, alpha: 0.90))
        ctx.strokePath()
        ctx.restoreGState()

        drawRingHalf(in: ctx, center: center, tilt: tilt, isFront: true)

        ctx.restoreGState() // End squircle clip

        ctx.saveGState()
        ctx.addPath(squirclePath)
        ctx.setLineWidth(5.5)
        ctx.setStrokeColor(CGColor(red: 0.72, green: 0.92, blue: 1.0, alpha: 0.45))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawRingHalf(in ctx: CGContext, center: CGPoint, tilt: CGFloat, isFront: Bool) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: tilt)
        let clipRect = isFront
            ? CGRect(x: -420, y: -260, width: 840, height: 260)
            : CGRect(x: -420, y: 0, width: 840, height: 260)
        ctx.clip(to: clipRect)

        let ringRect = CGRect(x: -320, y: -120, width: 640, height: 240)
        ctx.setLineWidth(isFront ? 24 : 18)
        ctx.setStrokeColor(
            isFront
                ? CGColor(red: 0.22, green: 0.90, blue: 1.0, alpha: 0.92)
                : CGColor(red: 0.58, green: 0.40, blue: 0.98, alpha: 0.60)
        )
        ctx.strokeEllipse(in: ringRect)

        ctx.setLineWidth(isFront ? 6 : 3.5)
        ctx.setStrokeColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: isFront ? 0.90 : 0.45))
        ctx.strokeEllipse(in: ringRect)
        ctx.restoreGState()
    }
}

public struct BrandAppIconView: View {
    public var size: CGFloat

    public init(size: CGFloat = 34) {
        self.size = size
    }

    public var body: some View {
        Image(nsImage: BrandIconRenderer.makeIconImage(size: max(64, size * 2)))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .shadow(color: DesignTokens.SemanticColor.accentCyan.opacity(0.22), radius: size * 0.12, x: 0, y: size * 0.04)
    }
}
