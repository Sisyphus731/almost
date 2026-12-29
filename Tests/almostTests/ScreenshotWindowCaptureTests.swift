import AppKit
import CoreGraphics
import Darwin
import Foundation
import SwiftUI
import Testing
@testable import almost
@Suite("Screenshot Overlay, Shortcuts, Capture Protection & Window Lifecycle Tests")
struct ScreenshotWindowCaptureTests {

    // MARK: - 5. Quick Preview & Pin Window Controllers

    @Test("ScreenshotQuickPreviewController and ScreenshotPinController manage lifecycle without UI side-effect residue")
    func quickPreviewAndPinControllersLifecycle() {
        let img = makeTestImage(width: 160, height: 100)
        let result = ScreenshotCaptureResult(
            cgImage: img,
            pointSize: CGSize(width: 80, height: 50),
            scaleFactor: 2.0,
            sourceMode: .interactive
        )

        // 1. QuickPreviewController lifecycle
        let quickPreview = ScreenshotQuickPreviewController(
            autoDismissDuration: 4.0,
            enableSystemSideEffects: false
        )
        #expect(quickPreview.isVisible == false)
        quickPreview.show(for: result)
        #expect(quickPreview.isVisible == true)
        #expect(quickPreview.activeResult?.id == result.id)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("almost-qp-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let saved = quickPreview.saveToDesktop(directory: tempDir)
        #expect(saved != nil)
        #expect(quickPreview.statusMessage.contains("已保存"))

        quickPreview.dismiss()
        #expect(quickPreview.isVisible == false)
        #expect(quickPreview.activeResult == nil)

        // 2. PinController multi-pin, zoom & opacity cycling
        let pinController = ScreenshotPinController(enableSystemSideEffects: false)
        let pinned = pinController.pinImage(result)
        #expect(pinController.pinnedItems.count == 1)
        #expect(abs(pinned.zoomScale - 1.0) < 0.001)
        #expect(abs(pinned.opacity - 1.0) < 0.001)

        pinController.adjustZoom(for: pinned.id, delta: 0.5)
        #expect(abs(pinned.zoomScale - 1.5) < 0.001)

        pinController.cycleOpacity(for: pinned.id)
        #expect(abs(pinned.opacity - 0.75) < 0.001)
        pinController.cycleOpacity(for: pinned.id)
        #expect(abs(pinned.opacity - 0.48) < 0.001)
        pinController.cycleOpacity(for: pinned.id)
        #expect(abs(pinned.opacity - 1.0) < 0.001)

        pinController.closePin(id: pinned.id)
        #expect(pinController.pinnedItems.isEmpty)
    }

    // MARK: - 6. Customizable Screenshot Shortcuts & Presets

    @Test("CustomKeyboardShortcut supports display formatting, storage serialization, presets, and FeatureToggles persistence")
    func customScreenshotShortcutsPersistencePresetsAndSerialization() {
        #expect(CustomKeyboardShortcut.defaultInteractive.displayString == "⌥⌘S")
        #expect(CustomKeyboardShortcut.defaultFullScreen.displayString == "⌥⌘F")
        #expect(CustomKeyboardShortcut.defaultDelayed3s.displayString == "⌃⌥⌘S")
        #expect(CustomKeyboardShortcut.defaultClipboard.displayString == "⌥⌘E")

        // Verify popular interactive presets
        let presets = CustomKeyboardShortcut.popularInteractivePresets
        #expect(presets.count == 5)
        #expect(presets[0].shortcut.displayString == "⌥⌘S")
        #expect(presets[1].shortcut.displayString == "⌃⌘A")
        #expect(presets[2].shortcut.displayString == "⌃⇧A")
        #expect(presets[3].shortcut.displayString == "⇧⌘X")
        #expect(presets[4].shortcut.displayString == "F1")

        // Round-trip serialization
        let wechatShortcut = presets[1].shortcut
        let decoded = CustomKeyboardShortcut.from(storageString: wechatShortcut.storageString)
        #expect(decoded == wechatShortcut)
        #expect(wechatShortcut.matches(keyCode: 0, modifierFlags: [.control, .command]))
        #expect(!wechatShortcut.matches(keyCode: 0, modifierFlags: [.option, .command]))

        // Persistence via FeatureToggles
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        #expect(toggles.screenshotInteractiveShortcut == .defaultInteractive)
        #expect(toggles.screenshotFullScreenShortcut == .defaultFullScreen)

        // Update interactive shortcut to ⌃⌘A and disable delayed shortcut
        toggles.setShortcut(wechatShortcut, for: .interactive)
        var disabledDelayed = CustomKeyboardShortcut.defaultDelayed3s
        disabledDelayed.isEnabled = false
        toggles.setShortcut(disabledDelayed, for: .delayed3s)

        // Reload from UserDefaults
        let reloaded = FeatureToggles(defaults: defaults)
        #expect(reloaded.screenshotInteractiveShortcut.displayString == "⌃⌘A")
        #expect(reloaded.screenshotDelayedShortcut.isEnabled == false)

        // Reset to defaults
        reloaded.resetScreenshotShortcutsToDefaults()
        #expect(reloaded.screenshotInteractiveShortcut == .defaultInteractive)
        #expect(reloaded.screenshotDelayedShortcut == .defaultDelayed3s)
    }

    // MARK: - 7. 8-Theme Liquid Glass × Google Fluid Light Theme Engine

    @Test("LiquidGlassFlowTheme defines all 8 themes (A...H) and persists selection and speed in FeatureToggles")
    func liquidGlassFlowThemesAllEightAndPersistence() {
        let allThemes = LiquidGlassFlowTheme.allCases
        #expect(allThemes.count == 8)
        #expect(allThemes.map(\.codeLetter) == ["A", "B", "C", "D", "E", "F", "G", "H"])
        #expect(allThemes.filter(\.isSecondBatchNew).map(\.codeLetter) == ["E", "F", "G", "H"])

        for theme in allThemes {
            #expect(!theme.title.isEmpty)
            #expect(!theme.subtitle.isEmpty)
            #expect(theme.ringColors.count >= 4)
        }

        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        #expect(toggles.liquidGlassFlowTheme == .geminiPrism)
        #expect(toggles.isDockFlowEffectEnabled == true)
        #expect(abs(toggles.flowAnimationSpeed - 3.0) < 0.001)

        toggles.selectPureDockLiquidGlass()
        #expect(toggles.isDockFlowEffectEnabled == false)
        #expect(toggles.dockPreviewStyleDisplayTitle.contains("纯正 Liquid Glass"))

        toggles.selectDockFlowTheme(.biolumeDeepSea)
        toggles.flowAnimationSpeed = 2.2
        #expect(toggles.isDockFlowEffectEnabled == true)
        #expect(toggles.dockPreviewStyleDisplayTitle == LiquidGlassFlowTheme.biolumeDeepSea.title)

        let reloaded = FeatureToggles(defaults: defaults)
        #expect(reloaded.liquidGlassFlowTheme == .biolumeDeepSea)
        #expect(reloaded.isDockFlowEffectEnabled == true)
        #expect(abs(reloaded.flowAnimationSpeed - 2.2) < 0.001)
    }

    // MARK: - 8. Dock Preview Persistence During Screenshot Capture

    @Test("DockPreviewController and DockHoverMonitor keep Dock preview panel visible when screenshot hotkey is pressed")
    func dockPreviewStaysVisibleWhenScreenshotIsTriggered() {
        let controller = DockPreviewController(enableSystemSideEffects: false)
        let tile = DockTileItem(
            pid: 777,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            axFrame: CGRect(x: 400, y: 980, width: 52, height: 52),
            appKitFrame: CGRect(x: 400, y: 12, width: 52, height: 52),
            isRunning: true
        )
        let win = DockWindowItem(
            windowID: 5001,
            pid: 777,
            appName: "Safari",
            title: "Apple Liquid Glass",
            axFrame: CGRect(x: 100, y: 100, width: 1200, height: 800),
            appKitFrame: CGRect(x: 100, y: 100, width: 1200, height: 800)
        )

        controller.showHoverPreview(for: tile, customWindows: [win])
        #expect(controller.isPanelVisible == true)

        // Freeze Dock preview for screenshot capture: closePanel action must NOT hide the panel
        controller.isFrozenForScreenshot = true
        controller.handleStateMachineAction(.closePanel)
        #expect(controller.isPanelVisible == true)

        // State machine pendingHide is cancelled when screenshot hold is armed
        let monitor = controller.hoverMonitor
        _ = monitor.stateMachine.evaluate(
            appKitPoint: CGPoint(x: 410, y: 20),
            hoveredTile: tile,
            panelFrame: controller.activePanelFrame,
            corridor: controller.activeCorridor,
            timestamp: 10.0
        )
        _ = monitor.stateMachine.evaluate(
            appKitPoint: CGPoint(x: 410, y: 20),
            hoveredTile: tile,
            panelFrame: controller.activePanelFrame,
            corridor: controller.activeCorridor,
            timestamp: 10.5
        )
        // Cursor moves away right as user reaches for screenshot hotkey -> enters .pendingHide
        _ = monitor.stateMachine.evaluate(
            appKitPoint: CGPoint(x: 900, y: 600),
            hoveredTile: nil,
            panelFrame: controller.activePanelFrame,
            corridor: controller.activeCorridor,
            timestamp: 10.6
        )
        monitor.armScreenshotHold(duration: 4.5)
        #expect(monitor.isScreenshotHoldActive == true)
        #expect(monitor.stateMachine.state == .showingHover(tile: tile, hasEnteredPanel: false))

        // Unfreezing allows normal dismissal
        controller.isFrozenForScreenshot = false
        monitor.clearScreenshotHold()
        controller.handleStateMachineAction(.closePanel)
        #expect(controller.isPanelVisible == false)
    }

    // MARK: - 9. Notch-Safe Top HUD Positioning & One-Click Full-Screen Capture

    @Test("ScreenshotSelectionOverlayViewModel positions top HUD banner below MacBook notch and supports one-click full-screen capture")
    func selectionOverlayNotchAvoidanceAndOneClickFullScreenCapture() {
        let img = makeTestImage(width: 4112, height: 2658)
        let screenFrame = CGRect(x: 0, y: 0, width: 2056, height: 1329)
        let vm = ScreenshotSelectionOverlayViewModel(
            frozenImage: img,
            screenFrame: screenFrame,
            scaleFactor: 2.0,
            capturableWindows: [],
            showMagnifierLoupe: true,
            topSafeInset: 39
        )

        // MacBook notch height is 38pt and menu bar is 39pt; topBannerCenterY (~81pt) ensures top edge (~60pt) is well below the notch
        #expect(vm.topSafeInset == 39)
        #expect(vm.topBannerCenterY == 81)
        #expect(vm.topBannerCenterY - 20 > vm.topSafeInset)

        let fullResult = vm.makeFullScreenCaptureResult()
        #expect(fullResult != nil)
        #expect(fullResult?.sourceMode == .fullScreen)
        #expect(fullResult?.windowTitle == "全屏截图")
        #expect(fullResult?.pixelWidth == 4112)
        #expect(fullResult?.pixelHeight == 2658)
        #expect(fullResult?.pointSize == CGSize(width: 2056, height: 1329))

        // Verify rectangular region crop preserves 100% opaque sharp 90° corners (never carves transparent/white corner wedges!)
        let regionResult = vm.makeCroppedCaptureResult(
            forLocalTopLeftRect: CGRect(x: 300, y: 200, width: 266, height: 110)
        )
        #expect(regionResult != nil)
        if let croppedImg = regionResult?.cgImage {
            let tl = readPixel(croppedImg, x: 0, y: 0)
            let tr = readPixel(croppedImg, x: croppedImg.width - 1, y: 0)
            let bl = readPixel(croppedImg, x: 0, y: croppedImg.height - 1)
            let br = readPixel(croppedImg, x: croppedImg.width - 1, y: croppedImg.height - 1)
            #expect(tl.a == 255)
            #expect(tr.a == 255)
            #expect(bl.a == 255)
            #expect(br.a == 255)
        }

        // Verify 13 authentic shutter sound options (macOS native + 11 CC0 cameras + custom) & persistence
        #expect(ScreenshotSoundEffect.allCases.count == 13)
        #expect(ScreenshotSoundEffect.bundledCameraEffects.count == 11)
        #expect(ScreenshotSoundEffect.builtInGridEffects.count == 12)
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        #expect(toggles.screenshotPlayShutterSound == true)
        #expect(toggles.screenshotSoundEffect == .screenCapture)

        toggles.screenshotSoundEffect = .leicaM10
        toggles.screenshotPlayShutterSound = false

        let reloaded = FeatureToggles(defaults: defaults)
        #expect(reloaded.screenshotSoundEffect == .leicaM10)
        #expect(reloaded.screenshotPlayShutterSound == false)
    }

    @Test("ShutterSoundEngine migrates legacy popup sound rawValues, decodes all 11 CC0 camera WAVs, and validates custom imports")
    func shutterSoundEngineMigrationDecodingAndCustomImport() throws {
        // 1. Legacy removed popup sound rawValues migrate seamlessly to .screenCapture
        for legacyRaw in ["shutter", "pop", "glass", "chime", "tink", "nonexistent_sound"] {
            #expect(ScreenshotSoundEffect.resolve(rawValue: legacyRaw) == .screenCapture)
            let (suiteName, defaults) = makeIsolatedDefaults()
            defer { defaults.removePersistentDomain(forName: suiteName) }
            defaults.set(legacyRaw, forKey: FeatureToggles.Keys.screenshotSoundEffect)
            let toggles = FeatureToggles(defaults: defaults)
            #expect(toggles.screenshotSoundEffect == .screenCapture)
        }

        // 2. All 11 bundled CC0 real-camera WAVs resolve via dual-path loader, decode cleanly, have Chinese+English titles, and stay < 1.5 MB total
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("almost-shutter-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let engine = ShutterSoundEngine(storageDirectory: tempDir)
        defer { engine.clearCache() }

        var totalBytes = 0
        for camera in ScreenshotSoundEffect.bundledCameraEffects {
            #expect(camera.title.contains(" "), "Expected Chinese + English title for \(camera.rawValue)")
            let url = ShutterSoundEngine.resolveAudioURL(for: camera, storageDirectory: tempDir)
            #expect(url != nil, "Expected bundled WAV for \(camera.rawValue)")
            if let url {
                let data = try Data(contentsOf: url)
                totalBytes += data.count
                #expect(data.count > 10_000, "Bundled WAV for \(camera.rawValue) should contain full stereo/natural tail PCM samples")
                #expect(engine.prewarmSync(effect: camera) == true)
            }
        }
        #expect(totalBytes < 1_536 * 1024, "Total bundled shutter audio must stay under 1.5 MB")
        #expect(engine.cachedCount == 11)

        // 3. Custom import rejects non-audio extension and corrupted WAV, accepts valid WAV & persists
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let badExtURL = tempDir.appendingPathComponent("fake.txt")
        try Data("not audio".utf8).write(to: badExtURL)
        #expect(throws: Error.self) {
            _ = try CustomShutterSoundStore.importSound(from: badExtURL, storageDirectory: tempDir)
        }

        let corruptWavURL = tempDir.appendingPathComponent("corrupt.wav")
        try Data("RIFF0000WAVEcorrupt".utf8).write(to: corruptWavURL)
        #expect(throws: Error.self) {
            _ = try CustomShutterSoundStore.importSound(from: corruptWavURL, storageDirectory: tempDir)
        }

        // Import a real bundled WAV as a custom shutter sound and verify engine cache & safe invalidation
        let validSourceURL = try #require(ShutterSoundEngine.resolveAudioURL(for: .hasselblad500C, storageDirectory: tempDir))
        let imported = try CustomShutterSoundStore.importSound(from: validSourceURL, storageDirectory: tempDir)
        #expect(imported.fileName.hasSuffix(".wav"))
        #expect(engine.prewarmSync(effect: .custom, customFileName: imported.fileName) == true)
        #expect(engine.cachedCount == 12)

        engine.invalidateCustomSoundCache()
        #expect(engine.cachedCount == 11)

        // Deleted custom file safely returns nil without crashing
        let missingURL = ShutterSoundEngine.resolveAudioURL(for: .custom, customFileName: "deleted-missing.wav", storageDirectory: tempDir)
        #expect(missingURL == nil)

        engine.clearCache()
        #expect(engine.cachedCount == 0)
    }

    // MARK: - 10. Overlay ESC / Return Cancellation Without Prior Region Selection

    @Test("ScreenshotSelectionOverlayWindow handles cancelOperation, performKeyEquivalent(ESC/Return), and keyDown(ESC)")
    @MainActor
    func selectionOverlayWindowHandlesEscapeAndReturnReliably() {
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first else {
            return
        }

        let window = ScreenshotSelectionOverlayWindow(screen: screen)
        var cancelCount = 0
        var confirmCount = 0
        window.onCancel = { cancelCount += 1 }
        window.onConfirmDefault = { confirmCount += 1 }

        // 1. Standard AppKit/SwiftUI cancelOperation(_:) selector triggered by ESC inside NSHostingView
        window.cancelOperation(nil)
        #expect(cancelCount == 1)

        // 2. performKeyEquivalent(with:) for ESC (keyCode 53)
        if let escEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\u{1B}",
            charactersIgnoringModifiers: "\u{1B}",
            isARepeat: false,
            keyCode: 53
        ) {
            #expect(window.performKeyEquivalent(with: escEvent) == true)
            #expect(cancelCount == 2)

            // 3. Direct keyDown(with:) for ESC
            window.keyDown(with: escEvent)
            #expect(cancelCount == 3)
        }

        // 4. performKeyEquivalent(with:) for Return (keyCode 36) -> one-click full-screen confirm
        if let returnEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\r",
            charactersIgnoringModifiers: "\r",
            isARepeat: false,
            keyCode: 36
        ) {
            #expect(window.performKeyEquivalent(with: returnEvent) == true)
            #expect(confirmCount == 1)
        }

        // 5. ScreenshotController cleanly tears down ESC capture state on cancel/stop
        let controller = ScreenshotController(enableSystemSideEffects: false)
        #expect(controller.isOverlayEscapeKeyCaptureActive == false)
        controller.cancelSelectionOverlay()
        #expect(controller.isSelectionOverlayActive == false)
        #expect(controller.isOverlayEscapeKeyCaptureActive == false)
        controller.stop()
        #expect(controller.isOverlayEscapeKeyCaptureActive == false)
    }

    @Test("ScreenshotSelectionOverlayWindow takes key focus without activating almost, so a screenshot never switches Spaces")
    @MainActor
    func selectionOverlayWindowIsNonActivatingPanel() {
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first else {
            return
        }
        let window = ScreenshotSelectionOverlayWindow(screen: screen)
        #expect((window as NSWindow) is NSPanel)
        #expect(window.styleMask.contains(.nonactivatingPanel))
        #expect(window.canBecomeKey)
        #expect(window.hidesOnDeactivate == false)
        #expect(window.animationBehavior == .none)
        #expect(window.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(window.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(!window.collectionBehavior.contains(.moveToActiveSpace))
    }

    @Test("Capture-protected windows (sharingState 0) are flagged and named in the overlay hint")
    @MainActor
    func captureProtectedWindowsAreFlaggedAndHinted() {
        _ = NSApplication.shared
        guard let screen = NSScreen.screens.first else {
            return
        }
        let frame = CGRect(x: screen.frame.minX + 120, y: screen.frame.minY + 120, width: 320, height: 220)
        let protected = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        protected.isReleasedWhenClosed = false
        protected.sharingType = .none
        let normal = NSWindow(contentRect: frame.offsetBy(dx: 360, dy: 0), styleMask: [.titled], backing: .buffered, defer: false)
        normal.isReleasedWhenClosed = false
        protected.orderFrontRegardless()
        normal.orderFrontRegardless()
        defer {
            protected.orderOut(nil)
            normal.orderOut(nil)
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        let windows = ScreenshotScreenCapturer.enumerateCapturableWindows(on: screen.frame)
        let protectedEntry = windows.first { $0.windowID == CGWindowID(protected.windowNumber) }
        let normalEntry = windows.first { $0.windowID == CGWindowID(normal.windowNumber) }
        #expect(protectedEntry?.isCaptureProtected == true)
        #expect(normalEntry?.isCaptureProtected == false)

        let img = makeTestImage(width: 200, height: 100)
        let bounds = CGRect(x: 0, y: 0, width: 100, height: 50)
        func window(_ id: CGWindowID, _ owner: String, protected: Bool) -> ScreenshotCapturableWindow {
            ScreenshotCapturableWindow(
                windowID: id, ownerPID: 42, ownerName: owner, title: "", appKitFrame: bounds, cgBounds: bounds,
                isCaptureProtected: protected
            )
        }
        let clean = ScreenshotSelectionOverlayViewModel(
            frozenImage: img, screenFrame: bounds, scaleFactor: 2,
            capturableWindows: [window(1, "Safari", protected: false)]
        )
        #expect(clean.captureProtectionHint == nil)

        let guarded = ScreenshotSelectionOverlayViewModel(
            frozenImage: img, screenFrame: bounds, scaleFactor: 2,
            capturableWindows: [
                window(1, "Telegram", protected: true),
                window(2, "Safari", protected: false),
                window(3, "Telegram", protected: true),
            ]
        )
        #expect(guarded.captureProtectionHint == "「Telegram」开启了防截屏保护，截出来会是空白")
    }

    // MARK: - 11. Screenshot Editor Open -> Close (Release Retina Bitmap) -> Reopen Cycle

    @Test("ScreenshotEditorWindowController releases Retina captureResult on close and cleanly reopens a second screenshot without blank canvas")
    @MainActor
    func editorReleasesMemoryOnCloseAndReopensCleanly() {
        _ = NSApplication.shared
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let editor = ScreenshotEditorWindowController(featureToggles: toggles)

        let firstResult = ScreenshotCaptureResult(
            cgImage: makeTestImage(width: 240, height: 140),
            pointSize: CGSize(width: 120, height: 70),
            scaleFactor: 2.0,
            sourceMode: .interactive
        )
        let secondResult = ScreenshotCaptureResult(
            cgImage: makeTestImage(width: 320, height: 200),
            pointSize: CGSize(width: 160, height: 100),
            scaleFactor: 2.0,
            sourceMode: .interactive
        )

        // 1. First open populates captureResult and NSHostingController<ScreenshotEditorView> on active Space
        editor.openEditor(with: firstResult)
        #expect(editor.captureResult?.id == firstResult.id)
        #expect(editor.window?.contentViewController is NSHostingController<ScreenshotEditorView>)
        #expect(editor.window?.collectionBehavior.contains(.moveToActiveSpace) == true)
        #expect(editor.renderCurrentComposite()?.cgImage.width == 240)

        // 2. Closing editor immediately releases captureResult and tears down the window cleanly (no 500x500 residue)
        editor.closeEditor()
        #expect(editor.captureResult == nil)
        #expect(editor.window == nil)
        #expect(editor.renderCurrentComposite() == nil)

        // 3. Second open cleanly creates a fresh window, binds the new screenshot, and renders non-blank composite
        editor.openEditor(with: secondResult)
        #expect(editor.captureResult?.id == secondResult.id)
        #expect(editor.window?.contentViewController is NSHostingController<ScreenshotEditorView>)
        #expect(editor.renderCurrentComposite()?.cgImage.width == 320)

        // Clean up test window
        editor.closeEditor()
        #expect(editor.captureResult == nil)
        #expect(editor.window == nil)
    }

    // MARK: - 12. Transparent Floating Overlay Hijack Protection (e.g. ChatGPT layer=3 Phantom Canvas)

    @Test("ScreenshotScreenCapturer rejects transparent/oversized floating overlay buffers and falls back safely")
    func rejectsTransparentAndOversizedFloatingOverlays() {
        let screenFrame = CGRect(x: 0, y: 0, width: 2056, height: 1329)

        // Oversized layer=3 companion overlay (e.g. ChatGPT 1138x2549) must be rejected
        let phantomBounds = CGRect(x: 1258, y: -86, width: 1138, height: 2549)
        #expect(ScreenshotScreenCapturer.isPhantomFloatingOverlayBounds(phantomBounds, layer: 3, screenFrame: screenFrame) == true)
        // Normal layer=0 windows are never rejected by floating-overlay bounds check
        #expect(ScreenshotScreenCapturer.isPhantomFloatingOverlayBounds(phantomBounds, layer: 0, screenFrame: screenFrame) == false)
        // Compact legitimate floating utility panels are allowed (subject to opacity check)
        let compactFloat = CGRect(x: 400, y: 200, width: 420, height: 320)
        #expect(ScreenshotScreenCapturer.isPhantomFloatingOverlayBounds(compactFloat, layer: 3, screenFrame: screenFrame) == false)

        // Fully transparent 200x200 image must be detected as empty/unusable
        let transparentCtx = CGContext(
            data: nil,
            width: 200,
            height: 200,
            bitsPerComponent: 8,
            bytesPerRow: 200 * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        transparentCtx.clear(CGRect(x: 0, y: 0, width: 200, height: 200))
        let blankImage = transparentCtx.makeImage()!
        #expect(ScreenshotRenderer.hasMeaningfulVisibleContent(blankImage) == false)
        #expect(ScreenshotScreenCapturer.isUsableStandaloneWindowCapture(blankImage, expectedPointSize: CGSize(width: 100, height: 100)) == false)

        // Real opaque window image passes content & aspect-ratio checks
        let opaqueImage = makeTestImage(width: 400, height: 600)
        #expect(ScreenshotRenderer.hasMeaningfulVisibleContent(opaqueImage) == true)
        #expect(ScreenshotScreenCapturer.isUsableStandaloneWindowCapture(opaqueImage, expectedPointSize: CGSize(width: 200, height: 300)) == true)

        // Wildly mismatched aspect ratio (e.g. unclipped 2x-tall companion buffer vs clipped screen rect) is rejected
        #expect(ScreenshotScreenCapturer.isUsableStandaloneWindowCapture(opaqueImage, expectedPointSize: CGSize(width: 400, height: 200)) == false)
    }

    // MARK: - 13. Attached Sheet / Modal Dialog Detection (WYSIWYG Window Capture)

    @Test("ScreenshotScreenCapturer detects same-app modal sheets and XPC child dialogs overlapping a parent window")
    func detectsAttachedModalSheetOverParentWindow() {
        let parentWin = ScreenshotCapturableWindow(
            windowID: 1001,
            ownerPID: 500,
            ownerName: "Bob",
            title: "服务",
            appKitFrame: CGRect(x: 200, y: 200, width: 900, height: 650),
            cgBounds: CGRect(x: 200, y: 150, width: 900, height: 650),
            layer: 0
        )
        let successSheet = ScreenshotCapturableWindow(
            windowID: 1002,
            ownerPID: 500,
            ownerName: "Bob",
            title: "验证成功",
            appKitFrame: CGRect(x: 490, y: 420, width: 320, height: 140),
            cgBounds: CGRect(x: 490, y: 440, width: 320, height: 140),
            layer: 8
        )
        let unrelatedOtherAppSideWindow = ScreenshotCapturableWindow(
            windowID: 2001,
            ownerPID: 999,
            ownerName: "Finder",
            title: "Desktop",
            appKitFrame: CGRect(x: 950, y: 150, width: 600, height: 500),
            cgBounds: CGRect(x: 950, y: 350, width: 600, height: 500),
            layer: 0
        )

        // Same-app modal sheet in front of parentWin -> MUST be detected so capture uses WYSIWYG frozen crop!
        #expect(
            ScreenshotScreenCapturer.hasOverlappingFrontOverlay(
                for: parentWin,
                in: [successSheet, parentWin]
            ) == true
        )

        // No front window above parentWin -> standalone window capture allowed
        #expect(
            ScreenshotScreenCapturer.hasOverlappingFrontOverlay(
                for: parentWin,
                in: [parentWin, unrelatedOtherAppSideWindow]
            ) == false
        )

        // Unrelated side window only partially grazing edge (< 65% contained) is NOT treated as an attached sheet
        #expect(
            ScreenshotScreenCapturer.hasOverlappingFrontOverlay(
                for: parentWin,
                in: [unrelatedOtherAppSideWindow, parentWin]
            ) == false
        )

        // Cross-process XPC sheet predominantly contained inside parentWin IS detected
        let xpcDialog = ScreenshotCapturableWindow(
            windowID: 3001,
            ownerPID: 888,
            ownerName: "OpenAndSavePanelService",
            title: "Save",
            appKitFrame: CGRect(x: 350, y: 300, width: 500, height: 350),
            cgBounds: CGRect(x: 350, y: 350, width: 500, height: 350),
            layer: 8
        )
        #expect(
            ScreenshotScreenCapturer.hasOverlappingFrontOverlay(
                for: parentWin,
                in: [xpcDialog, parentWin]
            ) == true
        )
    }
}
