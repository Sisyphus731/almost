import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Frame Restoration Store for Maximize / Zoom Toggle

/// Remembers each window's pre-maximized frame (inspired by `DockPreviewFrameRestoration`)
/// so clicking the Maximize / Zoom button a second time restores the window's original position and size.
public final class DockWindowFrameRestorationStore {
    public static let shared = DockWindowFrameRestorationStore()

    private let lock = NSLock()
    private var originalAXFrames: [CGWindowID: CGRect] = [:]
    private var appliedMaximizedAXFrames: [CGWindowID: CGRect] = [:]

    public init() {}

    public static func isFrameMaximized(
        currentAXFrame: CGRect,
        screenVisibleAXFrame: CGRect,
        tolerance: CGFloat = 14.0
    ) -> Bool {
        guard !currentAXFrame.isEmpty, !screenVisibleAXFrame.isEmpty else { return false }
        return abs(currentAXFrame.minX - screenVisibleAXFrame.minX) <= tolerance
            && abs(currentAXFrame.minY - screenVisibleAXFrame.minY) <= tolerance
            && abs(currentAXFrame.width - screenVisibleAXFrame.width) <= tolerance
            && abs(currentAXFrame.height - screenVisibleAXFrame.height) <= tolerance
    }

    public func resolveToggleTargetFrame(
        for windowID: CGWindowID,
        currentAXFrame: CGRect,
        screenVisibleAXFrame: CGRect,
        tolerance: CGFloat = 14.0
    ) -> (targetAXFrame: CGRect, isRestoring: Bool) {
        lock.lock()
        defer { lock.unlock() }

        let expectedMax = appliedMaximizedAXFrames[windowID] ?? screenVisibleAXFrame
        let currentlyMaximized = Self.isFrameMaximized(
            currentAXFrame: currentAXFrame,
            screenVisibleAXFrame: expectedMax,
            tolerance: tolerance
        ) || Self.isFrameMaximized(
            currentAXFrame: currentAXFrame,
            screenVisibleAXFrame: screenVisibleAXFrame,
            tolerance: tolerance
        )

        if currentlyMaximized,
           let savedOriginal = originalAXFrames[windowID],
           savedOriginal.width >= 80,
           savedOriginal.height >= 60 {
            originalAXFrames.removeValue(forKey: windowID)
            appliedMaximizedAXFrames.removeValue(forKey: windowID)
            return (savedOriginal, true)
        } else {
            if currentAXFrame.width >= 80 && currentAXFrame.height >= 60 {
                originalAXFrames[windowID] = currentAXFrame
            }
            appliedMaximizedAXFrames[windowID] = screenVisibleAXFrame
            return (screenVisibleAXFrame, false)
        }
    }

    public func savedOriginalFrame(for windowID: CGWindowID) -> CGRect? {
        lock.lock()
        defer { lock.unlock() }
        return originalAXFrames[windowID]
    }

    public func clear(windowID: CGWindowID? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let windowID {
            originalAXFrames.removeValue(forKey: windowID)
            appliedMaximizedAXFrames.removeValue(forKey: windowID)
        } else {
            originalAXFrames.removeAll()
            appliedMaximizedAXFrames.removeAll()
        }
    }
}


extension DockWindowEnumerator {
    // MARK: - Four Core Window Operations

    @discardableResult
    public func activateWindow(_ item: DockWindowItem) -> Bool {
        if item.pid == ProcessInfo.processInfo.processIdentifier {
            if let ownWin = NSApp.windows.first(where: { $0.windowNumber == Int(item.windowID) }) {
                if ownWin.isMiniaturized {
                    ownWin.deminiaturize(nil)
                }
                NSApp.activate(ignoringOtherApps: true)
                ownWin.makeKeyAndOrderFront(nil)
                ownWin.orderFrontRegardless()
                return true
            }
        }

        let runningApp = NSRunningApplication(processIdentifier: item.pid)
        let axWin = resolveAXWindowElement(for: item)
        if let axWin {
            AXUIElementSetMessagingTimeout(axWin, Self.axMessagingTimeout)
            let currentlyMinimized = AXAttributeReader.copyBool(axWin, attribute: kAXMinimizedAttribute as String) ?? item.isMinimized
            if currentlyMinimized {
                _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
        }

        forceActivateAppAndFocusWindow(pid: item.pid, runningApp: runningApp, axWindow: axWin)

        return runningApp != nil
    }

    private func forceActivateAppAndFocusWindow(
        pid: pid_t,
        runningApp: NSRunningApplication?,
        axWindow: AXUIElement?
    ) {
        if runningApp?.isHidden == true {
            runningApp?.unhide()
        }

        if let axWindow {
            _ = AXUIElementSetAttributeValue(axWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
            _ = AXUIElementSetAttributeValue(axWindow, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            _ = AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
        }

        if AXIsProcessTrusted(), pid > 0 {
            let appElement = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(appElement, Self.axMessagingTimeout)
            _ = AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }

        // Combine .activateAllWindows (1 << 0) with .activateIgnoringOtherApps (1 << 1)
        let forceOptions = NSApplication.ActivationOptions(
            rawValue: NSApplication.ActivationOptions.activateAllWindows.rawValue | (1 << 1)
        )
        _ = runningApp?.activate(options: forceOptions)

        if let axWindow {
            _ = AXUIElementSetAttributeValue(axWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
            _ = AXUIElementSetAttributeValue(axWindow, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            _ = AXUIElementPerformAction(axWindow, kAXRaiseAction as CFString)
        }
    }

    public func topmostOnScreenLayer0Window(allowingOwnPID: Bool = false) -> (pid: pid_t, windowID: CGWindowID)? {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        for entry in rawList {
            let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0
            guard layer == 0,
                  let ownerPID = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let wid = entry[kCGWindowNumber as String] as? CGWindowID
            else {
                continue
            }
            if !allowingOwnPID && ownerPID == ownPID {
                continue
            }
            let alpha = (entry[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.05,
                  let boundsDict = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= 160,
                  bounds.height >= 100
            else {
                continue
            }
            return (ownerPID, wid)
        }
        return nil
    }

    public func isWindowCurrentlyFrontmostKey(_ item: DockWindowItem) -> Bool {
        guard !item.isMinimized,
              item.isOnScreen,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == item.pid
        else {
            return false
        }

        let allowOwn = (item.pid == ProcessInfo.processInfo.processIdentifier)
        guard let topmost = topmostOnScreenLayer0Window(allowingOwnPID: allowOwn) else {
            return false
        }
        return topmost.pid == item.pid && topmost.windowID == item.windowID
    }

    @discardableResult
    public func toggleMinimizeWindow(_ item: DockWindowItem) -> Bool? {
        if item.pid == ProcessInfo.processInfo.processIdentifier {
            guard let ownWin = NSApp.windows.first(where: { $0.windowNumber == Int(item.windowID) }) else {
                return nil
            }
            let target = !ownWin.isMiniaturized
            if target {
                ownWin.miniaturize(nil)
            } else {
                ownWin.deminiaturize(nil)
                ownWin.makeKeyAndOrderFront(nil)
            }
            return target
        }

        guard let axWin = resolveAXWindowElement(for: item) else {
            return nil
        }
        AXUIElementSetMessagingTimeout(axWin, Self.axMessagingTimeout)

        let currentMinimized = AXAttributeReader.copyBool(axWin, attribute: kAXMinimizedAttribute as String) ?? item.isMinimized
        let targetMinimized = !currentMinimized
        let cfBool: CFBoolean = targetMinimized ? kCFBooleanTrue : kCFBooleanFalse

        let status = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, cfBool)
        if status == .success {
            if !targetMinimized {
                // Activate and focus on restore so Apple's native `⌘M` immediately targets the restored window without conflict.
                let runningApp = NSRunningApplication(processIdentifier: item.pid)
                forceActivateAppAndFocusWindow(pid: item.pid, runningApp: runningApp, axWindow: axWin)
            }
            return targetMinimized
        }

        if targetMinimized,
           let minButton = AXAttributeReader.copyElement(axWin, attribute: kAXMinimizeButtonAttribute as String),
           AXUIElementPerformAction(minButton, kAXPressAction as CFString) == .success {
            return true
        }

        return nil
    }

    public func toggleMaximizeWindow(
        _ item: DockWindowItem,
        frameStore: DockWindowFrameRestorationStore = .shared
    ) -> (success: Bool, isNowMaximized: Bool, newAXFrame: CGRect?) {
        let primaryHeight = DockPreviewLayoutCalculator.primaryScreenHeight()
        let bestScreen = NSScreen.screens.max(by: { lhs, rhs in
            lhs.frame.intersection(item.appKitFrame).area < rhs.frame.intersection(item.appKitFrame).area
        }) ?? NSScreen.main ?? NSScreen.screens.first

        let visibleAppKitFrame = bestScreen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleAXFrame = DockPreviewLayoutCalculator.axRect(
            fromAppKit: visibleAppKitFrame,
            primaryScreenHeight: primaryHeight
        )

        if item.pid == ProcessInfo.processInfo.processIdentifier {
            guard let ownWin = NSApp.windows.first(where: { $0.windowNumber == Int(item.windowID) }) else {
                return (false, item.isMaximized, nil)
            }
            if ownWin.isMiniaturized {
                ownWin.deminiaturize(nil)
            }
            let currentAX = DockPreviewLayoutCalculator.axRect(fromAppKit: ownWin.frame, primaryScreenHeight: primaryHeight)
            let resolution = frameStore.resolveToggleTargetFrame(
                for: item.windowID,
                currentAXFrame: currentAX,
                screenVisibleAXFrame: visibleAXFrame
            )
            let targetAppKit = DockPreviewLayoutCalculator.appKitRect(
                fromAX: resolution.targetAXFrame,
                primaryScreenHeight: primaryHeight
            )
            ownWin.setFrame(targetAppKit, display: true, animate: true)
            return (true, !resolution.isRestoring, resolution.targetAXFrame)
        }

        guard let axWin = resolveAXWindowElement(for: item) else {
            return (false, item.isMaximized, nil)
        }
        AXUIElementSetMessagingTimeout(axWin, Self.axMessagingTimeout)

        // If minimized, unminimize and activate first so position/size or zoom button takes effect and ⌘M stays in sync
        let wasMinimized = (AXAttributeReader.copyBool(axWin, attribute: kAXMinimizedAttribute as String) == true) || item.isMinimized
        if wasMinimized {
            _ = AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        let runningApp = NSRunningApplication(processIdentifier: item.pid)
        forceActivateAppAndFocusWindow(pid: item.pid, runningApp: runningApp, axWindow: axWin)

        let liveOrigin = AXAttributeReader.copyPoint(axWin, attribute: kAXPositionAttribute as String) ?? item.axFrame.origin
        let liveSize = AXAttributeReader.copySize(axWin, attribute: kAXSizeAttribute as String) ?? item.axFrame.size
        let currentAXFrame = CGRect(origin: liveOrigin, size: liveSize)

        let resolution = frameStore.resolveToggleTargetFrame(
            for: item.windowID,
            currentAXFrame: currentAXFrame,
            screenVisibleAXFrame: visibleAXFrame
        )

        if Self.canSetFrame(on: axWin),
           Self.applyAXFrame(resolution.targetAXFrame, to: axWin) {
            _ = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
            return (true, !resolution.isRestoring, resolution.targetAXFrame)
        }

        if let zoomButton = AXAttributeReader.copyElement(axWin, attribute: kAXZoomButtonAttribute as String),
           AXUIElementPerformAction(zoomButton, kAXPressAction as CFString) == .success {
            _ = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
            let newPos = AXAttributeReader.copyPoint(axWin, attribute: kAXPositionAttribute as String) ?? resolution.targetAXFrame.origin
            let newSize = AXAttributeReader.copySize(axWin, attribute: kAXSizeAttribute as String) ?? resolution.targetAXFrame.size
            return (true, !item.isMaximized, CGRect(origin: newPos, size: newSize))
        }

        return (false, item.isMaximized, nil)
    }

    /// Returns `true` even if the window was already closed / ordered-out externally so the preview panel
    /// immediately evicts the stale card instead of leaving an unclosable ghost card.
    @discardableResult
    public func closeWindow(_ item: DockWindowItem) -> Bool {
        if item.pid == ProcessInfo.processInfo.processIdentifier {
            guard let ownWin = NSApp.windows.first(where: { $0.windowNumber == Int(item.windowID) }) else {
                DockWindowFrameRestorationStore.shared.clear(windowID: item.windowID)
                return true
            }
            ownWin.close()
            DockWindowFrameRestorationStore.shared.clear(windowID: item.windowID)
            return true
        }

        guard let axWin = resolveAXWindowElement(for: item) else {
            // If WindowServer confirms the window is no longer ordered-in and not minimized, it is already closed!
            if !Self.isWindowStillOpenInWindowServer(item.windowID) {
                DockWindowFrameRestorationStore.shared.clear(windowID: item.windowID)
                return true
            }
            return false
        }
        AXUIElementSetMessagingTimeout(axWin, Self.axMessagingTimeout)

        // If the window is in native fullscreen, exit fullscreen first so its close button is enabled
        if AXAttributeReader.copyBool(axWin, attribute: "AXFullScreen") == true {
            _ = AXUIElementSetAttributeValue(axWin, "AXFullScreen" as CFString, kCFBooleanFalse)
        }

        // Fallback for template-picker / modal AXDialog windows (e.g. Excel's "打开新的和最近使用的文件")
        for attr in [kAXCloseButtonAttribute as String, kAXCancelButtonAttribute as String] {
            if let button = AXAttributeReader.copyElement(axWin, attribute: attr) {
                AXUIElementSetMessagingTimeout(button, Self.axMessagingTimeout)
                let result = AXUIElementPerformAction(button, kAXPressAction as CFString)
                if result == .success || result == .cannotComplete {
                    DockWindowFrameRestorationStore.shared.clear(windowID: item.windowID)
                    return true
                }
            }
        }

        return !Self.isWindowStillOpenInWindowServer(item.windowID)
    }

    public static func isWindowStillOpenInWindowServer(_ windowID: CGWindowID) -> Bool {
        guard windowID != 0, windowID < Self.syntheticWindowIDBase else { return false }
        let meta = RawCGWindowDescriptor.queryWindowServerSpaceAndTags(windowID)
        let isMinimized = (meta.tags & RawCGWindowDescriptor.minimizedWindowTagBit) != 0
        return meta.isOrderedIn || (meta.onAnySpace && isMinimized)
    }

    // MARK: - AX Element Resolution & Attribute Helpers

    public func resolveAXWindowElement(for item: DockWindowItem) -> AXUIElement? {
        if let existing = item.axElement {
            var existingID: CGWindowID = 0
            if _AXUIElementGetWindow(existing, &existingID) == .success, existingID != 0 {
                // Verify the cached AXUIElement is still in the app's live AXWindows list or ordered-in
                if Self.isWindowStillOpenInWindowServer(existingID) {
                    return existing
                }
            } else {
                return existing
            }
        }
        guard AXIsProcessTrusted(), item.pid > 0 else { return nil }

        let appElement = AXUIElementCreateApplication(item.pid)
        AXUIElementSetMessagingTimeout(appElement, Self.axMessagingTimeout)

        let candidates = AXAttributeReader.windowCandidates(for: appElement)

        let hasRealTargetWindowID = item.windowID != 0 && item.windowID < Self.syntheticWindowIDBase
        var candidatesWithoutWindowID: [AXUIElement] = []

        for candidate in candidates {
            var winID: CGWindowID = 0
            if _AXUIElementGetWindow(candidate, &winID) == .success, winID != 0 {
                if winID == item.windowID {
                    return candidate
                }
                // Never allow a candidate with a KNOWN DIFFERENT CGWindowID to match `item` in fallback steps!
                if !hasRealTargetWindowID {
                    candidatesWithoutWindowID.append(candidate)
                }
            } else {
                candidatesWithoutWindowID.append(candidate)
            }
        }

        // 2. Fallback match ONLY among AX elements whose CGWindowID could not be resolved (or synthetic IDs)
        for candidate in candidatesWithoutWindowID {
            let title = AXAttributeReader.copyString(candidate, attribute: kAXTitleAttribute as String) ?? ""
            if !title.isEmpty && title == item.title {
                return candidate
            }
        }

        for candidate in candidatesWithoutWindowID {
            if let pos = AXAttributeReader.copyPoint(candidate, attribute: kAXPositionAttribute as String),
               let size = AXAttributeReader.copySize(candidate, attribute: kAXSizeAttribute as String) {
                let rect = CGRect(origin: pos, size: size)
                if Self.frameDistance(rect, item.axFrame) < 64 {
                    return candidate
                }
            }
        }

        return nil
    }

    private static func canSetFrame(on windowElement: AXUIElement) -> Bool {
        var posSettable = DarwinBoolean(false)
        var sizeSettable = DarwinBoolean(false)
        let posOk = AXUIElementIsAttributeSettable(windowElement, kAXPositionAttribute as CFString, &posSettable) == .success
        let sizeOk = AXUIElementIsAttributeSettable(windowElement, kAXSizeAttribute as CFString, &sizeSettable) == .success
        return posOk && sizeOk && posSettable.boolValue && sizeSettable.boolValue
    }

    private static func applyAXFrame(_ frame: CGRect, to windowElement: AXUIElement) -> Bool {
        var origin = frame.origin
        var size = frame.size
        guard let posVal = AXValueCreate(.cgPoint, &origin),
              let sizeVal = AXValueCreate(.cgSize, &size)
        else {
            return false
        }
        let s1 = AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        let s2 = AXUIElementSetAttributeValue(windowElement, kAXSizeAttribute as CFString, sizeVal)
        // Re-apply position after size because macOS clamps cross-display moves before resizing.
        _ = AXUIElementSetAttributeValue(windowElement, kAXPositionAttribute as CFString, posVal)
        return s1 == .success && s2 == .success
    }

}

private extension CGRect {
    var area: CGFloat {
        guard !isNull, !isEmpty else { return 0 }
        return width * height
    }
}
