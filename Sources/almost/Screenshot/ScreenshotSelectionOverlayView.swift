import AppKit
import CoreGraphics
import SwiftUI

// MARK: - 3. Interactive Selection Overlay SwiftUI View

public struct ScreenshotSelectionOverlayView: View {
    @ObservedObject var viewModel: ScreenshotSelectionOverlayViewModel
    @ObservedObject private var featureToggles = FeatureToggles.shared

    let onFinishWithDefaultAction: (ScreenshotCaptureResult) -> Void
    let onOpenEditor: (ScreenshotCaptureResult) -> Void
    let onPinToScreen: (ScreenshotCaptureResult) -> Void
    let onSaveToDesktop: (ScreenshotCaptureResult) -> Void
    let onCancel: () -> Void

    @State private var dragStartPoint: CGPoint?
    @State private var isHoveringFullScreenButton: Bool = false
    @State private var isHoveringTopHUD: Bool = false
    @State private var isHoveringToolbar: Bool = false
    @State private var lastSelectionClickTime: TimeInterval = 0
    @State private var lastSelectionClickPoint: CGPoint = .zero

    public var body: some View {
        let localBounds = CGRect(origin: .zero, size: viewModel.screenFrame.size)
        let activeHighlightRect: CGRect? = {
            switch viewModel.phase {
            case .hoveringWindows:
                if isHoveringFullScreenButton {
                    return localBounds.insetBy(dx: 1.5, dy: 1.5)
                }
                if let win = viewModel.hoveredWindow {
                    return viewModel.localTopLeftRect(fromAppKitScreenRect: win.appKitFrame)
                }
                return nil
            case .draggingRegion, .confirmedSelection:
                return viewModel.selectionRect.width >= 2 ? viewModel.selectionRect : nil
            }
        }()

        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                Image(nsImage: viewModel.frozenNSImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: localBounds.width, height: localBounds.height)

                Canvas { context, size in
                    var maskPath = Path()
                    maskPath.addRect(CGRect(origin: .zero, size: size))
                    if let rect = activeHighlightRect, rect.width >= 2, rect.height >= 2 {
                        let radius: CGFloat = viewModel.phase == .hoveringWindows ? 10 : 2
                        maskPath.addPath(Path(roundedRect: rect, cornerRadius: radius))
                    }
                    context.fill(
                        maskPath,
                        with: .color(Color.black.opacity(viewModel.phase == .hoveringWindows ? 0.36 : 0.48)),
                        style: FillStyle(eoFill: true)
                    )

                    if let rect = activeHighlightRect, rect.width >= 2, rect.height >= 2 {
                        if viewModel.phase == .hoveringWindows {
                            let winPath = Path(roundedRect: rect, cornerRadius: 10)
                            context.stroke(
                                winPath,
                                with: .color(DesignTokens.SemanticColor.accentCyan),
                                lineWidth: 2.5
                            )
                        } else {
                            let selPath = Path(rect)
                            context.stroke(
                                selPath,
                                with: .color(DesignTokens.SemanticColor.accentCyan),
                                lineWidth: 1.8
                            )
                            drawResizeHandles(for: rect, in: &context)
                        }
                    }
                }
                .frame(width: localBounds.width, height: localBounds.height)
                .allowsHitTesting(false)
            }
            .frame(width: localBounds.width, height: localBounds.height)
            .contentShape(Rectangle())
            .onContinuousHover { hoverPhase in
                switch hoverPhase {
                case .active(let location):
                    if !isHoveringTopHUD {
                        viewModel.updateHover(localTopLeftPoint: location)
                    }
                case .ended:
                    break
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        handleDragChanged(value, in: localBounds)
                    }
                    .onEnded { value in
                        handleDragEnded(value, in: localBounds)
                    }
            )

            if viewModel.phase == .hoveringWindows {
                topInstructionBanner(in: localBounds)
                if let hint = viewModel.captureProtectionHint {
                    captureProtectionBadge(hint)
                        .position(x: localBounds.midX, y: viewModel.topBannerCenterY + 36)
                }
            }

            if let rect = activeHighlightRect,
               rect.width >= 8,
               rect.height >= 8,
               !isHoveringFullScreenButton {
                selectionDimensionsBadge(for: rect, in: localBounds)
            }

            if viewModel.showMagnifierLoupe && viewModel.phase != .confirmedSelection && !isHoveringTopHUD {
                magnifierLoupeView(in: localBounds)
            }

            if viewModel.phase == .confirmedSelection,
               let rect = activeHighlightRect,
               rect.width >= 8,
               rect.height >= 8 {
                confirmedSelectionToolbar(for: rect, in: localBounds)
            }
        }
        .frame(width: localBounds.width, height: localBounds.height)
    }

    // MARK: - Drag & Click Selection Logic

    private func captureFullScreenImmediately() {
        if let result = viewModel.makeFullScreenCaptureResult() {
            onFinishWithDefaultAction(result)
        }
    }

    private func handleDragChanged(_ value: DragGesture.Value, in localBounds: CGRect) {
        guard !isHoveringToolbar && !isHoveringTopHUD else { return }
        viewModel.cursorLocation = value.location
        let distance = hypot(
            value.location.x - value.startLocation.x,
            value.location.y - value.startLocation.y
        )

        if dragStartPoint == nil {
            dragStartPoint = value.startLocation
        }

        // Require slightly larger drag distance (8pt) once a selection is already confirmed so micro-jitter
        // during clicks never accidentally erases the user's confirmed box or hides the action toolbar.
        let minDragThreshold: CGFloat = (viewModel.phase == .confirmedSelection) ? 8.0 : 4.0
        guard distance >= minDragThreshold || viewModel.phase == .draggingRegion else {
            return
        }

        if viewModel.phase != .draggingRegion {
            viewModel.phase = .draggingRegion
            isHoveringToolbar = false
        }

        let flags = NSEvent.modifierFlags
        let rect = ScreenshotSelectionGeometry.normalizedSelectionRect(
            from: dragStartPoint ?? value.startLocation,
            to: value.location,
            shiftConstrainSquare: flags.contains(.shift),
            optionFromCenter: flags.contains(.option),
            within: localBounds
        )
        viewModel.selectionRect = rect
    }

    private func handleDragEnded(_ value: DragGesture.Value, in localBounds: CGRect) {
        defer {
            dragStartPoint = nil
        }

        guard !isHoveringToolbar && !isHoveringTopHUD else { return }

        let distance = hypot(
            value.location.x - value.startLocation.x,
            value.location.y - value.startLocation.y
        )

        if distance < 8.0 && viewModel.phase == .confirmedSelection {
            if viewModel.selectionRect.contains(value.location) {
                let now = ProcessInfo.processInfo.systemUptime
                let clickDelta = hypot(
                    value.location.x - lastSelectionClickPoint.x,
                    value.location.y - lastSelectionClickPoint.y
                )
                if now - lastSelectionClickTime <= 0.42 && clickDelta <= 18.0 {
                    lastSelectionClickTime = 0
                    if let result = viewModel.makeCroppedCaptureResult(forLocalTopLeftRect: viewModel.selectionRect) {
                        onFinishWithDefaultAction(result)
                    }
                    return
                }
                lastSelectionClickTime = now
                lastSelectionClickPoint = value.location
            }
            return
        }

        if distance < 4.0 && viewModel.phase == .hoveringWindows {
            viewModel.updateHover(localTopLeftPoint: value.location)
            if let win = viewModel.hoveredWindow {
                let localRect = viewModel.localTopLeftRect(fromAppKitScreenRect: win.appKitFrame)
                viewModel.selectionRect = localRect

                if let result = viewModel.makeCroppedCaptureResult(
                    forLocalTopLeftRect: localRect,
                    windowTitle: win.displayLabel,
                    windowID: win.windowID
                ) {
                    onFinishWithDefaultAction(result)
                }
            }
            return
        }

        guard viewModel.selectionRect.width >= 6, viewModel.selectionRect.height >= 6 else {
            viewModel.phase = .hoveringWindows
            viewModel.selectionRect = .zero
            return
        }

        let action = FeatureToggles.shared.screenshotAfterCaptureAction
        if action == .openEditorDirectly || action == .copyOnly {
            if let result = viewModel.makeCroppedCaptureResult(forLocalTopLeftRect: viewModel.selectionRect) {
                onFinishWithDefaultAction(result)
            }
        } else {
            viewModel.phase = .confirmedSelection
        }
    }

    // MARK: - Subviews (Instruction Banner with One-Click Full Screen, Dimensions Pill, Loupe, Floating Toolbar)

    private func topInstructionBanner(in bounds: CGRect) -> some View {
        let fullPixelW = Int((bounds.width * viewModel.scaleFactor).rounded())
        let fullPixelH = Int((bounds.height * viewModel.scaleFactor).rounded())

        return HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: isHoveringFullScreenButton ? "rectangle.inset.filled" : "viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DesignTokens.SemanticColor.accentCyan)

                Text(
                    isHoveringFullScreenButton
                        ? "全屏高亮预览 (\(fullPixelW) × \(fullPixelH) px) · 单击立即截取整个屏幕"
                        : (viewModel.hoveredWindow != nil
                            ? "单击直接截取高亮窗口 · 按住拖拽自由框选区域"
                            : "移动鼠标智能识别窗口 · 按住拖拽自由框选 (Shift 正方形)")
                )
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
            }

            Rectangle()
                .fill(Color.white.opacity(0.20))
                .frame(width: 1, height: 18)

            Button {
                captureFullScreenImmediately()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "rectangle.inset.filled")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("一键截取全屏")
                        .font(.system(size: 12, weight: .semibold))
                    Text("↵")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 1)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.22))
                        )
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: isHoveringFullScreenButton
                                    ? [DesignTokens.SemanticColor.accentCyan, Color.accentColor]
                                    : [DesignTokens.SemanticColor.accentCyan.opacity(0.32), Color.accentColor.opacity(0.38)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                )
                .overlay(
                    Capsule()
                        .strokeBorder(
                            DesignTokens.SemanticColor.accentCyan.opacity(isHoveringFullScreenButton ? 0.95 : 0.65),
                            lineWidth: 1.0
                        )
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHoveringFullScreenButton = hovering
                if hovering {
                    viewModel.hoveredWindow = nil
                    NSCursor.pointingHand.set()
                } else if !isHoveringTopHUD {
                    NSCursor.crosshair.set()
                }
            }

            Button {
                featureToggles.screenshotPlayShutterSound.toggle()
                if featureToggles.screenshotPlayShutterSound {
                    ShutterSoundEngine.shared.play(toggles: featureToggles)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(
                        systemName: featureToggles.screenshotPlayShutterSound
                            ? "speaker.wave.2.fill"
                            : "speaker.slash.fill"
                    )
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(
                        featureToggles.screenshotPlayShutterSound
                            ? DesignTokens.SemanticColor.accentCyan
                            : Color.white.opacity(0.45)
                    )

                    Text(
                        featureToggles.screenshotPlayShutterSound
                            ? featureToggles.activeShutterSoundDisplayTitle
                            : "静音"
                    )
                    .font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(Color.white.opacity(featureToggles.screenshotPlayShutterSound ? 0.90 : 0.55))
                .padding(.horizontal, 8.5)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.11))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(featureToggles.screenshotPlayShutterSound ? "点击关闭截图声音（可在设置中切换名机快门音效）" : "点击开启截图快门音效")
            .onHover { hovering in
                if hovering {
                    NSCursor.pointingHand.set()
                } else if !isHoveringFullScreenButton {
                    NSCursor.crosshair.set()
                }
            }

            Button {
                onCancel()
            } label: {
                HStack(spacing: 3.5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                    Text("ESC")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(Color.white.opacity(0.82))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                if hovering {
                    NSCursor.pointingHand.set()
                } else if !isHoveringFullScreenButton {
                    NSCursor.crosshair.set()
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 6.5)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.82))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.45), radius: 12, x: 0, y: 5)
        .onHover { hovering in
            isHoveringTopHUD = hovering
            if hovering {
                viewModel.hoveredWindow = nil
            } else {
                isHoveringFullScreenButton = false
                NSCursor.crosshair.set()
            }
        }
        .position(x: bounds.midX, y: viewModel.topBannerCenterY)
    }

    private func captureProtectionBadge(_ hint: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "eye.slash.fill")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(DesignTokens.SemanticColor.accentCyan)
            Text(hint)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(0.78)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
        .allowsHitTesting(false)
    }

    private func selectionDimensionsBadge(for rect: CGRect, in bounds: CGRect) -> some View {
        let pixelW = Int((rect.width * viewModel.scaleFactor).rounded())
        let pixelH = Int((rect.height * viewModel.scaleFactor).rounded())
        let labelText: String = {
            if viewModel.phase == .hoveringWindows, let win = viewModel.hoveredWindow {
                return "\(win.displayLabel) · 单击截取"
            }
            return "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded())) pt (\(pixelW) × \(pixelH) px)"
        }()

        let minSafeBadgeY = viewModel.topSafeInset + 22
        let badgeY = rect.minY >= (viewModel.topSafeInset + 36)
            ? (rect.minY - 16)
            : min(bounds.height - 20, max(minSafeBadgeY, rect.minY + 20))
        let badgeX = min(max(130, rect.minX + 120), bounds.width - 130)

        return Text(labelText)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.78))
            )
            .overlay(
                Capsule()
                    .strokeBorder(DesignTokens.SemanticColor.accentCyan.opacity(0.65), lineWidth: 1)
            )
            .position(x: badgeX, y: badgeY)
            .allowsHitTesting(false)
    }

    private func magnifierLoupeView(in bounds: CGRect) -> some View {
        let cursor = viewModel.cursorLocation
        let loupeSize: CGFloat = 106
        let offsetX: CGFloat = (cursor.x + loupeSize + 28 < bounds.width) ? 68 : -68
        let offsetY: CGFloat = (cursor.y + loupeSize + 44 < bounds.height) ? 74 : -74

        let sampleRadiusPt: CGFloat = 14
        let appKitCrop = viewModel.appKitScreenRect(
            fromLocalTopLeft: CGRect(
                x: cursor.x - sampleRadiusPt,
                y: cursor.y - sampleRadiusPt,
                width: sampleRadiusPt * 2,
                height: sampleRadiusPt * 2
            )
        )
        let pxRect = ScreenshotSelectionGeometry.cropPixelRect(
            for: appKitCrop,
            screenFrameInAppKit: viewModel.screenFrame,
            imagePixelWidth: viewModel.frozenImage.width,
            imagePixelHeight: viewModel.frozenImage.height
        )
        let patchImage = ScreenshotRenderer.cropImage(viewModel.frozenImage, toPixelRect: pxRect)

        return VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(Color.black)
                    .frame(width: loupeSize, height: loupeSize)

                if let patchImage {
                    Image(nsImage: ScreenshotRenderer.makeNSImage(from: patchImage, pointSize: CGSize(width: loupeSize, height: loupeSize)))
                        .resizable()
                        .interpolation(.none)
                        .frame(width: loupeSize, height: loupeSize)
                        .clipShape(Circle())
                }

                Path { path in
                    path.move(to: CGPoint(x: loupeSize * 0.5, y: 0))
                    path.addLine(to: CGPoint(x: loupeSize * 0.5, y: loupeSize))
                    path.move(to: CGPoint(x: 0, y: loupeSize * 0.5))
                    path.addLine(to: CGPoint(x: loupeSize, y: loupeSize * 0.5))
                }
                .stroke(DesignTokens.SemanticColor.accentCyan.opacity(0.85), lineWidth: 1.0)
                .frame(width: loupeSize, height: loupeSize)

                Circle()
                    .strokeBorder(Color.white.opacity(0.9), lineWidth: 2.0)
                    .frame(width: loupeSize, height: loupeSize)
            }
            .shadow(color: .black.opacity(0.55), radius: 10, x: 0, y: 4)

            Text("X:\(Int(cursor.x.rounded())) Y:\(Int(cursor.y.rounded()))")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.78))
                )
        }
        .position(x: cursor.x + offsetX, y: cursor.y + offsetY)
        .allowsHitTesting(false)
    }

    private func confirmedSelectionToolbar(for rect: CGRect, in bounds: CGRect) -> some View {
        let estimatedWidth: CGFloat = 396
        let estimatedHeight: CGFloat = 40
        let barLeft = min(max(12, rect.maxX - estimatedWidth), max(12, bounds.width - estimatedWidth - 12))
        let minSafeTop = viewModel.topSafeInset + 10
        let barTop: CGFloat = {
            if rect.maxY + 10 + estimatedHeight <= bounds.height - 8 {
                return rect.maxY + 10
            }
            if rect.minY - 10 - estimatedHeight >= minSafeTop {
                return rect.minY - 10 - estimatedHeight
            }
            return max(minSafeTop, min(bounds.height - estimatedHeight - 16, rect.maxY - estimatedHeight - 12))
        }()

        return HStack(spacing: 6) {
            OverlayToolbarButton(
                symbolName: "pencil.and.outline",
                title: "编辑标注",
                tint: DesignTokens.SemanticColor.accentCyan,
                isProminent: false
            ) {
                if let result = viewModel.makeCroppedCaptureResult(forLocalTopLeftRect: rect) {
                    onOpenEditor(result)
                }
            }

            OverlayToolbarButton(
                symbolName: "pin.fill",
                title: "贴在屏幕",
                tint: .white,
                isProminent: false
            ) {
                if let result = viewModel.makeCroppedCaptureResult(forLocalTopLeftRect: rect) {
                    onPinToScreen(result)
                }
            }

            OverlayToolbarButton(
                symbolName: "square.and.arrow.down",
                title: "保存",
                tint: .white,
                isProminent: false
            ) {
                if let result = viewModel.makeCroppedCaptureResult(forLocalTopLeftRect: rect) {
                    onSaveToDesktop(result)
                }
            }

            Divider()
                .frame(height: 18)
                .opacity(0.28)

            OverlayToolbarButton(
                symbolName: "xmark",
                title: "取消",
                tint: DesignTokens.SemanticColor.danger,
                isProminent: false
            ) {
                onCancel()
            }

            OverlayToolbarButton(
                symbolName: "checkmark",
                title: "复制并完成",
                tint: .white,
                isProminent: true
            ) {
                if let result = viewModel.makeCroppedCaptureResult(forLocalTopLeftRect: rect) {
                    onFinishWithDefaultAction(result)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.84))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
        )
        .shadow(color: .black.opacity(0.5), radius: 14, x: 0, y: 6)
        .fixedSize()
        .contentShape(Capsule())
        .onHover { hovering in
            isHoveringToolbar = hovering
            if hovering {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.crosshair.set()
            }
        }
        // Use explicit top-leading offset instead of `.position(...)` so the toolbar's hit-test frame
        // never expands to full-screen and never races with the underlying canvas DragGesture!
        .offset(x: barLeft, y: barTop)
    }

    private func drawResizeHandles(for rect: CGRect, in context: inout GraphicsContext) {
        let handlePoints = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.midX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.midY),
            CGPoint(x: rect.maxX, y: rect.midY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.midX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY)
        ]
        for pt in handlePoints {
            let dot = CGRect(x: pt.x - 4, y: pt.y - 4, width: 8, height: 8)
            context.fill(Path(ellipseIn: dot), with: .color(.white))
            context.stroke(
                Path(ellipseIn: dot),
                with: .color(DesignTokens.SemanticColor.accentCyan),
                lineWidth: 1.6
            )
        }
    }
}

private struct OverlayToolbarButton: View {
    let symbolName: String
    let title: String
    let tint: Color
    let isProminent: Bool
    let action: () -> Void

    @State private var isHovered: Bool = false
    @State private var isPressed: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbolName)
                .font(.system(size: 11, weight: .semibold))
            Text(title)
                .font(.system(size: 11.5, weight: isProminent ? .semibold : .medium))
                .lineLimit(1)
        }
        .foregroundStyle(isProminent ? Color.white : tint)
        .padding(.horizontal, isProminent ? 12 : 9)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(
                    isProminent
                        ? (isPressed ? Color.accentColor.opacity(0.82) : (isHovered ? Color.accentColor.opacity(0.92) : Color.accentColor))
                        : (isPressed ? Color.white.opacity(0.24) : (isHovered ? Color.white.opacity(0.18) : Color.white.opacity(0.10)))
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        // High-priority zero-distance DragGesture guarantees reliable 1st-click execution even if the
        // user's cursor jitters slightly between mouseDown and mouseUp on a trackpad or mouse.
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !isPressed { isPressed = true }
                }
                .onEnded { value in
                    isPressed = false
                    if hypot(value.translation.width, value.translation.height) <= 28 {
                        action()
                    }
                }
        )
    }
}
