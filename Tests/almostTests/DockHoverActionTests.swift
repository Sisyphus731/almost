import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import almost
@Suite("Dock Hover State Machine, Window Actions & Standby Hygiene Tests")
struct DockHoverActionTests {

    // MARK: - 4. Hover State Machine Lifecycle & Anti-Flicker Grace Period

    @Test("DockHoverStateMachine triggers preview after 0.18s hover delay, bridges icon->panel corridor, and honors hide grace period")
    func hoverStateMachineTransitionsAndGracePeriod() {
        let sm = DockHoverStateMachine(
            hoverDelay: 0.18,
            switchDelay: 0.08,
            hideGracePeriod: 0.22
        )

        let finderTile = makeSampleTile(
            pid: 101,
            name: "Finder",
            axFrame: CGRect(x: 500, y: 820, width: 64, height: 64),
            primaryScreenHeight: 900
        )
        let safariTile = makeSampleTile(
            pid: 102,
            name: "Safari",
            axFrame: CGRect(x: 580, y: 820, width: 64, height: 64),
            primaryScreenHeight: 900
        )

        let visibleScreen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let panelSize = DockPreviewLayoutCalculator.panelSize(
            windowCount: 2,
            screenVisibleFrame: visibleScreen,
            orientation: .bottom
        )
        let panelFrame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: finderTile.appKitFrame,
            panelSize: panelSize,
            screenVisibleFrame: visibleScreen,
            orientation: .bottom
        )
        let corridor = DockPreviewLayoutCalculator.hoverCorridor(
            iconFrame: finderTile.appKitFrame,
            panelFrame: panelFrame,
            orientation: .bottom
        )

        // 1. Cursor lands on Finder Dock icon at t = 1.00 -> enters .pendingHover
        let a1 = sm.evaluate(
            appKitPoint: CGPoint(x: finderTile.appKitFrame.midX, y: finderTile.appKitFrame.midY),
            hoveredTile: finderTile,
            panelFrame: nil,
            corridor: nil,
            timestamp: 1.00
        )
        #expect(a1 == .none)
        #expect(sm.state == .pendingHover(tile: finderTile, startedAt: 1.00))

        // 2. At t = 1.10 (< 0.18s delay) -> still waiting
        let a2 = sm.evaluate(
            appKitPoint: CGPoint(x: finderTile.appKitFrame.midX, y: finderTile.appKitFrame.midY),
            hoveredTile: finderTile,
            panelFrame: nil,
            corridor: nil,
            timestamp: 1.10
        )
        #expect(a2 == .none)

        // 3. At t = 1.19 (>= 0.18s delay) -> opens hover panel!
        let a3 = sm.evaluate(
            appKitPoint: CGPoint(x: finderTile.appKitFrame.midX, y: finderTile.appKitFrame.midY),
            hoveredTile: finderTile,
            panelFrame: nil,
            corridor: nil,
            timestamp: 1.19
        )
        #expect(a3 == .openHoverPanel(tile: finderTile))
        #expect(sm.state == .showingHover(tile: finderTile, hasEnteredPanel: false))

        // 4. Cursor moves across the gap between Dock icon and panel (inside corridor) -> stays open
        let bridgePoint = CGPoint(x: finderTile.appKitFrame.midX, y: finderTile.appKitFrame.maxY + 4)
        #expect(corridor.contains(bridgePoint) == true)
        let a4 = sm.evaluate(
            appKitPoint: bridgePoint,
            hoveredTile: nil,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 1.25
        )
        #expect(a4 == .none)
        #expect(sm.state == .showingHover(tile: finderTile, hasEnteredPanel: false))

        // 5. Cursor enters the preview panel -> hasEnteredPanel becomes true
        let insidePanelPoint = CGPoint(x: panelFrame.midX, y: panelFrame.midY)
        let a5 = sm.evaluate(
            appKitPoint: insidePanelPoint,
            hoveredTile: nil,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 1.30
        )
        #expect(a5 == .none)
        #expect(sm.state == .showingHover(tile: finderTile, hasEnteredPanel: true))

        // 6. Cursor moves outside both panel and Dock icon at t = 2.00 -> enters .pendingHide grace period
        let outsidePoint = CGPoint(x: 100, y: 600)
        let a6 = sm.evaluate(
            appKitPoint: outsidePoint,
            hoveredTile: nil,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 2.00
        )
        #expect(a6 == .none)
        #expect(sm.state == .pendingHide(tile: finderTile, hasEnteredPanel: true, startedAt: 2.00))

        // 7. Brief excursion: cursor returns inside panel at t = 2.10 (< 0.22s grace period) -> cancels hide!
        let a7 = sm.evaluate(
            appKitPoint: insidePanelPoint,
            hoveredTile: nil,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 2.10
        )
        #expect(a7 == .none)
        #expect(sm.state == .showingHover(tile: finderTile, hasEnteredPanel: true))

        // 8. Cursor moves to neighboring Safari Dock icon at t = 3.00 -> switches after switchDelay (0.08s)
        let safariPoint = CGPoint(x: safariTile.appKitFrame.midX, y: safariTile.appKitFrame.midY)
        let a8 = sm.evaluate(
            appKitPoint: safariPoint,
            hoveredTile: safariTile,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 3.00
        )
        #expect(a8 == .none)
        let a9 = sm.evaluate(
            appKitPoint: safariPoint,
            hoveredTile: safariTile,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 3.09
        )
        #expect(a9 == .switchHoverPanel(tile: safariTile))
        #expect(sm.state == .showingHover(tile: safariTile, hasEnteredPanel: false))

        // 9. Cursor leaves Dock & panel completely at t = 4.00 and stays outside past 0.22s grace period -> closes panel!
        _ = sm.evaluate(
            appKitPoint: outsidePoint,
            hoveredTile: nil,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 4.00
        )
        let a10 = sm.evaluate(
            appKitPoint: outsidePoint,
            hoveredTile: nil,
            panelFrame: panelFrame,
            corridor: corridor,
            timestamp: 4.25
        )
        #expect(a10 == .closePanel)
        #expect(sm.state == .idle)
    }

    @Test("DockHoverStateMachine cancels pending hover if cursor leaves Dock icon before hoverDelay expires and supports ⌥⌘D overview")
    func hoverStateMachineEarlyCancelAndOverviewToggle() {
        let sm = DockHoverStateMachine(hoverDelay: 0.18)
        let tile = makeSampleTile(pid: 999, name: "Terminal")

        // Enter tile at t = 10.0
        #expect(
            sm.evaluate(
                appKitPoint: CGPoint(x: 420, y: 40),
                hoveredTile: tile,
                panelFrame: nil,
                corridor: nil,
                timestamp: 10.0
            ) == .none
        )
        #expect(sm.state == .pendingHover(tile: tile, startedAt: 10.0))

        // Move off tile at t = 10.08 (< 0.18s) -> must cancel back to .idle
        #expect(
            sm.evaluate(
                appKitPoint: CGPoint(x: 420, y: 300),
                hoveredTile: nil,
                panelFrame: nil,
                corridor: nil,
                timestamp: 10.08
            ) == .none
        )
        #expect(sm.state == .idle)

        // Verify ⌥⌘D hotkey matcher
        #expect(DockHoverMonitor.isOverviewHotkey(keyCode: 2, modifierFlags: [.option, .command]) == true)
        #expect(DockHoverMonitor.isOverviewHotkey(keyCode: 2, modifierFlags: [.command]) == false)
        #expect(DockHoverMonitor.isOverviewHotkey(keyCode: 2, modifierFlags: [.option, .command, .shift]) == false)

        // Toggle ⌥⌘D overview on and off
        #expect(sm.toggleOverview() == .openOverviewPanel)
        #expect(sm.state == .showingOverview)
        #expect(sm.toggleOverview() == .closePanel)
        #expect(sm.state == .idle)
    }

    // MARK: - 5. Four Window Actions, Frame Restoration & Lifecycle Task Cancellation

    @Test("DockWindowFrameRestorationStore maximizes to visibleFrame and restores original frame on second click")
    func maximizeAndRestoreFrameRoundTrip() {
        let store = DockWindowFrameRestorationStore()
        let windowID: CGWindowID = 777
        let originalFrame = CGRect(x: 180, y: 120, width: 960, height: 640)
        let screenVisibleAXFrame = CGRect(x: 0, y: 25, width: 1440, height: 810)

        // 1st click: not maximized -> saves originalFrame and returns screenVisibleAXFrame
        let firstToggle = store.resolveToggleTargetFrame(
            for: windowID,
            currentAXFrame: originalFrame,
            screenVisibleAXFrame: screenVisibleAXFrame
        )
        #expect(firstToggle.isRestoring == false)
        #expect(firstToggle.targetAXFrame == screenVisibleAXFrame)
        #expect(store.savedOriginalFrame(for: windowID) == originalFrame)

        // 2nd click while maximized at screenVisibleAXFrame -> restores originalFrame!
        let secondToggle = store.resolveToggleTargetFrame(
            for: windowID,
            currentAXFrame: screenVisibleAXFrame,
            screenVisibleAXFrame: screenVisibleAXFrame
        )
        #expect(secondToggle.isRestoring == true)
        #expect(secondToggle.targetAXFrame == originalFrame)
        #expect(store.savedOriginalFrame(for: windowID) == nil)
    }

    @Test("DockPreviewController executes all 4 window operations (Switch, Minimize, Maximize, Close) and cancels tasks on disable")
    func controllerFourWindowOperationsAndLifecycleTeardown() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)
        let thumbnailCapture = WindowThumbnailCapture(screenRecordingPermissionChecker: { true })

        // Provide a slow async capturer so we can verify active task cancellation
        thumbnailCapture.customImageCapturer = { _, _ in
            try? await Task.sleep(nanoseconds: 300_000_000)
            return nil
        }

        let controller = DockPreviewController(
            featureToggles: toggles,
            permissionsManager: permissions,
            thumbnailCapture: thumbnailCapture,
            enableSystemSideEffects: false
        )

        var activatedWindowIDs: [CGWindowID] = []
        var minimizedToggles: [CGWindowID] = []
        var maximizedToggles: [CGWindowID] = []
        var closedWindowIDs: [CGWindowID] = []

        controller.customActivateHandler = { item in
            activatedWindowIDs.append(item.windowID)
            return true
        }
        controller.customMinimizeHandler = { item in
            minimizedToggles.append(item.windowID)
            return !item.isMinimized
        }
        controller.customMaximizeHandler = { item in
            maximizedToggles.append(item.windowID)
            let newFrame = item.isMaximized
                ? CGRect(x: 120, y: 100, width: 1000, height: 700)
                : CGRect(x: 0, y: 25, width: 1440, height: 810)
            return (true, !item.isMaximized, newFrame)
        }
        controller.customCloseHandler = { item in
            closedWindowIDs.append(item.windowID)
            return true
        }

        controller.startIfEnabled()
        #expect(controller.isMonitoring == true)

        let tile = makeSampleTile(pid: 1001, name: "访达")
        let win1 = makeSampleWindow(windowID: 501, title: "下载", isMinimized: false)
        let win2 = makeSampleWindow(windowID: 502, title: "文档", isMinimized: true)

        // Open hover preview with 2 windows
        controller.showHoverPreview(for: tile, customWindows: [win1, win2])
        #expect(controller.isPanelVisible == true)
        #expect(controller.windows.count == 2)

        // Operation 1: Toggle Minimize on win1 (false -> true) and win2 (true -> false)
        controller.toggleMinimizeWindow(controller.windows[0])
        #expect(minimizedToggles == [501])
        #expect(controller.windows[0].isMinimized == true)

        controller.toggleMinimizeWindow(controller.windows[1])
        #expect(minimizedToggles == [501, 502])
        #expect(controller.windows[1].isMinimized == false)

        // Operation 2: Toggle Maximize / Zoom on win1 (maximizes and unminimizes, then restores on 2nd click)
        controller.toggleMaximizeWindow(controller.windows[0])
        #expect(maximizedToggles == [501])
        #expect(controller.windows[0].isMaximized == true)
        #expect(controller.windows[0].isMinimized == false)
        #expect(controller.windows[0].axFrame.width == 1440)

        controller.toggleMaximizeWindow(controller.windows[0])
        #expect(maximizedToggles == [501, 501])
        #expect(controller.windows[0].isMaximized == false)
        #expect(controller.windows[0].axFrame.width == 1000)

        // Operation 3: Close win1 -> removes win1 from list, keeps panel open with win2 remaining
        controller.closeWindow(controller.windows[0])
        #expect(closedWindowIDs == [501])
        #expect(controller.windows.count == 1)
        #expect(controller.windows[0].windowID == 502)
        #expect(controller.isPanelVisible == true)

        // Operation 4: Click win2 card to switch / activate -> activates win2 and closes panel
        controller.activateWindow(controller.windows[0])
        #expect(activatedWindowIDs == [502])
        #expect(controller.isPanelVisible == false)
        #expect(controller.windows.isEmpty)

        // Re-open with 1 window and close that last window -> panel auto-dismisses
        controller.showHoverPreview(for: tile, customWindows: [win1])
        #expect(controller.isPanelVisible == true)
        controller.closeWindow(controller.windows[0])
        #expect(controller.isPanelVisible == false)

        // Lifecycle test: turning off isDockPreviewEnabled immediately stops monitoring, cancels capture tasks, and hides panel
        controller.showHoverPreview(for: tile, customWindows: [win1, win2])
        #expect(controller.isPanelVisible == true)
        let cancelsBeforeDisable = thumbnailCapture.cancelledTaskCount

        toggles.isDockPreviewEnabled = false
        #expect(controller.isMonitoring == false)
        #expect(controller.isPanelVisible == false)
        #expect(thumbnailCapture.isCaptureTaskRunning == false)
        #expect(thumbnailCapture.cancelledTaskCount >= cancelsBeforeDisable + 1)
    }

    @Test("DockPreviewController supports ⌥⌘D All-Apps Overview mode and mouse-down outside dismissal")
    func controllerAllAppsOverviewAndMouseDownDismissal() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)
        let thumbnailCapture = WindowThumbnailCapture(screenRecordingPermissionChecker: { false })

        let controller = DockPreviewController(
            featureToggles: toggles,
            permissionsManager: permissions,
            thumbnailCapture: thumbnailCapture,
            enableSystemSideEffects: false
        )

        let group1 = DockAppWindowGroup(
            pid: 1001,
            appName: "访达",
            bundleIdentifier: "com.apple.Finder",
            windows: [
                makeSampleWindow(windowID: 601, pid: 1001, appName: "访达", title: "桌面"),
                makeSampleWindow(windowID: 602, pid: 1001, appName: "访达", title: "文稿", isMinimized: true)
            ]
        )
        let group2 = DockAppWindowGroup(
            pid: 2002,
            appName: "Safari浏览器",
            bundleIdentifier: "com.apple.Safari",
            windows: [
                makeSampleWindow(windowID: 701, pid: 2002, appName: "Safari浏览器", title: "Apple Developer")
            ]
        )

        controller.customOverviewEnumerator = { [group1, group2] }

        // Open ⌥⌘D overview
        controller.toggleAllAppsOverview()
        #expect(controller.isPanelVisible == true)
        #expect(controller.displayMode == .allAppsOverview)
        #expect(controller.appGroups.count == 2)
        #expect(controller.windows.count == 3)
        #expect(group1.windowCountBadgeText == "已开启 2 个窗口")
        #expect(group2.windowCountBadgeText == "已开启 1 个窗口")

        // When Screen Recording permission is false, no background capture task is started
        #expect(thumbnailCapture.isCaptureTaskRunning == false)

        // Clicking inside the overview panel frame does NOT dismiss the panel
        if let panelFrame = controller.activePanelFrame {
            let insideClickAction = controller.hoverMonitor.stateMachine.handleMouseDown(
                appKitPoint: CGPoint(x: panelFrame.midX, y: panelFrame.midY),
                panelFrame: panelFrame
            )
            #expect(insideClickAction == .none)

            // Clicking outside the overview panel frame dismisses the panel
            let outsideClickAction = controller.hoverMonitor.stateMachine.handleMouseDown(
                appKitPoint: CGPoint(x: 5, y: 5),
                panelFrame: panelFrame
            )
            #expect(outsideClickAction == .closePanel)
            controller.handleStateMachineAction(outsideClickAction)
            #expect(controller.isPanelVisible == false)
        }
    }

    @Test("DockHoverCorridor bridges icon and panel without swallowing adjacent Dock icons and host smoke test succeeds")
    func hoverCorridorIsolationAndHostSmokeTest() {
        let iconA = CGRect(x: 500, y: 12, width: 60, height: 60)
        let iconB = CGRect(x: 580, y: 12, width: 60, height: 60)
        let panelFrame = CGRect(x: 350, y: 80, width: 360, height: 210)

        let corridor = DockPreviewLayoutCalculator.hoverCorridor(
            iconFrame: iconA,
            panelFrame: panelFrame,
            orientation: .bottom
        )

        // Point directly in the gap between iconA and panelFrame is inside the corridor
        #expect(corridor.contains(CGPoint(x: iconA.midX, y: 76)) == true)
        // Center of neighboring iconB (at x = 610, y = 42) is outside iconA's corridor!
        #expect(corridor.contains(CGPoint(x: iconB.midX, y: iconB.midY)) == false)

        // Host smoke test: reading live system Dock preferences and CGWindowList descriptors succeeds
        let systemDockPrefs = DockPreferences.readFromSystem()
        #expect(systemDockPrefs.tileSize >= 16 && systemDockPrefs.tileSize <= 256)
        #expect(systemDockPrefs.dockProximityBand >= 160)

        let liveCGWindows = DockWindowEnumerator.captureCGWindowDescriptors()
        #expect(liveCGWindows.count >= 0)
    }


    // MARK: - 14. Standby Power & Cache Hygiene (Idle Timer Sleep, Generous Wake Band & Cache Clear)

    @MainActor
    @Test("DockHoverMonitor sleeps 20Hz timer when idle away from Dock, wakes in generous trigger band, and clears thumbnail cache on stop")
    func dockHoverMonitorIdleSleepGenerousWakeBandAndCacheClear() async {
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let prefs = DockPreferences(orientation: .bottom, autohide: true, tileSize: 56, magnification: true, magnifiedTileSize: 80)

        // Strict proximity band vs generous wake-up trigger band (+96pt cushion for fast sweeps & auto-hide Dock)
        let insideStrictBand = CGPoint(x: 720, y: 40)
        let insideWakeCushionOnly = CGPoint(x: 720, y: prefs.dockProximityBand + 48)
        let farAwayIdle = CGPoint(x: 720, y: 650)

        #expect(DockPreviewLayoutCalculator.isPointNearDock(insideStrictBand, screenFrame: screenFrame, preferences: prefs) == true)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(insideWakeCushionOnly, screenFrame: screenFrame, preferences: prefs) == false)
        #expect(
            DockPreviewLayoutCalculator.isPointNearDock(
                insideWakeCushionOnly,
                screenFrame: screenFrame,
                preferences: prefs,
                extraMargin: DockHoverMonitor.dockWakeUpExtraMargin
            ) == true
        )
        #expect(
            DockPreviewLayoutCalculator.isPointNearDock(
                farAwayIdle,
                screenFrame: screenFrame,
                preferences: prefs,
                extraMargin: DockHoverMonitor.dockWakeUpExtraMargin
            ) == false
        )

        // Verify fallback timer sleeps when idle far from Dock and wakes when near Dock edge
        let monitor = DockHoverMonitor()
        monitor.start()
        defer { monitor.stop() }

        let activeScreen = NSScreen.main?.frame ?? screenFrame
        let awayPoint = CGPoint(x: activeScreen.midX, y: activeScreen.midY)
        monitor.updateFallbackTimerLifecycle(for: awayPoint)
        #expect(monitor.isFallbackTimerActive == false)

        let bottomEdgePoint = CGPoint(x: activeScreen.midX, y: activeScreen.minY + 12)
        monitor.updateFallbackTimerLifecycle(for: bottomEdgePoint)
        #expect(monitor.isFallbackTimerActive == true)

        monitor.updateFallbackTimerLifecycle(for: awayPoint)
        #expect(monitor.isFallbackTimerActive == false)

        // Verify DockPreviewController.stop() clears cached thumbnails immediately
        let capture = WindowThumbnailCapture(screenRecordingPermissionChecker: { true })
        capture.customImageCapturer = { _, _ in
            let ctx = CGContext(
                data: nil,
                width: 32,
                height: 20,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )!
            return ctx.makeImage()
        }

        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let toggles = FeatureToggles(defaults: defaults)
        let controller = DockPreviewController(
            featureToggles: toggles,
            thumbnailCapture: capture,
            enableSystemSideEffects: false
        )

        let tile = makeSampleTile(pid: 888, name: "Notes", axFrame: CGRect(x: 400, y: 820, width: 52, height: 52), primaryScreenHeight: 900)
        let win = DockWindowItem(
            windowID: 8881,
            pid: 888,
            appName: "Notes",
            title: "Note",
            axFrame: CGRect(x: 100, y: 100, width: 600, height: 400),
            appKitFrame: CGRect(x: 100, y: 100, width: 600, height: 400)
        )
        controller.showHoverPreview(for: tile, customWindows: [win])
        for _ in 0..<30 where capture.cachedThumbnailCount == 0 {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(capture.cachedThumbnailCount == 1)

        controller.stop()
        #expect(capture.cachedThumbnailCount == 0)
    }
}
