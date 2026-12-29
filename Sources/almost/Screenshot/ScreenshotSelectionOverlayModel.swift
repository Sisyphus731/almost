import AppKit
import Combine
import CoreGraphics
import Foundation

// MARK: - 2. Full-Screen Freeze Selection Overlay Window & ViewModel

public enum ScreenshotOverlayInteractionPhase: Equatable {
    case hoveringWindows
    case draggingRegion
    case confirmedSelection
}

public final class ScreenshotSelectionOverlayViewModel: ObservableObject {
    public let frozenImage: CGImage
    public let frozenNSImage: NSImage
    public let screenFrame: CGRect
    public let scaleFactor: CGFloat
    public let capturableWindows: [ScreenshotCapturableWindow]
    public let showMagnifierLoupe: Bool
    public let topSafeInset: CGFloat

    @Published public var phase: ScreenshotOverlayInteractionPhase = .hoveringWindows
    @Published public var cursorLocation: CGPoint = .zero
    @Published public var hoveredWindow: ScreenshotCapturableWindow?
    @Published public var selectionRect: CGRect = .zero

    public var topBannerCenterY: CGFloat {
        topSafeInset + 42
    }

    public var captureProtectionHint: String? {
        var names: [String] = []
        for window in capturableWindows where window.isCaptureProtected && !names.contains(window.ownerName) {
            names.append(window.ownerName)
        }
        guard !names.isEmpty else { return nil }
        return "「\(names.joined(separator: "」「"))」开启了防截屏保护，截出来会是空白"
    }

    /// Computes the top safe area inset (in points from the top edge of the screen) so top HUD elements
    /// never collide with the MacBook camera notch or menu bar.
    public static func resolveTopSafeInset(for screen: NSScreen?) -> CGFloat {
        guard let screen else { return 39 }
        let safeTop = screen.safeAreaInsets.top
        let menuBarTop = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        return max(safeTop, menuBarTop, 38)
    }

    public init(
        frozenImage: CGImage,
        screenFrame: CGRect,
        scaleFactor: CGFloat,
        capturableWindows: [ScreenshotCapturableWindow],
        showMagnifierLoupe: Bool = true,
        topSafeInset: CGFloat = 39
    ) {
        self.frozenImage = frozenImage
        self.frozenNSImage = ScreenshotRenderer.makeNSImage(from: frozenImage, pointSize: screenFrame.size)
        self.screenFrame = screenFrame
        self.scaleFactor = max(1.0, scaleFactor)
        self.capturableWindows = capturableWindows
        self.showMagnifierLoupe = showMagnifierLoupe
        self.topSafeInset = max(28, topSafeInset)
    }

    public func appKitScreenPoint(fromLocalTopLeft localPoint: CGPoint) -> CGPoint {
        CGPoint(
            x: screenFrame.minX + localPoint.x,
            y: screenFrame.maxY - localPoint.y
        )
    }

    public func localTopLeftRect(fromAppKitScreenRect appKitRect: CGRect) -> CGRect {
        CGRect(
            x: appKitRect.minX - screenFrame.minX,
            y: screenFrame.maxY - appKitRect.maxY,
            width: appKitRect.width,
            height: appKitRect.height
        )
    }

    public func appKitScreenRect(fromLocalTopLeft localRect: CGRect) -> CGRect {
        CGRect(
            x: screenFrame.minX + localRect.minX,
            y: screenFrame.maxY - localRect.maxY,
            width: localRect.width,
            height: localRect.height
        )
    }

    public func updateHover(localTopLeftPoint: CGPoint) {
        cursorLocation = localTopLeftPoint
        guard phase == .hoveringWindows else { return }
        let appKitPt = appKitScreenPoint(fromLocalTopLeft: localTopLeftPoint)
        hoveredWindow = ScreenshotSelectionGeometry.hitTestWindow(at: appKitPt, in: capturableWindows)
    }

    /// Crops the frozen full-screen `CGImage` to `targetLocalRect`:
    /// - Freeform rectangular region selections (`windowTitle == nil`) are kept as **exact sharp 90° rectangles**
    ///   (zero corner clipping, so dark region crops never show white/transparent corner wedges when pasted).
    /// - Single-click window captures (`windowTitle != nil`) capture the standalone window from WindowServer
    ///   (or preserve refracted `NSGlassEffectView` backdrop for `almost` glass panels).
    public func makeCroppedCaptureResult(
        forLocalTopLeftRect targetLocalRect: CGRect,
        windowTitle: String? = nil,
        windowID: CGWindowID? = nil
    ) -> ScreenshotCaptureResult? {
        let resolvedPointSize = CGSize(width: targetLocalRect.width.rounded(), height: targetLocalRect.height.rounded())

        let isAlmostGlassPanel = windowTitle.map {
            $0.contains("Dock 窗口预览") || $0.contains("almost 控制面板")
        } ?? false

        // For standard third-party/macOS single-window clicks, check whether any modal sheet, alert
        // (e.g. "验证成功 🎉"), popover, or child dialog sits on top of the window. If an overlay
        // is attached, ALWAYS crop the WYSIWYG frozen screen image so the sheet/dialog is never erased!
        let hasAttachedOverlay: Bool = {
            guard let windowID,
                  let targetWin = capturableWindows.first(where: { $0.windowID == windowID })
            else {
                return false
            }
            if ScreenshotScreenCapturer.hasOverlappingFrontOverlay(for: targetWin, in: capturableWindows) {
                return true
            }
            return ScreenshotScreenCapturer.hasLiveAttachedOverlay(
                over: windowID,
                ownerPID: targetWin.ownerPID,
                targetCGBounds: targetWin.cgBounds,
                screenFrame: screenFrame
            )
        }()

        // Otherwise capture the standalone window buffer directly so background windows never bleed
        // into corners—falling back to cropping `frozenImage` if empty/transparent or aspect-mismatched.
        if windowTitle != nil,
           !isAlmostGlassPanel,
           !hasAttachedOverlay,
           let windowID,
           let standalone = ScreenshotScreenCapturer.captureStandaloneWindow(windowID: windowID),
           ScreenshotScreenCapturer.isUsableStandaloneWindowCapture(standalone, expectedPointSize: resolvedPointSize) {
            return ScreenshotCaptureResult(
                cgImage: standalone,
                pointSize: resolvedPointSize,
                scaleFactor: scaleFactor,
                sourceMode: .interactive,
                windowTitle: windowTitle
            )
        }

        let appKitRect = appKitScreenRect(fromLocalTopLeft: targetLocalRect)
        let pixelRect = ScreenshotSelectionGeometry.cropPixelRect(
            for: appKitRect,
            screenFrameInAppKit: screenFrame,
            imagePixelWidth: frozenImage.width,
            imagePixelHeight: frozenImage.height
        )
        guard pixelRect.width >= 2, pixelRect.height >= 2,
              let cropped = ScreenshotRenderer.cropImage(frozenImage, toPixelRect: pixelRect)
        else {
            return nil
        }

        // IMPORTANT: Freeform rectangular region crops (`windowTitle == nil`) MUST stay sharp 90° rectangles (0pt radius)
        // so all 4 corners remain 100% opaque with zero white/transparent corner artifacts!
        let finalImage: CGImage
        if let windowTitle {
            let cornerRadiusPts: CGFloat = (
                windowTitle.contains("Dock 窗口预览") || windowTitle.contains("almost 控制面板")
            ) ? DockPreviewLayoutCalculator.panelCornerRadius : 12
            finalImage = ScreenshotRenderer.applyAppleRoundedCorners(
                to: cropped,
                pointSize: resolvedPointSize,
                cornerRadiusPoints: cornerRadiusPts
            )
        } else {
            finalImage = cropped
        }

        return ScreenshotCaptureResult(
            cgImage: finalImage,
            pointSize: resolvedPointSize,
            scaleFactor: scaleFactor,
            sourceMode: .interactive,
            windowTitle: windowTitle
        )
    }

    public func makeFullScreenCaptureResult() -> ScreenshotCaptureResult? {
        guard frozenImage.width >= 2, frozenImage.height >= 2 else {
            return nil
        }
        return ScreenshotCaptureResult(
            cgImage: ScreenshotRenderer.createOwnedBitmapCopy(of: frozenImage),
            pointSize: CGSize(width: screenFrame.width.rounded(), height: screenFrame.height.rounded()),
            scaleFactor: scaleFactor,
            sourceMode: .fullScreen,
            windowTitle: "全屏截图"
        )
    }
}

public final class ScreenshotSelectionOverlayWindow: NSPanel {
    public var onCancel: (() -> Void)?
    public var onConfirmDefault: (() -> Void)?

    public init(screen: NSScreen) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .screenSaver
        self.isOpaque = true
        self.backgroundColor = .black
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { true }

    override public func cancelOperation(_ sender: Any?) {
        onCancel?()
    }

    override public func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyCode == 53 { // ESC
            onCancel?()
            return true
        }
        if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            onConfirmDefault?()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override public func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // ESC
            onCancel?()
        } else if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            onConfirmDefault?()
        } else {
            super.keyDown(with: event)
        }
    }

    override public func rightMouseDown(with event: NSEvent) {
        onCancel?()
    }
}
