import AppKit
import CoreGraphics
import Darwin
import Foundation
import ScreenCaptureKit

// MARK: - 1. Screen Freeze & Window Enumeration Engine

public enum ScreenshotScreenCapturer {
    private typealias CGDisplayCreateImageFn = @convention(c) (CGDirectDisplayID) -> Unmanaged<CGImage>?

    private static let cgDisplayCreateImageFn: CGDisplayCreateImageFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGDisplayCreateImage") else {
            return nil
        }
        return unsafeBitCast(sym, to: CGDisplayCreateImageFn.self)
    }()

    public static func displayID(for screen: NSScreen) -> CGDirectDisplayID {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
            ?? CGMainDisplayID()
    }

    /// Captures a high-resolution full-screen `CGImage` of `displayID` using `ScreenCaptureKit`
    /// (`SCScreenshotManager.captureImage`) with an instant CoreGraphics display fallback.
    /// Important: `DockPreviewPanel` (and pinned reference windows) are intentionally INCLUDED in the capture
    /// so the user can screenshot the bottom Dock preview window without it disappearing.
    public static func captureFrozenScreen(
        displayID targetDisplayID: CGDirectDisplayID,
        screenSize: CGSize,
        scaleFactor: CGFloat,
        excludedWindowIDs: Set<CGWindowID> = []
    ) async -> CGImage? {
        let scale = max(1.0, scaleFactor)
        let config = SCStreamConfiguration()
        config.width = max(1, Int((screenSize.width * scale).rounded()))
        config.height = max(1, Int((screenSize.height * scale).rounded()))
        config.showsCursor = false

        if excludedWindowIDs.isEmpty, let cached = cachedDisplay(targetDisplayID) {
            if let image = await captureImage(SCContentFilter(display: cached, excludingWindows: []), config) {
                return image
            }
        }

        if let shareable = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
           let scDisplay = shareable.displays.first(where: { $0.displayID == targetDisplayID }) ?? shareable.displays.first {
            ScreenshotLatencyTrace.mark("shareable")
            storeDisplays(shareable.displays)
            let excluded = shareable.windows.filter { excludedWindowIDs.contains($0.windowID) }
            if let image = await captureImage(SCContentFilter(display: scDisplay, excludingWindows: excluded), config) {
                return image
            }
        }

        if let fallbackImage = captureDisplaySynchronously(displayID: targetDisplayID) {
            return fallbackImage
        }

        return nil
    }

    private static let displayCacheLock = NSLock()
    nonisolated(unsafe) private static var displayCache: [CGDirectDisplayID: SCDisplay] = [:]

    private static func cachedDisplay(_ id: CGDirectDisplayID) -> SCDisplay? {
        displayCacheLock.lock()
        defer { displayCacheLock.unlock() }
        return displayCache[id]
    }

    private static func storeDisplays(_ displays: [SCDisplay]) {
        displayCacheLock.lock()
        displayCache = Dictionary(displays.map { ($0.displayID, $0) }, uniquingKeysWith: { first, _ in first })
        displayCacheLock.unlock()
    }

    public static func invalidateDisplayCache() {
        displayCacheLock.lock()
        displayCache = [:]
        displayCacheLock.unlock()
    }

    public static func prewarmDisplayCache() async {
        guard let shareable = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else {
            return
        }
        storeDisplays(shareable.displays)
        guard let display = shareable.displays.first else { return }
        let config = SCStreamConfiguration()
        config.width = 16
        config.height = 16
        config.showsCursor = false
        _ = try? await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, excludingWindows: []),
            configuration: config
        )
    }

    private static func captureImage(_ filter: SCContentFilter, _ config: SCStreamConfiguration) async -> CGImage? {
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
              image.width > 1,
              image.height > 1
        else {
            return nil
        }
        ScreenshotLatencyTrace.mark("capture")
        return image
    }

    public static func captureDisplaySynchronously(displayID: CGDirectDisplayID) -> CGImage? {
        guard let fn = cgDisplayCreateImageFn,
              let unmanaged = fn(displayID)
        else {
            return nil
        }
        return unmanaged.takeRetainedValue()
    }

    private typealias CGSConnectionID = UInt32
    private typealias CGSCaptureWindowListFn = @convention(c) (
        CGSConnectionID,
        UnsafeMutablePointer<UInt32>,
        UInt32,
        UInt32
    ) -> Unmanaged<CFArray>?

    private static let cgsMainConnectionID: CGSConnectionID = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSMainConnectionID") else {
            return 0
        }
        return unsafeBitCast(sym, to: (@convention(c) () -> CGSConnectionID).self)()
    }()

    private static let cgsCaptureWindowListFn: CGSCaptureWindowListFn? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSHWCaptureWindowList") else {
            return nil
        }
        return unsafeBitCast(sym, to: CGSCaptureWindowListFn.self)
    }()

    public static func captureStandaloneWindow(windowID: CGWindowID) -> CGImage? {
        guard windowID != 0,
              windowID < 900_000, // Synthetic fallback IDs start at 900_000+ and have no WindowServer backing store.
              cgsMainConnectionID != 0,
              let captureFn = cgsCaptureWindowListFn
        else {
            return nil
        }
        var wid = UInt32(windowID)
        // CGSWindowCaptureOptions: ignoreGlobalClipShape (1<<11) | bestResolution (1<<8) for crisp shadowless capture.
        let options: UInt32 = (1 << 11) | (1 << 8)
        guard let array = captureFn(cgsMainConnectionID, &wid, 1, options)?.takeRetainedValue(),
              CFArrayGetCount(array) > 0,
              let rawPtr = CFArrayGetValueAtIndex(array, 0)
        else {
            return nil
        }
        let cfObj = unsafeBitCast(rawPtr, to: CFTypeRef.self)
        guard CFGetTypeID(cfObj) == CGImage.typeID else { return nil }
        let img = unsafeBitCast(rawPtr, to: CGImage.self)
        guard img.width > 1, img.height > 1 else { return nil }
        return ScreenshotRenderer.createOwnedBitmapCopy(of: img)
    }

    /// Detects oversized off-screen-sprawling floating overlay shells (`layer > 0`, e.g. ChatGPT's
    /// invisible `1138×2549` companion canvas) that must never hijack window hover/click selection.
    public static func isPhantomFloatingOverlayBounds(
        _ cgBounds: CGRect,
        layer: Int,
        screenFrame: CGRect
    ) -> Bool {
        guard layer > 0 else { return false }
        return cgBounds.width > screenFrame.width * 1.18 || cgBounds.height > screenFrame.height * 1.18
    }

    /// Validates that a standalone window buffer (`CGSHWCaptureWindowList`) contains real visible pixels
    /// and matches the expected on-screen aspect ratio before accepting it over a frozen-screen crop.
    public static func isUsableStandaloneWindowCapture(
        _ image: CGImage,
        expectedPointSize: CGSize
    ) -> Bool {
        guard ScreenshotRenderer.hasMeaningfulVisibleContent(image, minimumVisibleRatio: 0.03) else {
            return false
        }
        guard expectedPointSize.width >= 8, expectedPointSize.height >= 8 else {
            return true
        }
        let imgAspect = Double(image.width) / Double(max(1, image.height))
        let expAspect = Double(expectedPointSize.width) / Double(max(1, expectedPointSize.height))
        let ratio = max(imgAspect / max(0.01, expAspect), expAspect / max(0.01, imgAspect))
        return ratio <= 1.25
    }

    /// Returns `true` when another visible window (such as an attached macOS modal sheet like
    /// "验证成功 🎉", alert dialog, popover, dropdown menu, or XPC Open/Save sheet) sits in front
    /// of `targetWindow` and overlaps its bounds. When `true`, single-window capture MUST crop
    /// the WYSIWYG `frozenImage` rather than calling single-ID `CGSHWCaptureWindowList` (which
    /// only captures the parent backing store and would erase the attached sheet/dialog!).
    public static func hasOverlappingFrontOverlay(
        for targetWindow: ScreenshotCapturableWindow,
        in orderedWindows: [ScreenshotCapturableWindow]
    ) -> Bool {
        guard let targetIndex = orderedWindows.firstIndex(where: { $0.windowID == targetWindow.windowID }) else {
            return false
        }
        for candidate in orderedWindows[0..<targetIndex] {
            let overlap = candidate.appKitFrame.intersection(targetWindow.appKitFrame)
            guard !overlap.isNull, overlap.width >= 16, overlap.height >= 16 else { continue }
            // Same-app child window / modal sheet / popover / alert
            if candidate.ownerPID == targetWindow.ownerPID {
                return true
            }
            // Cross-process system sheet / XPC panel predominantly contained inside the parent window
            let candArea = max(1.0, candidate.appKitFrame.width * candidate.appKitFrame.height)
            let overlapArea = overlap.width * overlap.height
            if overlapArea / candArea >= 0.65 {
                return true
            }
        }
        return false
    }

    /// Queries WindowServer directly for any on-screen sheet, modal dialog, popover, or menu
    /// (including `layer > 8` modal/popup layers or compact `< 48pt` sheets not in `capturableWindows`)
    /// sitting in front of `targetWindowID` within `targetCGBounds`.
    public static func hasLiveAttachedOverlay(
        over targetWindowID: CGWindowID,
        ownerPID: pid_t,
        targetCGBounds: CGRect,
        screenFrame: CGRect
    ) -> Bool {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for entry in rawList {
            guard let wid = entry[kCGWindowNumber as String] as? CGWindowID else { continue }
            if wid == targetWindowID {
                return false
            }
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID else { continue }
            let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
            // Covers normal (0), floating (3), modalPanel (8), status (25), popUpMenu (101)
            guard layer >= 0 && layer <= 102 else { continue }
            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.05 else { continue }
            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let cgBounds = CGRect(dictionaryRepresentation: boundsDict),
                  cgBounds.width >= 24,
                  cgBounds.height >= 24
            else {
                continue
            }
            if layer > 0 && isPhantomFloatingOverlayBounds(cgBounds, layer: layer, screenFrame: screenFrame) {
                continue
            }
            let overlap = cgBounds.intersection(targetCGBounds)
            guard !overlap.isNull, overlap.width >= 16, overlap.height >= 16 else { continue }

            let isSameAppOverlay = (pid == ownerPID)
            let candArea = max(1.0, cgBounds.width * cgBounds.height)
            let isContainedChildOverlay = (overlap.width * overlap.height) / candArea >= 0.65
            guard isSameAppOverlay || isContainedChildOverlay else { continue }

            // Ignore invisible transparent floating shells
            if layer > 0,
               let probe = captureStandaloneWindow(windowID: wid),
               !ScreenshotRenderer.hasMeaningfulVisibleContent(probe, minimumVisibleRatio: 0.05) {
                continue
            }
            return true
        }
        return false
    }

    public static func enumerateCapturableWindows(
        on screenFrame: CGRect,
        primaryScreenHeight: CGFloat? = nil,
        excludedWindowIDs: Set<CGWindowID> = []
    ) -> [ScreenshotCapturableWindow] {
        let primaryH = primaryScreenHeight
            ?? NSScreen.screens.first?.frame.height
            ?? screenFrame.height

        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let dockPreviewWID = DockPreviewController.shared.panelWindowID
        let menuPanelWID = StatusItemController.shared?.panelWindowID
        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))
        var results: [ScreenshotCapturableWindow] = []
        var includedDockPreview = false
        var includedMenuPanel = false

        for entry in rawList {
            guard let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let windowID = entry[kCGWindowNumber as String] as? CGWindowID,
                  !excludedWindowIDs.contains(windowID)
            else {
                continue
            }

            let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
            let isDockPreviewWindow = (windowID == dockPreviewWID)
                || (ownerPID == ownPID && DockPreviewController.shared.isPanelVisible && layer == statusLayer && windowID != menuPanelWID)
            let isMenuPanelWindow = (windowID == menuPanelWID)
                || (ownerPID == ownPID && StatusItemController.shared?.isPanelVisible == true && layer == statusLayer && windowID != dockPreviewWID && !isDockPreviewWindow)

            if ownerPID == ownPID && !isDockPreviewWindow && !isMenuPanelWindow {
                // Allow normal almost windows (e.g. Settings window at layer 0), skip transient overlays
                guard layer == 0 else { continue }
            } else if !isDockPreviewWindow && !isMenuPanelWindow {
                // Keep standard application windows (layer 0) and floating utility panels (layer <= 8)
                guard layer >= 0 && layer <= 8 else { continue }
            }

            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.05 else { continue }

            guard let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let cgBounds = CGRect(dictionaryRepresentation: boundsDict),
                  cgBounds.width >= 48,
                  cgBounds.height >= 48
            else {
                continue
            }

            // Exclude phantom/transparent floating overlay shells (layer 1...8, e.g. ChatGPT companion
            // transparent canvases or hidden HUD overlays) so they never hijack hover/click selection
            // from real application windows underneath!
            if !isDockPreviewWindow && !isMenuPanelWindow && layer > 0 {
                if Self.isPhantomFloatingOverlayBounds(cgBounds, layer: layer, screenFrame: screenFrame) {
                    continue
                }
                if let probe = Self.captureStandaloneWindow(windowID: windowID),
                   !ScreenshotRenderer.hasMeaningfulVisibleContent(probe, minimumVisibleRatio: 0.05) {
                    continue
                }
            }

            let appKitFrame = CGRect(
                x: cgBounds.minX,
                y: primaryH - cgBounds.maxY,
                width: cgBounds.width,
                height: cgBounds.height
            )

            let clipped = appKitFrame.intersection(screenFrame)
            guard !clipped.isNull, clipped.width >= 48, clipped.height >= 48 else {
                continue
            }

            let ownerName = (entry[kCGWindowOwnerName as String] as? String) ?? "窗口"
            let rawTitle = (entry[kCGWindowName as String] as? String) ?? ""
            let title: String
            if isDockPreviewWindow {
                title = rawTitle.isEmpty ? "Dock 窗口预览" : rawTitle
                includedDockPreview = true
            } else if isMenuPanelWindow {
                title = rawTitle.isEmpty ? "almost 控制面板" : rawTitle
                includedMenuPanel = true
            } else {
                title = rawTitle
            }
            let sharingState = (entry[kCGWindowSharingState as String] as? Int) ?? Int(CGWindowSharingType.readOnly.rawValue)

            results.append(
                ScreenshotCapturableWindow(
                    windowID: windowID,
                    ownerPID: ownerPID,
                    ownerName: ownerName,
                    title: title,
                    appKitFrame: clipped,
                    cgBounds: cgBounds,
                    layer: layer,
                    isCaptureProtected: sharingState == Int(CGWindowSharingType.none.rawValue)
                )
            )
        }

        func insertFallbackPanel(windowID: CGWindowID, title: String, panelFrame: CGRect) {
            let clipped = panelFrame.intersection(screenFrame)
            guard !clipped.isNull, clipped.width >= 48, clipped.height >= 48 else { return }
            let cgBounds = CGRect(
                x: clipped.minX,
                y: primaryH - clipped.maxY,
                width: clipped.width,
                height: clipped.height
            )
            results.insert(
                ScreenshotCapturableWindow(
                    windowID: windowID,
                    ownerPID: ownPID,
                    ownerName: "almost",
                    title: title,
                    appKitFrame: clipped,
                    cgBounds: cgBounds,
                    layer: statusLayer
                ),
                at: 0
            )
        }

        // Fallback: if MenuBarFloatingPanel is visible on this screen and wasn't matched by ID yet,
        // insert it at the front so single-click window capture works on the menu bar panel too.
        if !includedMenuPanel,
           let statusController = StatusItemController.shared,
           statusController.isPanelVisible,
           let panelFrame = statusController.activePanelFrame {
            insertFallbackPanel(windowID: menuPanelWID ?? 999_992, title: "almost 控制面板", panelFrame: panelFrame)
        }

        // Fallback: if DockPreviewController has a visible panel on this screen that wasn't matched by ID yet,
        // insert it at the front so single-click window capture works on the Dock preview panel too.
        if !includedDockPreview,
           DockPreviewController.shared.isPanelVisible,
           let panelFrame = DockPreviewController.shared.activePanelFrame {
            insertFallbackPanel(windowID: dockPreviewWID ?? 999_991, title: "Dock 窗口预览", panelFrame: panelFrame)
        }

        return results
    }
}
