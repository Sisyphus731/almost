import AppKit
import CoreGraphics
import SwiftUI

// MARK: - Interactive High-DPI Annotation Canvas View

public struct ScreenshotInteractiveCanvasView: View {
    public let captureResult: ScreenshotCaptureResult
    @ObservedObject public var model: ScreenshotEditorModel
    @Binding public var isFilledTextCapsule: Bool

    @State private var dragStartImagePoint: CGPoint?
    @State private var draggingSelectedID: UUID?
    @State private var lastTranslationImagePoint: CGPoint?
    @State private var hasRecordedTranslationUndo: Bool = false

    public var body: some View {
        GeometryReader { geo in
            let imgSize = captureResult.pointSize
            let padPt = model.backdropStyle.paddingInPoints(for: imgSize)
            let totalLogicalW = max(1, imgSize.width + padPt * 2.0)
            let totalLogicalH = max(1, imgSize.height + padPt * 2.0)

            let availW = max(120, geo.size.width)
            let availH = max(120, geo.size.height)
            let displayScale = min(1.0, min(availW / totalLogicalW, availH / totalLogicalH))

            let innerDisplayW = max(1, imgSize.width * displayScale)
            let innerDisplayH = max(1, imgSize.height * displayScale)
            let padDisplay = padPt * displayScale
            let outerDisplayW = innerDisplayW + padDisplay * 2.0
            let outerDisplayH = innerDisplayH + padDisplay * 2.0
            let baseCornerRadiusPts: CGFloat = model.backdropStyle == .none
                ? 0
                : model.backdropStyle.innerCornerRadiusInPoints
            let cornerDisplay = baseCornerRadiusPts * displayScale

            let renderedInnerCGImage = ScreenshotRenderer.renderCompositeImage(
                baseImage: captureResult.cgImage,
                pointSize: imgSize,
                items: model.items,
                backdrop: .none
            )

            ZStack {
                if model.backdropStyle != .none {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(model.backdropStyle.swiftUIGradient)
                        .frame(width: outerDisplayW, height: outerDisplayH)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 20, x: 0, y: 10)
                }

                ZStack(alignment: .topLeading) {
                    Image(nsImage: ScreenshotRenderer.makeNSImage(from: renderedInnerCGImage, pointSize: imgSize))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: innerDisplayW, height: innerDisplayH)

                    Canvas { context, _ in
                        if let draft = model.activeDraftItem {
                            drawDraftItemInCanvas(draft, scale: displayScale, in: &context)
                        }
                        if let selected = model.selectedItem {
                            drawSelectionHandlesInCanvas(selected, scale: displayScale, in: &context)
                        }
                    }
                    .frame(width: innerDisplayW, height: innerDisplayH)
                    .allowsHitTesting(false)
                }
                .frame(width: innerDisplayW, height: innerDisplayH)
                .clipShape(RoundedRectangle(cornerRadius: cornerDisplay, style: .continuous))
                .shadow(
                    color: .black.opacity(model.backdropStyle == .none ? 0.35 : 0.48),
                    radius: model.backdropStyle == .none ? 12 : 18,
                    x: 0,
                    y: model.backdropStyle == .none ? 4 : 8
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerDisplay, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            handleCanvasDragChanged(
                                value: value,
                                displayScale: displayScale,
                                imageSize: imgSize
                            )
                        }
                        .onEnded { value in
                            handleCanvasDragEnded(
                                value: value,
                                displayScale: displayScale,
                                imageSize: imgSize
                            )
                        }
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    // MARK: - Canvas Mouse / Drag Gesture Handlers

    private func clampToImage(_ point: CGPoint, imageSize: CGSize) -> CGPoint {
        CGPoint(
            x: min(max(0, point.x), imageSize.width),
            y: min(max(0, point.y), imageSize.height)
        )
    }

    private func handleCanvasDragChanged(
        value: DragGesture.Value,
        displayScale: CGFloat,
        imageSize: CGSize
    ) {
        let safeScale = max(0.05, displayScale)
        let startPt = clampToImage(
            CGPoint(x: value.startLocation.x / safeScale, y: value.startLocation.y / safeScale),
            imageSize: imageSize
        )
        let currPt = clampToImage(
            CGPoint(x: value.location.x / safeScale, y: value.location.y / safeScale),
            imageSize: imageSize
        )

        if dragStartImagePoint == nil {
            dragStartImagePoint = startPt
            if model.selectedTool == .select {
                if let hit = model.selectItem(at: startPt, tolerance: 12.0 / safeScale) {
                    draggingSelectedID = hit.id
                    lastTranslationImagePoint = startPt
                    hasRecordedTranslationUndo = false
                }
            }
        }

        switch model.selectedTool {
        case .select:
            if let id = draggingSelectedID, let lastPt = lastTranslationImagePoint {
                let delta = CGSize(width: currPt.x - lastPt.x, height: currPt.y - lastPt.y)
                if hypot(delta.width, delta.height) > 0.5 {
                    model.translateItem(id: id, by: delta, recordUndo: !hasRecordedTranslationUndo)
                    hasRecordedTranslationUndo = true
                    lastTranslationImagePoint = currPt
                }
            }

        case .counter, .text:
            break

        case .freehand:
            var draft = model.activeDraftItem ?? ScreenshotAnnotationItem(
                tool: .freehand,
                startPoint: startPt,
                endPoint: currPt,
                points: [startPt],
                color: model.selectedColor,
                strokeWidth: model.strokePreset.strokePoints
            )
            draft.endPoint = currPt
            if let last = draft.points.last {
                if hypot(currPt.x - last.x, currPt.y - last.y) >= 1.5 {
                    draft.points.append(currPt)
                }
            } else {
                draft.points.append(currPt)
            }
            model.activeDraftItem = draft

        case .rectangle, .arrow, .ellipse, .line, .mosaic, .spotlight:
            let shiftHeld = NSEvent.modifierFlags.contains(.shift)
            var resolvedEnd = currPt
            if shiftHeld && (model.selectedTool == .rectangle || model.selectedTool == .ellipse) {
                let dx = currPt.x - startPt.x
                let dy = currPt.y - startPt.y
                let side = max(abs(dx), abs(dy))
                resolvedEnd = CGPoint(
                    x: startPt.x + (dx >= 0 ? side : -side),
                    y: startPt.y + (dy >= 0 ? side : -side)
                )
            }
            model.activeDraftItem = ScreenshotAnnotationItem(
                tool: model.selectedTool,
                startPoint: startPt,
                endPoint: resolvedEnd,
                color: model.selectedColor,
                strokeWidth: model.strokePreset.strokePoints,
                mosaicBlockSize: model.strokePreset.mosaicBlockSize
            )
        }
    }

    private func handleCanvasDragEnded(
        value: DragGesture.Value,
        displayScale: CGFloat,
        imageSize: CGSize
    ) {
        defer {
            dragStartImagePoint = nil
            draggingSelectedID = nil
            lastTranslationImagePoint = nil
            hasRecordedTranslationUndo = false
            model.activeDraftItem = nil
        }

        let safeScale = max(0.05, displayScale)
        let startPt = clampToImage(
            CGPoint(x: value.startLocation.x / safeScale, y: value.startLocation.y / safeScale),
            imageSize: imageSize
        )
        let endPt = clampToImage(
            CGPoint(x: value.location.x / safeScale, y: value.location.y / safeScale),
            imageSize: imageSize
        )
        let dragDistance = hypot(value.location.x - value.startLocation.x, value.location.y - value.startLocation.y)

        switch model.selectedTool {
        case .select:
            if dragDistance < 3.0 {
                _ = model.selectItem(at: endPt, tolerance: 12.0 / safeScale)
            }

        case .counter:
            _ = model.addCounter(at: endPt)

        case .text:
            model.pendingTextAnchor = startPt
            model.pendingTextDraft = ""

        case .freehand, .rectangle, .arrow, .ellipse, .line, .mosaic, .spotlight:
            if let draft = model.activeDraftItem, draft.hasMeaningfulGeometry {
                model.addItem(draft)
            } else if dragDistance < 3.0 {
                _ = model.selectItem(at: endPt, tolerance: 12.0 / safeScale)
            }
        }
    }

    // MARK: - SwiftUI Canvas Live Draft & Selection Handle Rendering

    private func drawDraftItemInCanvas(
        _ item: ScreenshotAnnotationItem,
        scale: CGFloat,
        in context: inout GraphicsContext
    ) {
        let start = CGPoint(x: item.startPoint.x * scale, y: item.startPoint.y * scale)
        let end = CGPoint(x: item.endPoint.x * scale, y: item.endPoint.y * scale)
        let rect = ScreenshotSelectionGeometry.normalizedSelectionRect(from: start, to: end)
        let lw = max(1.5, item.strokeWidth * scale)
        let color = item.color.swiftUIColor

        switch item.tool {
        case .rectangle:
            let radius = min(max(4, lw * 1.6), min(rect.width, rect.height) * 0.25)
            let path = Path(roundedRect: rect, cornerRadius: radius)
            context.stroke(path, with: .color(color), lineWidth: lw)

        case .ellipse:
            let path = Path(ellipseIn: rect)
            context.stroke(path, with: .color(color), lineWidth: lw)

        case .line:
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: lw, lineCap: .round))

        case .arrow:
            let geom = ScreenshotSelectionGeometry.arrowHeadPoints(from: start, to: end, lineWidth: lw)
            var shaft = Path()
            shaft.move(to: start)
            shaft.addLine(to: geom.neck)
            context.stroke(shaft, with: .color(color), style: StrokeStyle(lineWidth: lw, lineCap: .round))

            var head = Path()
            head.move(to: geom.tip)
            head.addLine(to: geom.leftWing)
            head.addLine(to: geom.neck)
            head.addLine(to: geom.rightWing)
            head.closeSubpath()
            context.fill(head, with: .color(color))

        case .freehand:
            guard item.points.count >= 2 else { return }
            var path = Path()
            path.move(to: CGPoint(x: item.points[0].x * scale, y: item.points[0].y * scale))
            for pt in item.points.dropFirst() {
                path.addLine(to: CGPoint(x: pt.x * scale, y: pt.y * scale))
            }
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round)
            )

        case .mosaic:
            let path = Path(roundedRect: rect, cornerRadius: 4)
            context.fill(path, with: .color(Color.white.opacity(0.18)))
            context.stroke(
                path,
                with: .color(DesignTokens.SemanticColor.accentCyan),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
            )

        case .spotlight:
            let path = Path(roundedRect: rect, cornerRadius: 8)
            context.stroke(
                path,
                with: .color(color),
                style: StrokeStyle(lineWidth: 2.0, dash: [6, 3])
            )

        default:
            break
        }
    }

    private func drawSelectionHandlesInCanvas(
        _ item: ScreenshotAnnotationItem,
        scale: CGFloat,
        in context: inout GraphicsContext
    ) {
        let b = item.boundingRect
        let scaledRect = CGRect(
            x: b.minX * scale,
            y: b.minY * scale,
            width: b.width * scale,
            height: b.height * scale
        ).insetBy(dx: -4, dy: -4)

        let outline = Path(roundedRect: scaledRect, cornerRadius: 5)
        context.stroke(
            outline,
            with: .color(DesignTokens.SemanticColor.accentCyan.opacity(0.95)),
            style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])
        )

        let corners = [
            CGPoint(x: scaledRect.minX, y: scaledRect.minY),
            CGPoint(x: scaledRect.maxX, y: scaledRect.minY),
            CGPoint(x: scaledRect.minX, y: scaledRect.maxY),
            CGPoint(x: scaledRect.maxX, y: scaledRect.maxY)
        ]
        for corner in corners {
            let dot = CGRect(x: corner.x - 3.5, y: corner.y - 3.5, width: 7, height: 7)
            context.fill(Path(ellipseIn: dot), with: .color(.white))
            context.stroke(Path(ellipseIn: dot), with: .color(DesignTokens.SemanticColor.accentCyan), lineWidth: 1.5)
        }
    }
}
