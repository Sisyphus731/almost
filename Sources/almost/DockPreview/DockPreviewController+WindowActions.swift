import AppKit
import CoreGraphics
import Foundation

extension DockPreviewController {
    // MARK: - Four Window Operations

    /// 1. **Click Card to Open / Restore / Toggle Minimize**:
    /// Only minimizes the clicked window if it was ALREADY the #1 topmost visible window on screen before hover started
    /// AND is still the #1 topmost visible window right now.
    /// In all other cases (when the window is covered behind another window, in the background, or minimized),
    /// brings the window to the very front ("显示到台前") and closes the preview panel.
    public func activateWindow(_ item: DockWindowItem) {
        featureToggles.recordDockPreviewAction()
        if let customActivateHandler {
            _ = customActivateHandler(item)
        } else if enableSystemSideEffects {
            let wasAlreadyTopmostAtHoverStart = (topmostAppPIDAtHoverStart == item.pid)
                && (topmostWindowIDAtHoverStart == item.windowID)
            let isStillTopmostNow = !item.isMinimized && windowEnumerator.isWindowCurrentlyFrontmostKey(item)
            if wasAlreadyTopmostAtHoverStart && isStillTopmostNow {
                _ = windowEnumerator.toggleMinimizeWindow(item)
                topmostAppPIDAtHoverStart = nil
                topmostWindowIDAtHoverStart = nil
                hoverMonitor.notifyWindowMinimized(pid: item.pid)
            } else {
                _ = windowEnumerator.activateWindow(item)
                topmostAppPIDAtHoverStart = item.pid
                topmostWindowIDAtHoverStart = item.windowID
                lastWorkspaceActivePID = item.pid
                lastWorkspaceActivationTime = ProcessInfo.processInfo.systemUptime
                hoverMonitor.notifyExternalAppActivated(pid: item.pid)
            }
        } else {
            _ = windowEnumerator.activateWindow(item)
        }
        hidePanel()
    }

    /// Returns `true` ONLY if `pid` was already the active frontmost application before the click (not just activated
    /// milliseconds ago by `Dock.app`), owns the #1 topmost visible standard layer-0 window on the screen,
    /// and has a visible window on the active Space.
    public func isAppFrontmostWithVisibleActiveSpaceWindow(pid: pid_t) -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              windowEnumerator.topmostOnScreenLayer0Window()?.pid == pid
        else {
            return false
        }
        // If this app was just activated within the last 0.30s (e.g. by Dock.app on mouse-down), it was NOT already frontmost before the click!
        if lastWorkspaceActivePID == pid,
           (ProcessInfo.processInfo.systemUptime - lastWorkspaceActivationTime) < 0.30 {
            return false
        }
        let appWindows = (activeTile?.pid == pid && !windows.isEmpty)
            ? windows
            : windowEnumerator.enumerateWindows(for: pid)
        return appWindows.contains { !$0.isMinimized && $0.isOnScreen }
    }

    /// Handles clicking a running app's icon in the macOS Dock to toggle between Bringing to Front and Minimizing:
    /// - If `wasFrontmostWithVisibleWindow` was true before the click (the app was already at the very front of the screen),
    ///   minimizes the app's active-Space visible window(s) to the Dock.
    /// - If the app was covered behind another app or minimized, brings its window(s) to the very front ("显示到台前").
    public func handleDockTileClickToggle(
        for tile: DockTileItem,
        wasFrontmostWithVisibleWindow: Bool
    ) {
        guard enableSystemSideEffects else { return }
        let liveWindows = windowEnumerator.enumerateWindows(
            for: tile.pid,
            appName: tile.appName,
            bundleIdentifier: tile.bundleIdentifier,
            appIcon: tile.appIcon
        )
        guard !liveWindows.isEmpty else { return }

        if wasFrontmostWithVisibleWindow {
            let visibleOnActiveSpace = liveWindows.filter { !$0.isMinimized && $0.isOnScreen }
            if let primaryVisible = visibleOnActiveSpace.first {
                featureToggles.recordDockPreviewAction()
                _ = windowEnumerator.toggleMinimizeWindow(primaryVisible)
                topmostAppPIDAtHoverStart = nil
                topmostWindowIDAtHoverStart = nil
                hoverMonitor.notifyWindowMinimized(pid: tile.pid)
            }
        } else {
            // The app was NOT at the very front before the click (either covered behind another app or minimized):
            // bring its active-space visible window to the very front, or unminimize its minimized window!
            let targetToBringFront = liveWindows.first(where: { !$0.isMinimized && $0.isOnScreen })
                ?? liveWindows.first(where: { $0.isMinimized })
                ?? liveWindows.first
            if let targetToBringFront {
                featureToggles.recordDockPreviewAction()
                _ = windowEnumerator.activateWindow(targetToBringFront)
                topmostAppPIDAtHoverStart = tile.pid
                topmostWindowIDAtHoverStart = targetToBringFront.windowID
                lastWorkspaceActivePID = tile.pid
                lastWorkspaceActivationTime = ProcessInfo.processInfo.systemUptime
                hoverMonitor.notifyExternalAppActivated(pid: tile.pid)
            }
        }
    }

    public func refreshVisibleHoverWindows() {
        guard isPanelVisible, case let .singleAppHover(tile) = displayMode else { return }
        let updated = windowEnumerator.enumerateWindows(
            for: tile.pid,
            appName: tile.appName,
            bundleIdentifier: tile.bundleIdentifier,
            appIcon: tile.appIcon
        )
        guard !updated.isEmpty else {
            hidePanel()
            return
        }
        windows = updated
        startThumbnailCapture(for: updated)
    }

    /// Handles `⌘M` (`Command + M`) while the Dock preview panel is visible:
    /// - If `almost` itself happens to be the active app (`NSApp.isActive`), forwards `⌘M` to toggle minimize on the
    ///   hovered window card (or the primary visible window in the preview panel) so `⌘M` never conflicts.
    /// - Otherwise, schedules a non-intrusive state refresh after the frontmost app processes native `⌘M`.
    public func handleCommandMWhilePreviewVisible() {
        guard isPanelVisible else { return }
        if NSApp.isActive {
            let target = windows.first(where: { $0.windowID == hoveredWindowID })
                ?? windows.first(where: { !$0.isMinimized && $0.isOnScreen })
                ?? windows.first
            if let target {
                toggleMinimizeWindow(target)
                return
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            self?.refreshVisibleHoverWindows()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.refreshVisibleHoverWindows()
        }
    }

    public func toggleMinimizeWindow(_ item: DockWindowItem) {
        featureToggles.recordDockPreviewAction()
        let updatedMinimized: Bool
        if let customMinimizeHandler, let result = customMinimizeHandler(item) {
            updatedMinimized = result
        } else if let result = windowEnumerator.toggleMinimizeWindow(item) {
            updatedMinimized = result
        } else {
            updatedMinimized = !item.isMinimized
        }

        let updatedItem = item.withMinimized(updatedMinimized)
        replaceWindowInState(updatedItem)
    }

    public func toggleMaximizeWindow(_ item: DockWindowItem) {
        featureToggles.recordDockPreviewAction()
        let primaryHeight = DockPreviewLayoutCalculator.primaryScreenHeight()
        let result: (success: Bool, isNowMaximized: Bool, newAXFrame: CGRect?)
        if let customMaximizeHandler {
            let r = customMaximizeHandler(item)
            result = (r.0, r.1, r.2)
        } else {
            result = windowEnumerator.toggleMaximizeWindow(item)
        }

        let targetMaximized = result.success ? result.isNowMaximized : !item.isMaximized
        let newAX = result.newAXFrame ?? item.axFrame
        let newAppKit = DockPreviewLayoutCalculator.appKitRect(
            fromAX: newAX,
            primaryScreenHeight: primaryHeight
        )
        let updatedItem = item
            .withMinimized(false)
            .withMaximized(targetMaximized, newAXFrame: newAX, newAppKitFrame: newAppKit)
        replaceWindowInState(updatedItem)
    }

    public func closeWindow(_ item: DockWindowItem) {
        let didClose: Bool
        if let customCloseHandler {
            didClose = customCloseHandler(item)
        } else {
            didClose = windowEnumerator.closeWindow(item)
        }
        guard didClose else { return }
        featureToggles.recordDockPreviewAction()

        thumbnailCapture.removeCachedThumbnail(for: item.windowID)
        thumbnails.removeValue(forKey: item.windowID)
        windows.removeAll { $0.windowID == item.windowID }

        appGroups = appGroups.compactMap { group in
            var copy = group
            copy.windows.removeAll { $0.windowID == item.windowID }
            return copy.windows.isEmpty ? nil : copy
        }

        if hoveredWindowID == item.windowID {
            hoveredWindowID = nil
        }

        if windows.isEmpty {
            hidePanel()
        } else {
            recalculatePanelFrameAfterWindowRemoval()
        }
    }

}
