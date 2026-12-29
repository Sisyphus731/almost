import AppKit
import CoreGraphics
import CoreText
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ScreenshotRenderer {

    // MARK: - 1. Crop Image by Pixel Rect

    public static func cropImage(_ sourceImage: CGImage, toPixelRect pixelRect: CGRect) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: CGFloat(sourceImage.width), height: CGFloat(sourceImage.height))
        let clamped = pixelRect.intersection(bounds).integral
        guard !clamped.isNull, clamped.width >= 1, clamped.height >= 1 else {
            return nil
        }
        guard let cropped = sourceImage.cropping(to: clamped) else {
            return nil
        }
        return createOwnedBitmapCopy(of: cropped)
    }

    public static func createOwnedBitmapCopy(of image: CGImage) -> CGImage {
        let width = max(1, image.width)
        let height = max(1, image.height)
        guard let ctx = makeBitmapContext(width: width, height: height) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return ctx.makeImage() ?? image
    }

    /// Computes the fraction (`0.0 ... 1.0`) of visibly opaque pixels (`alpha > 10`) in `image`
    /// by downsampling into a tiny RGBA probe grid (`sampleGrid × sampleGrid`, `< 0.1ms`).
    /// Used to reject invisible/phantom transparent floating overlay windows (e.g. ChatGPT's
    /// oversized `layer=3` companion canvas) during single-window screenshot hit-testing and capture.
    public static func visibleOpacityRatio(of image: CGImage, sampleGrid: Int = 12) -> Double {
        let side = max(2, min(sampleGrid, 32))
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let drawn: Bool = pixels.withUnsafeMutableBytes { rawBuf in
            guard let base = rawBuf.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: side,
                    height: side,
                    bitsPerComponent: 8,
                    bytesPerRow: side * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo.rawValue
                  )
            else {
                return false
            }
            ctx.clear(CGRect(x: 0, y: 0, width: side, height: side))
            ctx.interpolationQuality = .low
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return 1.0 }
        var opaqueCount = 0
        let total = side * side
        for idx in 0..<total {
            if pixels[idx * 4 + 3] > 10 {
                opaqueCount += 1
            }
        }
        return Double(opaqueCount) / Double(total)
    }

    public static func hasMeaningfulVisibleContent(
        _ image: CGImage,
        minimumVisibleRatio: Double = 0.03
    ) -> Bool {
        guard image.width >= 2, image.height >= 2 else { return false }
        return visibleOpacityRatio(of: image) >= minimumVisibleRatio
    }

    public static func applyAppleRoundedCorners(
        to image: CGImage,
        pointSize: CGSize? = nil,
        cornerRadiusPoints: CGFloat = 18
    ) -> CGImage {
        guard cornerRadiusPoints > 0.5 else { return image }
        let pixelW = max(1, image.width)
        let pixelH = max(1, image.height)
        let resolvedPointW = max(1.0, pointSize?.width ?? CGFloat(pixelW) * 0.5)
        let resolvedPointH = max(1.0, pointSize?.height ?? CGFloat(pixelH) * 0.5)
        let scale = max(CGFloat(pixelW) / resolvedPointW, CGFloat(pixelH) / resolvedPointH)

        let cornerPx = min(
            cornerRadiusPoints * scale,
            min(CGFloat(pixelW), CGFloat(pixelH)) * 0.25
        )
        guard cornerPx >= 1.0,
              let ctx = makeBitmapContext(width: pixelW, height: pixelH)
        else {
            return image
        }

        let rect = CGRect(x: 0, y: 0, width: CGFloat(pixelW), height: CGFloat(pixelH))
        let roundedPath = CGPath(
            roundedRect: rect,
            cornerWidth: cornerPx,
            cornerHeight: cornerPx,
            transform: nil
        )
        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(image, in: rect)
        ctx.restoreGState()

        return ctx.makeImage() ?? image
    }

    // MARK: - 2. Full Composite Rendering (Base Image + Mosaic + Spotlight + Annotations + Backdrop)

    public static func renderComposite(
        for captureResult: ScreenshotCaptureResult,
        items: [ScreenshotAnnotationItem],
        backdrop: ScreenshotBackdropStyle
    ) -> (cgImage: CGImage, pointSize: CGSize) {
        let image = renderCompositeImage(
            baseImage: captureResult.cgImage,
            pointSize: captureResult.pointSize,
            items: items,
            backdrop: backdrop
        )
        let pad = backdrop.paddingInPoints(for: captureResult.pointSize)
        return (
            image,
            CGSize(
                width: captureResult.pointSize.width + pad * 2.0,
                height: captureResult.pointSize.height + pad * 2.0
            )
        )
    }

    public static func renderCompositeImage(
        baseImage: CGImage,
        pointSize: CGSize? = nil,
        items: [ScreenshotAnnotationItem],
        backdrop: ScreenshotBackdropStyle = .none
    ) -> CGImage {
        let resolvedPointSize: CGSize = {
            if let pointSize, pointSize.width > 1, pointSize.height > 1 {
                return pointSize
            }
            return CGSize(width: CGFloat(baseImage.width), height: CGFloat(baseImage.height))
        }()

        let innerAnnotated = renderAnnotatedInnerImage(
            baseImage: baseImage,
            pointSize: resolvedPointSize,
            items: items
        )

        guard backdrop != .none else {
            return innerAnnotated
        }

        return renderWithBackdrop(
            annotatedImage: innerAnnotated,
            innerPointSize: resolvedPointSize,
            backdrop: backdrop
        )
    }

    // MARK: - Inner Annotated Canvas Rendering

    private static func renderAnnotatedInnerImage(
        baseImage: CGImage,
        pointSize: CGSize,
        items: [ScreenshotAnnotationItem]
    ) -> CGImage {
        let pixelW = max(1, baseImage.width)
        let pixelH = max(1, baseImage.height)

        guard let ctx = makeBitmapContext(width: pixelW, height: pixelH) else {
            return baseImage
        }

        ctx.interpolationQuality = .high
        ctx.draw(baseImage, in: CGRect(x: 0, y: 0, width: CGFloat(pixelW), height: CGFloat(pixelH)))

        let scaleX = CGFloat(pixelW) / max(1.0, pointSize.width)
        let scaleY = CGFloat(pixelH) / max(1.0, pointSize.height)

        let mosaicItems = items.filter { $0.tool == .mosaic && $0.hasMeaningfulGeometry }
        if !mosaicItems.isEmpty {
            for mosaic in mosaicItems {
                let rect = mosaic.boundingRect
                let pixelRect = CGRect(
                    x: rect.minX * scaleX,
                    y: rect.minY * scaleY,
                    width: rect.width * scaleX,
                    height: rect.height * scaleY
                )
                let blockPx = max(4, Int((mosaic.mosaicBlockSize * max(scaleX, scaleY)).rounded()))
                applyMosaicToContextBuffer(ctx, pixelRect: pixelRect, blockSize: blockPx)
            }
        }

        // Switch context to top-left point coordinate space (matching SwiftUI Canvas 1:1).
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(pixelH))
        ctx.scaleBy(x: scaleX, y: -scaleY)

        let spotlightItems = items.filter { $0.tool == .spotlight && $0.hasMeaningfulGeometry }
        if !spotlightItems.isEmpty {
            renderSpotlights(spotlightItems, canvasPointSize: pointSize, in: ctx)
        }

        for item in items where item.hasMeaningfulGeometry {
            switch item.tool {
            case .mosaic, .spotlight, .select:
                break
            case .rectangle:
                renderRectangle(item, in: ctx)
            case .ellipse:
                renderEllipse(item, in: ctx)
            case .line:
                renderLine(item, in: ctx)
            case .arrow:
                renderArrow(item, in: ctx)
            case .freehand:
                renderFreehand(item, in: ctx)
            case .counter:
                renderCounter(item, in: ctx)
            case .text:
                renderText(item, in: ctx)
            }
        }

        ctx.restoreGState()
        return ctx.makeImage() ?? baseImage
    }

    // MARK: - Pixel Buffer Mosaic Desensitization

    private static func applyMosaicToContextBuffer(
        _ ctx: CGContext,
        pixelRect: CGRect,
        blockSize: Int
    ) {
        guard let rawData = ctx.data else { return }
        let width = ctx.width
        let height = ctx.height
        let bytesPerRow = ctx.bytesPerRow
        let ptr = rawData.assumingMemoryBound(to: UInt8.self)

        let minX = max(0, min(width, Int(pixelRect.minX.rounded(.down))))
        let maxX = max(0, min(width, Int(pixelRect.maxX.rounded(.up))))
        let minY = max(0, min(height, Int(pixelRect.minY.rounded(.down))))
        let maxY = max(0, min(height, Int(pixelRect.maxY.rounded(.up))))

        guard maxX > minX, maxY > minY else { return }
        let step = max(2, blockSize)

        var by = minY
        while by < maxY {
            let endY = min(by + step, maxY)
            var bx = minX
            while bx < maxX {
                let endX = min(bx + step, maxX)

                var sumR: Int = 0
                var sumG: Int = 0
                var sumB: Int = 0
                var sumA: Int = 0
                var count: Int = 0

                for y in by..<endY {
                    let rowOffset = y * bytesPerRow
                    for x in bx..<endX {
                        let pxOffset = rowOffset + x * 4
                        sumR += Int(ptr[pxOffset])
                        sumG += Int(ptr[pxOffset + 1])
                        sumB += Int(ptr[pxOffset + 2])
                        sumA += Int(ptr[pxOffset + 3])
                        count += 1
                    }
                }

                if count > 0 {
                    let avgR = UInt8(clamping: sumR / count)
                    let avgG = UInt8(clamping: sumG / count)
                    let avgB = UInt8(clamping: sumB / count)
                    let avgA = UInt8(clamping: sumA / count)

                    for y in by..<endY {
                        let rowOffset = y * bytesPerRow
                        for x in bx..<endX {
                            let pxOffset = rowOffset + x * 4
                            ptr[pxOffset] = avgR
                            ptr[pxOffset + 1] = avgG
                            ptr[pxOffset + 2] = avgB
                            ptr[pxOffset + 3] = avgA
                        }
                    }
                }

                bx += step
            }
            by += step
        }
    }

    // MARK: - Individual Annotation Renderers (Top-Left Point Coordinates)

    private static func renderSpotlights(
        _ spotlights: [ScreenshotAnnotationItem],
        canvasPointSize: CGSize,
        in ctx: CGContext
    ) {
        ctx.saveGState()
        let maskPath = CGMutablePath()
        maskPath.addRect(CGRect(origin: .zero, size: canvasPointSize))

        for item in spotlights {
            let rect = item.boundingRect
            let radius = min(10.0, min(rect.width, rect.height) * 0.2)
            let cutout = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            maskPath.addPath(cutout)
        }

        ctx.addPath(maskPath)
        ctx.setFillColor(CGColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.58))
        ctx.fillPath(using: .evenOdd)

        for item in spotlights {
            let rect = item.boundingRect
            let radius = min(10.0, min(rect.width, rect.height) * 0.2)
            let borderPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.addPath(borderPath)
            ctx.setStrokeColor(item.color.cgColor.copy(alpha: 0.85) ?? item.color.cgColor)
            ctx.setLineWidth(max(1.8, item.strokeWidth * 0.5))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private static func applyAnnotationShadow(
        in ctx: CGContext,
        dy: CGFloat = 1.5,
        blur: CGFloat = 4.0,
        alpha: CGFloat = 0.35
    ) {
        ctx.setShadow(
            offset: CGSize(width: 0, height: dy),
            blur: blur,
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: alpha)
        )
    }

    private static func measureTextLine(
        _ text: String,
        fontName: String,
        fontSize: CGFloat,
        color: CGColor
    ) -> (line: CTLine, width: CGFloat, height: CGFloat, descent: CGFloat)? {
        let font = CTFontCreateWithName(fontName as CFString, fontSize, nil)
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTForegroundColorAttributeName: color
        ]
        guard let attrString = CFAttributedStringCreate(
            kCFAllocatorDefault,
            text as CFString,
            attributes as CFDictionary
        ) else {
            return nil
        }
        let line = CTLineCreateWithAttributedString(attrString)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        return (line, width, ascent + descent, descent)
    }

    private static func renderRectangle(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        let rect = item.boundingRect
        let cornerRadius = min(max(6.0, item.strokeWidth * 1.6), min(rect.width, rect.height) * 0.25)
        let path = CGPath(
            roundedRect: rect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        ctx.saveGState()
        applyAnnotationShadow(in: ctx)
        ctx.addPath(path)
        ctx.setStrokeColor(item.color.cgColor)
        ctx.setLineWidth(item.strokeWidth)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func renderEllipse(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        let rect = item.boundingRect
        ctx.saveGState()
        applyAnnotationShadow(in: ctx)
        ctx.setStrokeColor(item.color.cgColor)
        ctx.setLineWidth(item.strokeWidth)
        ctx.strokeEllipse(in: rect)
        ctx.restoreGState()
    }

    private static func renderLine(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        ctx.saveGState()
        applyAnnotationShadow(in: ctx, blur: 3.5)
        ctx.setStrokeColor(item.color.cgColor)
        ctx.setLineWidth(item.strokeWidth)
        ctx.setLineCap(.round)
        ctx.move(to: item.startPoint)
        ctx.addLine(to: item.endPoint)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func renderArrow(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        let geom = ScreenshotSelectionGeometry.arrowHeadPoints(
            from: item.startPoint,
            to: item.endPoint,
            lineWidth: item.strokeWidth
        )

        ctx.saveGState()
        applyAnnotationShadow(in: ctx, alpha: 0.38)
        ctx.setStrokeColor(item.color.cgColor)
        ctx.setFillColor(item.color.cgColor)
        ctx.setLineWidth(item.strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.move(to: item.startPoint)
        ctx.addLine(to: geom.neck)
        ctx.strokePath()

        let head = CGMutablePath()
        head.move(to: geom.tip)
        head.addLine(to: geom.leftWing)
        head.addLine(to: geom.neck)
        head.addLine(to: geom.rightWing)
        head.closeSubpath()
        ctx.addPath(head)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func renderFreehand(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        let pts = item.points.count >= 2 ? item.points : [item.startPoint, item.endPoint]
        guard let first = pts.first else { return }

        ctx.saveGState()
        applyAnnotationShadow(in: ctx, dy: 1.0, blur: 3.0, alpha: 0.28)
        ctx.setStrokeColor(item.color.cgColor)
        ctx.setLineWidth(item.strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let path = CGMutablePath()
        path.move(to: first)
        if pts.count == 2 {
            path.addLine(to: pts[1])
        } else {
            for i in 1..<pts.count {
                let prev = pts[i - 1]
                let curr = pts[i]
                let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
                path.addQuadCurve(to: mid, control: prev)
            }
            if let last = pts.last {
                path.addLine(to: last)
            }
        }

        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func renderCounter(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        let center = item.startPoint
        let radius = max(13.0, item.strokeWidth * 3.4)
        let circleRect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2.0,
            height: radius * 2.0
        )

        ctx.saveGState()
        applyAnnotationShadow(in: ctx, dy: 2.0, blur: 5.0, alpha: 0.42)
        ctx.setFillColor(item.color.cgColor)
        ctx.fillEllipse(in: circleRect)

        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.92))
        ctx.setLineWidth(2.0)
        ctx.strokeEllipse(in: circleRect)

        if let measured = measureTextLine(
            "\(item.counterNumber)",
            fontName: "SFProRounded-Bold",
            fontSize: radius * 1.12,
            color: item.color.contrastingTextCGColor
        ) {
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.scaleBy(x: 1.0, y: -1.0)
            ctx.textPosition = CGPoint(
                x: -measured.width * 0.5,
                y: -measured.height * 0.5 + measured.descent + 0.5
            )
            CTLineDraw(measured.line, ctx)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    private static func renderText(_ item: ScreenshotAnnotationItem, in ctx: CGContext) {
        let trimmed = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let fontSize = max(15.0, item.strokeWidth * 4.4)
        let textColor: CGColor = item.isFilledCapsuleText
            ? item.color.contrastingTextCGColor
            : item.color.cgColor

        guard let measured = measureTextLine(
            trimmed,
            fontName: "PingFangSC-Semibold",
            fontSize: fontSize,
            color: textColor
        ) else {
            return
        }

        let hPad: CGFloat = 12.0
        let vPad: CGFloat = 6.0
        let pillWidth = measured.width + hPad * 2.0
        let pillHeight = measured.height + vPad * 2.0
        let pillRect = CGRect(
            x: item.startPoint.x,
            y: item.startPoint.y - pillHeight * 0.5,
            width: pillWidth,
            height: pillHeight
        )
        let cornerRadius = min(10.0, pillHeight * 0.45)
        let pillPath = CGPath(
            roundedRect: pillRect,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )

        ctx.saveGState()
        applyAnnotationShadow(in: ctx, dy: 2.0, blur: 6.0, alpha: 0.42)

        if item.isFilledCapsuleText {
            ctx.addPath(pillPath)
            ctx.setFillColor(item.color.cgColor)
            ctx.fillPath()

            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.addPath(pillPath)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.35))
            ctx.setLineWidth(1.2)
            ctx.strokePath()
        } else {
            ctx.addPath(pillPath)
            ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.07, blue: 0.11, alpha: 0.82))
            ctx.fillPath()

            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.addPath(pillPath)
            ctx.setStrokeColor(item.color.cgColor)
            ctx.setLineWidth(1.8)
            ctx.strokePath()
        }

        ctx.saveGState()
        ctx.translateBy(x: pillRect.minX + hPad, y: pillRect.midY)
        ctx.scaleBy(x: 1.0, y: -1.0)
        ctx.textPosition = CGPoint(x: 0, y: -measured.height * 0.5 + measured.descent)
        CTLineDraw(measured.line, ctx)
        ctx.restoreGState()

        ctx.restoreGState()
    }

    // MARK: - 3. Backdrop Beautifier Composition

    private static func renderWithBackdrop(
        annotatedImage: CGImage,
        innerPointSize: CGSize,
        backdrop: ScreenshotBackdropStyle
    ) -> CGImage {
        let padPt = backdrop.paddingInPoints(for: innerPointSize)
        guard padPt > 0 else { return annotatedImage }

        let scaleX = CGFloat(annotatedImage.width) / max(1.0, innerPointSize.width)
        let scaleY = CGFloat(annotatedImage.height) / max(1.0, innerPointSize.height)

        let outerPointW = innerPointSize.width + padPt * 2.0
        let outerPointH = innerPointSize.height + padPt * 2.0
        let outerPixelW = max(1, Int((outerPointW * scaleX).rounded()))
        let outerPixelH = max(1, Int((outerPointH * scaleY).rounded()))

        guard let ctx = makeBitmapContext(width: outerPixelW, height: outerPixelH) else {
            return annotatedImage
        }

        let outerRect = CGRect(x: 0, y: 0, width: CGFloat(outerPixelW), height: CGFloat(outerPixelH))
        let colorSpace = CGColorSpaceCreateDeviceRGB()

        let stops = backdrop.gradientRGBStops
        if stops.count >= 2 {
            let cgColors = stops.map {
                CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 1.0)
            } as CFArray
            let locations: [CGFloat] = stops.count == 3 ? [0.0, 0.52, 1.0] : [0.0, 1.0]
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: cgColors, locations: locations) {
                ctx.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: outerRect.maxY),
                    end: CGPoint(x: outerRect.maxX, y: 0),
                    options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                )
            }
        }

        let glowColors: [CGColor] = [
            CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.14),
            CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.0)
        ]
        if let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors as CFArray, locations: [0.0, 1.0]) {
            ctx.drawRadialGradient(
                glowGrad,
                startCenter: CGPoint(x: outerRect.width * 0.22, y: outerRect.height * 0.78),
                startRadius: 4,
                endCenter: CGPoint(x: outerRect.width * 0.22, y: outerRect.height * 0.78),
                endRadius: max(outerRect.width, outerRect.height) * 0.65,
                options: []
            )
        }

        let padPxX = (padPt * scaleX).rounded()
        let padPxY = (padPt * scaleY).rounded()
        let innerRect = CGRect(
            x: padPxX,
            y: padPxY,
            width: CGFloat(annotatedImage.width),
            height: CGFloat(annotatedImage.height)
        )
        let cornerPx = min(
            backdrop.innerCornerRadiusInPoints * max(scaleX, scaleY),
            min(innerRect.width, innerRect.height) * 0.2
        )
        let roundedPath = CGPath(
            roundedRect: innerRect,
            cornerWidth: cornerPx,
            cornerHeight: cornerPx,
            transform: nil
        )

        ctx.saveGState()
        ctx.setShadow(
            offset: CGSize(width: 0, height: -10.0 * scaleY),
            blur: 28.0 * max(scaleX, scaleY),
            color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45)
        )
        ctx.addPath(roundedPath)
        ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.06, blue: 0.09, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(annotatedImage, in: innerRect)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(roundedPath)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.26))
        ctx.setLineWidth(max(1.0, 1.2 * max(scaleX, scaleY)))
        ctx.strokePath()
        ctx.restoreGState()

        return ctx.makeImage() ?? annotatedImage
    }

}
