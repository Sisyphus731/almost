import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import almost
@Suite("Dock Tile Resolution, Geometry & Anti-Mis-Trigger Tests")
struct DockTileLayoutTests {

    // MARK: - 1. Dock Tile Resolution & Geometric Hit-Testing

    @Test("DockTileResolver filters AXApplicationDockItem and matches running apps by URL, title, and multi-instance ordinal")
    func dockTileResolverMatchingAndFiltering() {
        let runningApps: [RunningAppCandidate] = [
            RunningAppCandidate(
                pid: 201,
                bundleIdentifier: "com.apple.Safari",
                bundleURLPath: "/Applications/Safari.app",
                localizedName: "Safari浏览器"
            ),
            RunningAppCandidate(
                pid: 301,
                bundleIdentifier: "com.microsoft.VSCode",
                bundleURLPath: "/Applications/Visual Studio Code.app",
                localizedName: "Code"
            ),
            RunningAppCandidate(
                pid: 302,
                bundleIdentifier: "com.microsoft.VSCode",
                bundleURLPath: "/Applications/Visual Studio Code.app",
                localizedName: "Code"
            ),
            RunningAppCandidate(
                pid: 401,
                bundleIdentifier: "com.apple.Terminal",
                bundleURLPath: "/System/Applications/Utilities/Terminal.app",
                localizedName: "终端"
            )
        ]

        let rawSnapshots: [RawDockTileSnapshot] = [
            // 1. Valid running app matched by bundle URL
            RawDockTileSnapshot(
                role: "AXDockItem",
                subrole: "AXApplicationDockItem",
                title: "Safari",
                urlPath: "/Applications/Safari.app/",
                isApplicationRunning: true,
                axPosition: CGPoint(x: 300, y: 820),
                axSize: CGSize(width: 64, height: 64)
            ),
            // 2. Non-running Dock app icon -> must be filtered out
            RawDockTileSnapshot(
                role: "AXDockItem",
                subrole: "AXApplicationDockItem",
                title: "邮件",
                urlPath: "/System/Applications/Mail.app",
                isApplicationRunning: false,
                axPosition: CGPoint(x: 370, y: 820),
                axSize: CGSize(width: 64, height: 64)
            ),
            // 3. Dock separator / trash (not AXApplicationDockItem) -> must be filtered out
            RawDockTileSnapshot(
                role: "AXDockItem",
                subrole: "AXSeparatorDockItem",
                title: nil,
                urlPath: nil,
                isApplicationRunning: true,
                axPosition: CGPoint(x: 440, y: 820),
                axSize: CGSize(width: 12, height: 64)
            ),
            // 4. First running instance of VS Code -> pid 301
            RawDockTileSnapshot(
                role: "AXDockItem",
                subrole: "AXApplicationDockItem",
                title: "Visual Studio Code",
                urlPath: "/Applications/Visual Studio Code.app",
                isApplicationRunning: true,
                axPosition: CGPoint(x: 460, y: 820),
                axSize: CGSize(width: 64, height: 64)
            ),
            // 5. Second running instance of VS Code -> pid 302
            RawDockTileSnapshot(
                role: "AXDockItem",
                subrole: "AXApplicationDockItem",
                title: "Visual Studio Code",
                urlPath: "/Applications/Visual Studio Code.app",
                isApplicationRunning: true,
                axPosition: CGPoint(x: 530, y: 820),
                axSize: CGSize(width: 64, height: 64)
            ),
            // 6. Matched by localized title fallback when AXURL is nil
            RawDockTileSnapshot(
                role: "AXDockItem",
                subrole: "AXApplicationDockItem",
                title: "终端",
                urlPath: nil,
                isApplicationRunning: true,
                axPosition: CGPoint(x: 600, y: 820),
                axSize: CGSize(width: 64, height: 64)
            )
        ]

        let resolved = DockTileResolver.resolveDockTiles(
            from: rawSnapshots,
            runningApps: runningApps,
            primaryScreenHeight: 900
        )

        #expect(resolved.count == 4)
        #expect(resolved[0].pid == 201)
        #expect(resolved[1].pid == 301)
        #expect(resolved[2].pid == 302)
        #expect(resolved[3].pid == 401)

        // Verify coordinate conversion: AX y=820, height=64 on 900pt screen -> AppKit y = 900 - 884 = 16
        #expect(abs(resolved[0].appKitFrame.minY - 16.0) < 0.01)
        #expect(abs(resolved[0].appKitFrame.minX - 300.0) < 0.01)
    }

    @Test("DockPreviewLayoutCalculator hit-tests Dock tiles and validates Dock proximity bands across bottom, left, and right edges")
    func dockGeometricHitTestingAndProximityBands() {
        let tileA = makeSampleTile(
            pid: 101,
            name: "Finder",
            axFrame: CGRect(x: 300, y: 820, width: 64, height: 64),
            primaryScreenHeight: 900
        )
        let tileB = makeSampleTile(
            pid: 102,
            name: "Safari",
            axFrame: CGRect(x: 372, y: 820, width: 64, height: 64),
            primaryScreenHeight: 900
        )
        let tiles = [tileA, tileB]

        // Hit inside tileA (AX coordinates)
        let hitA = DockPreviewLayoutCalculator.hitTestTile(
            atAXPoint: CGPoint(x: 332, y: 850),
            in: tiles
        )
        #expect(hitA?.pid == 101)

        // Hit inside tileB (AppKit coordinates: y is in 16...80)
        let hitB = DockPreviewLayoutCalculator.hitTestTile(
            atAppKitPoint: CGPoint(x: 400, y: 45),
            in: tiles
        )
        #expect(hitB?.pid == 102)

        // Miss between or above tiles
        let miss = DockPreviewLayoutCalculator.hitTestTile(
            atAppKitPoint: CGPoint(x: 400, y: 300),
            in: tiles
        )
        #expect(miss == nil)

        // Proximity band checks for bottom, left, and right Dock
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let bottomPrefs = DockPreferences(orientation: .bottom, tileSize: 64)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(CGPoint(x: 700, y: 40), screenFrame: screenFrame, preferences: bottomPrefs) == true)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(CGPoint(x: 700, y: 450), screenFrame: screenFrame, preferences: bottomPrefs) == false)

        let leftPrefs = DockPreferences(orientation: .left, tileSize: 64)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(CGPoint(x: 35, y: 450), screenFrame: screenFrame, preferences: leftPrefs) == true)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(CGPoint(x: 600, y: 450), screenFrame: screenFrame, preferences: leftPrefs) == false)

        let rightPrefs = DockPreferences(orientation: .right, tileSize: 64)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(CGPoint(x: 1405, y: 450), screenFrame: screenFrame, preferences: rightPrefs) == true)
        #expect(DockPreviewLayoutCalculator.isPointNearDock(CGPoint(x: 600, y: 450), screenFrame: screenFrame, preferences: rightPrefs) == false)
    }


    // MARK: - 3. Panel Positioning & Screen Edge Clamping (Bottom / Left / Right Dock)

    @Test("DockPreviewLayoutCalculator clamps panel frame within visible screen bounds for bottom, left, and right Dock")
    func panelPositioningAndEdgeClampingAllOrientations() {
        let visibleScreen = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let panelSize = CGSize(width: 500, height: 230)
        let edgePad = DockPreviewLayoutCalculator.edgePadding
        let gap = DockPreviewLayoutCalculator.panelGap

        // 1. Bottom Dock — Center icon: panel is horizontally centered above icon
        let centerBottomIcon = CGRect(x: 690, y: 12, width: 60, height: 60)
        let centerBottomFrame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: centerBottomIcon,
            panelSize: panelSize,
            screenVisibleFrame: visibleScreen,
            orientation: .bottom
        )
        #expect(abs(centerBottomFrame.midX - centerBottomIcon.midX) <= 1.0)
        #expect(abs(centerBottomFrame.minY - (centerBottomIcon.maxY + gap)) <= 1.0)
        #expect(visibleScreen.contains(centerBottomFrame))

        // 2. Bottom Dock — Far-left icon (x = 15): panel must clamp to minX + edgePadding (never negative!)
        let farLeftBottomIcon = CGRect(x: 15, y: 12, width: 60, height: 60)
        let clampedLeftFrame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: farLeftBottomIcon,
            panelSize: panelSize,
            screenVisibleFrame: visibleScreen,
            orientation: .bottom
        )
        #expect(clampedLeftFrame.minX >= visibleScreen.minX + edgePad)
        #expect(visibleScreen.contains(clampedLeftFrame))

        // 3. Bottom Dock — Far-right icon (x = 1380): panel must clamp to maxX - edgePadding
        let farRightBottomIcon = CGRect(x: 1380, y: 12, width: 60, height: 60)
        let clampedRightFrame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: farRightBottomIcon,
            panelSize: panelSize,
            screenVisibleFrame: visibleScreen,
            orientation: .bottom
        )
        #expect(clampedRightFrame.maxX <= visibleScreen.maxX - edgePad)
        #expect(visibleScreen.contains(clampedRightFrame))

        // 4. Left Dock — Top-most icon (y = 820): panel appears to the right of icon and clamps below maxY
        let leftTopIcon = CGRect(x: 10, y: 820, width: 60, height: 60)
        let leftDockSize = CGSize(width: 260, height: 420)
        let leftDockFrame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: leftTopIcon,
            panelSize: leftDockSize,
            screenVisibleFrame: visibleScreen,
            orientation: .left
        )
        #expect(abs(leftDockFrame.minX - (leftTopIcon.maxX + gap)) <= 1.0)
        #expect(leftDockFrame.maxY <= visibleScreen.maxY - edgePad)
        #expect(leftDockFrame.minY >= visibleScreen.minY + edgePad)
        #expect(visibleScreen.contains(leftDockFrame))

        // 5. Right Dock — Bottom-most icon (y = 10): panel appears to the left of icon and clamps above minY
        let rightBottomIcon = CGRect(x: 1370, y: 10, width: 60, height: 60)
        let rightDockFrame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: rightBottomIcon,
            panelSize: leftDockSize,
            screenVisibleFrame: visibleScreen,
            orientation: .right
        )
        #expect(abs(rightDockFrame.maxX - (rightBottomIcon.minX - gap)) <= 1.0)
        #expect(rightDockFrame.minY >= visibleScreen.minY + edgePad)
        #expect(rightDockFrame.maxY <= visibleScreen.maxY - edgePad)
        #expect(visibleScreen.contains(rightDockFrame))
    }


    // MARK: - 6. Fullscreen Game & Hidden Dock Anti-Mis-Trigger Validation (dockOwnsPoint)

    @Test("DockTileResolver.dockOwnsPoint returns false in fullscreen games when Dock is hidden off-screen (Case A)")
    func dockOwnsPointReturnsFalseInFullscreenGameWhenDockHidden() {
        let dockPID: pid_t = 757
        let gamePID: pid_t = 52215 // e.g. Football Manager 2024 in fullscreen
        let ownPID: pid_t = 99999
        let dockLayer = Int(CGWindowLevelForKey(.dockWindow)) // 20
        let bottomHoverAXPoint = CGPoint(x: 960, y: 1295)

        // Case A1: Fullscreen game window covers the entire 2056x1329 screen; Dock layer-20 window is off-screen (absent from .optionOnScreenOnly)
        let fullscreenWindowsWithoutDock: [OnScreenWindowInfo] = [
            OnScreenWindowInfo(
                processID: ownPID,
                layer: 25,
                frame: CGRect(x: 0, y: 0, width: 2056, height: 1329),
                alpha: 1.0
            ),
            OnScreenWindowInfo(
                processID: gamePID,
                layer: 0,
                frame: CGRect(x: 0, y: 0, width: 2056, height: 1329),
                alpha: 1.0
            ),
            // Auxiliary Dock desktop/wallpaper background surface at layer <= 0 must NEVER count as the Dock bar
            OnScreenWindowInfo(
                processID: dockPID,
                layer: 0,
                frame: CGRect(x: 0, y: 0, width: 2056, height: 1329),
                alpha: 1.0
            )
        ]

        let ownsWhenHidden = DockTileResolver.dockOwnsPoint(
            axPoint: bottomHoverAXPoint,
            windows: fullscreenWindowsWithoutDock,
            dockProcessID: dockPID,
            dockLayer: dockLayer,
            ownProcessID: ownPID,
            systemWideHitPID: { dockPID }
        )
        #expect(ownsWhenHidden == false)
    }

    @Test("DockTileResolver.dockOwnsPoint returns false when a fullscreen or foreground window covers the point and AX hits the foreground app (Case B)")
    func dockOwnsPointReturnsFalseWhenCoveredByForegroundOrFullscreenWindow() {
        let dockPID: pid_t = 757
        let gamePID: pid_t = 52215
        let ownPID: pid_t = 99999
        let dockLayer = Int(CGWindowLevelForKey(.dockWindow)) // 20
        let bottomHoverAXPoint = CGPoint(x: 960, y: 1295)

        // High-level fullscreen game window sits in front of the Dock window in front-to-back order
        let coveredWindows: [OnScreenWindowInfo] = [
            OnScreenWindowInfo(
                processID: gamePID,
                layer: dockLayer + 1,
                frame: CGRect(x: 0, y: 0, width: 2056, height: 1329),
                alpha: 1.0
            ),
            OnScreenWindowInfo(
                processID: dockPID,
                layer: dockLayer,
                frame: CGRect(x: 380, y: 1250, width: 1296, height: 74),
                alpha: 1.0
            )
        ]

        // System-wide AX hit-test hits the foreground game (not com.apple.dock) -> must return false!
        let ownsWhenAXHitsGame = DockTileResolver.dockOwnsPoint(
            axPoint: bottomHoverAXPoint,
            windows: coveredWindows,
            dockProcessID: dockPID,
            dockLayer: dockLayer,
            ownProcessID: ownPID,
            systemWideHitPID: { gamePID }
        )
        #expect(ownsWhenAXHitsGame == false)

        // System-wide AX hit-test returns nil -> must also return false!
        let ownsWhenAXReturnsNil = DockTileResolver.dockOwnsPoint(
            axPoint: bottomHoverAXPoint,
            windows: coveredWindows,
            dockProcessID: dockPID,
            dockLayer: dockLayer,
            ownProcessID: ownPID,
            systemWideHitPID: { nil }
        )
        #expect(ownsWhenAXReturnsNil == false)
    }

    @Test("DockTileResolver.dockOwnsPoint returns true when Dock strip is genuinely on-screen at dockWindow layer and unoccluded (Case C)")
    func dockOwnsPointReturnsTrueWhenDockIsVisibleAndUnoccluded() {
        let dockPID: pid_t = 757
        let appPID: pid_t = 1234
        let ownPID: pid_t = 99999
        let dockLayer = Int(CGWindowLevelForKey(.dockWindow)) // 20
        let bottomHoverAXPoint = CGPoint(x: 960, y: 1295)
        let screenAXFrame = CGRect(x: 0, y: 0, width: 2056, height: 1329)

        // Dock bar (layer 20) sits in front of standard app window (layer 0)
        let visibleDockWindows: [OnScreenWindowInfo] = [
            OnScreenWindowInfo(
                processID: dockPID,
                layer: dockLayer,
                frame: CGRect(x: 380, y: 1250, width: 1296, height: 74),
                alpha: 1.0
            ),
            OnScreenWindowInfo(
                processID: appPID,
                layer: 0,
                frame: CGRect(x: 0, y: 0, width: 2056, height: 1329),
                alpha: 1.0
            )
        ]

        let ownsWhenVisible = DockTileResolver.dockOwnsPoint(
            axPoint: bottomHoverAXPoint,
            windows: visibleDockWindows,
            dockProcessID: dockPID,
            dockLayer: dockLayer,
            ownProcessID: ownPID
        )
        #expect(ownsWhenVisible == true)

        // Also verify isDockTileFrameVisibleOnScreen rejects off-screen slid-out Dock tiles and accepts visible ones
        let visibleTileAXFrame = CGRect(x: 930, y: 1260, width: 60, height: 60)
        #expect(
            DockTileResolver.isDockTileFrameVisibleOnScreen(
                axFrame: visibleTileAXFrame,
                atAXPoint: bottomHoverAXPoint,
                screenAXFrames: [screenAXFrame]
            ) == true
        )

        // Auto-hidden Dock tile slid off the bottom edge of the screen (minY >= screenMaxY - 4) -> false!
        let hiddenOffBottomTileAXFrame = CGRect(x: 930, y: 1327, width: 60, height: 60)
        #expect(
            DockTileResolver.isDockTileFrameVisibleOnScreen(
                axFrame: hiddenOffBottomTileAXFrame,
                atAXPoint: CGPoint(x: 960, y: 1328),
                screenAXFrames: [screenAXFrame]
            ) == false
        )
    }

}
