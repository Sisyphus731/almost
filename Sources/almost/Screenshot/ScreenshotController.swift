import AppKit
import Carbon.HIToolbox
import Combine
import CoreGraphics
import Foundation
import SwiftUI

private final class FirstMouseOverlayHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

// MARK: - 4. ScreenshotController (Customizable Global Hotkeys & Workflow Coordinator)

public final class ScreenshotController: ObservableObject {
    public static let shared = ScreenshotController()

    @Published public private(set) var isHotkeysRegistered: Bool = false
    @Published public private(set) var isSelectionOverlayActive: Bool = false
    @Published public private(set) var delayedCountdownRemaining: Int = 0
    @Published public var isRecordingShortcut: Bool = false {
        didSet {
            guard oldValue != isRecordingShortcut else { return }
            refreshGlobalHotKeysIfNeeded()
        }
    }

    public let featureToggles: FeatureToggles
    public let permissionsManager: PermissionsManager
    public let quickPreviewController: ScreenshotQuickPreviewController
    public let pinController: ScreenshotPinController
    public var onBeforeCaptureHideUI: (() -> Void)?

    private let enableSystemSideEffects: Bool
    private var overlayWindow: ScreenshotSelectionOverlayWindow?
    private var reusableOverlayWindow: ScreenshotSelectionOverlayWindow?
    private let firstFrameProbe = ScreenshotFirstFrameProbe()
    private var activeOverlayViewModel: ScreenshotSelectionOverlayViewModel?
    private var overlayLocalKeyMonitor: Any?
    private var overlayEscapeHotKeyRef: EventHotKeyRef?
    private var overlayEscapeEventHandlerRef: EventHandlerRef?
    private var delayedTimer: Timer?
    private var interactiveHotKeyRef: EventHotKeyRef?
    private var fullScreenHotKeyRef: EventHotKeyRef?
    private var delayedHotKeyRef: EventHotKeyRef?
    private var clipboardHotKeyRef: EventHotKeyRef?
    private var carbonEventHandlerRef: EventHandlerRef?
    private var shortcutCancellables = Set<AnyCancellable>()

    public var isOverlayEscapeKeyCaptureActive: Bool {
        overlayLocalKeyMonitor != nil || overlayEscapeHotKeyRef != nil
    }

    public init(
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        quickPreviewController: ScreenshotQuickPreviewController? = nil,
        pinController: ScreenshotPinController? = nil,
        enableSystemSideEffects: Bool = true
    ) {
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.quickPreviewController = quickPreviewController
            ?? (enableSystemSideEffects ? .shared : ScreenshotQuickPreviewController(enableSystemSideEffects: false))
        self.pinController = pinController
            ?? (enableSystemSideEffects ? .shared : ScreenshotPinController(enableSystemSideEffects: false))
        self.enableSystemSideEffects = enableSystemSideEffects

        Publishers.Merge4(
            featureToggles.$screenshotInteractiveShortcut.dropFirst(),
            featureToggles.$screenshotFullScreenShortcut.dropFirst(),
            featureToggles.$screenshotDelayedShortcut.dropFirst(),
            featureToggles.$screenshotClipboardShortcut.dropFirst()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.refreshGlobalHotKeysIfNeeded()
        }
        .store(in: &shortcutCancellables)

        if enableSystemSideEffects {
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
                .sink { _ in ScreenshotScreenCapturer.invalidateDisplayCache() }
                .store(in: &shortcutCancellables)
        }
    }

    deinit {
        stop()
    }

    // MARK: - Lifecycle & Customizable Global Hotkeys

    public func startIfEnabled() {
        if featureToggles.isScreenshotEnabled {
            start()
        } else {
            stop()
        }
    }

    public func start() {
        guard featureToggles.isScreenshotEnabled else {
            stop()
            return
        }
        isHotkeysRegistered = true
        if enableSystemSideEffects {
            refreshGlobalHotKeysIfNeeded()
            if PermissionsManager.checkScreenRecording() {
                Task.detached(priority: .utility) { await ScreenshotScreenCapturer.prewarmDisplayCache() }
            }
        }
    }

    public func stop() {
        cancelDelayedCapture()
        dismissSelectionOverlay()
        quickPreviewController.dismiss()
        if enableSystemSideEffects {
            unregisterGlobalHotKeys()
        }
        isHotkeysRegistered = false
    }

    public func refreshGlobalHotKeysIfNeeded() {
        guard enableSystemSideEffects else { return }
        if featureToggles.isScreenshotEnabled && isHotkeysRegistered && !isRecordingShortcut {
            registerGlobalHotKeys()
        } else {
            unregisterGlobalHotKeys()
        }
    }

    // MARK: - Capture Entry Points

    public func triggerCapture(mode: ScreenshotCaptureMode) {
        guard featureToggles.isScreenshotEnabled else { return }

        switch mode {
        case .clipboard:
            openClipboardInEditor()
        case .delayed3s:
            startDelayedCapture(seconds: 3)
        case .interactive:
            beginScreenFreezeCapture(interactive: true)
        case .fullScreen:
            beginScreenFreezeCapture(interactive: false)
        }
    }

    @discardableResult
    public func openClipboardInEditor(pasteboard: NSPasteboard = .general) -> Bool {
        guard let result = ScreenshotRenderer.readFromPasteboard(pasteboard: pasteboard) else {
            NSSound.beep()
            return false
        }
        if enableSystemSideEffects {
            onBeforeCaptureHideUI?()
            ScreenshotEditorWindowController.shared.openEditor(with: result)
        }
        return true
    }

    public func startDelayedCapture(seconds: Int = 3) {
        cancelDelayedCapture()
        onBeforeCaptureHideUI?()
        delayedCountdownRemaining = max(1, seconds)

        guard enableSystemSideEffects else { return }
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] t in
            guard let self else {
                t.invalidate()
                return
            }
            if self.delayedCountdownRemaining > 1 {
                self.delayedCountdownRemaining -= 1
            } else {
                t.invalidate()
                self.delayedTimer = nil
                self.delayedCountdownRemaining = 0
                self.beginScreenFreezeCapture(interactive: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        delayedTimer = timer
    }

    public func cancelDelayedCapture() {
        delayedTimer?.invalidate()
        delayedTimer = nil
        delayedCountdownRemaining = 0
    }

    // MARK: - Freeze-First Capture & Overlay Presentation

    private func beginScreenFreezeCapture(interactive: Bool) {
        guard enableSystemSideEffects else { return }
        ScreenshotLatencyTrace.mark("main")

        if !PermissionsManager.checkScreenRecording() {
            _ = permissionsManager.requestScreenRecording(openSettingsIfDenied: true)
            return
        }

        // Immediately freeze the Dock Preview panel and Menu Bar panel in place so pressing the screenshot shortcut
        // while inspecting almost never causes either panel to vanish or shrink back!
        let dockPreviewWasVisible = DockPreviewController.shared.isPanelVisible
        if dockPreviewWasVisible {
            DockPreviewController.shared.isFrozenForScreenshot = true
            DockPreviewController.shared.hoverMonitor.armScreenshotHold(duration: 6.0)
        }
        let menuPanelWasVisible = StatusItemController.shared?.isPanelVisible ?? false
        if menuPanelWasVisible {
            StatusItemController.shared?.isFrozenForScreenshot = true
        }

        onBeforeCaptureHideUI?()
        var excludedIDs = Set<CGWindowID>()
        if let previewID = quickPreviewController.panelWindowID {
            excludedIDs.insert(previewID)
        }
        quickPreviewController.dismiss()

        if let existingOverlay = overlayWindow, existingOverlay.windowNumber > 0 {
            excludedIDs.insert(CGWindowID(existingOverlay.windowNumber))
        }

        let mouse = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = targetScreen else {
            Self.releaseScreenshotFreeze(clearHold: false)
            return
        }
        let targetDisplayID = ScreenshotScreenCapturer.displayID(for: screen)
        let screenFrame = screen.frame
        let scaleFactor = max(1.0, screen.backingScaleFactor)
        let captureTask = Task(priority: .userInitiated) {
            await ScreenshotScreenCapturer.captureFrozenScreen(
                displayID: targetDisplayID,
                screenSize: screenFrame.size,
                scaleFactor: scaleFactor,
                excludedWindowIDs: excludedIDs
            )
        }
        let windowsSnapshot = interactive
            ? ScreenshotScreenCapturer.enumerateCapturableWindows(
                on: screenFrame,
                excludedWindowIDs: excludedIDs
            )
            : []
        ScreenshotLatencyTrace.mark("enum")

        Task(priority: .userInitiated) { [weak self] in
            guard let self else {
                await MainActor.run { Self.releaseScreenshotFreeze(clearHold: false) }
                return
            }

            guard let frozenCGImage = await captureTask.value else {
                await MainActor.run { Self.releaseScreenshotFreeze(clearHold: false) }
                return
            }

            await MainActor.run {
                ScreenshotLatencyTrace.mark("hop")
                if interactive {
                    let resolvedScreen = NSScreen.screens.first(where: {
                        ScreenshotScreenCapturer.displayID(for: $0) == targetDisplayID
                    }) ?? NSScreen.main ?? NSScreen.screens.first
                    guard let resolvedScreen else {
                        Self.releaseScreenshotFreeze(clearHold: false)
                        return
                    }
                    self.presentInteractiveOverlay(
                        frozenImage: frozenCGImage,
                        screen: resolvedScreen,
                        scaleFactor: scaleFactor,
                        windows: windowsSnapshot
                    )
                } else {
                    Self.releaseScreenshotFreeze(clearHold: true)
                    let result = ScreenshotCaptureResult(
                        cgImage: ScreenshotRenderer.createOwnedBitmapCopy(of: frozenCGImage),
                        pointSize: screenFrame.size,
                        scaleFactor: scaleFactor,
                        sourceMode: .fullScreen
                    )
                    self.handleCompletedCapture(result)
                }
            }
        }
    }

    private static func releaseScreenshotFreeze(clearHold: Bool) {
        DockPreviewController.shared.isFrozenForScreenshot = false
        if clearHold {
            DockPreviewController.shared.hoverMonitor.clearScreenshotHold()
        }
        StatusItemController.shared?.isFrozenForScreenshot = false
    }

    private func finishOverlayCapture(_ result: ScreenshotCaptureResult, then action: (ScreenshotCaptureResult) -> Void) {
        dismissSelectionOverlay()
        recordAndCopy(result)
        action(result)
    }

    private func presentInteractiveOverlay(
        frozenImage: CGImage,
        screen: NSScreen,
        scaleFactor: CGFloat,
        windows: [ScreenshotCapturableWindow]
    ) {
        dismissSelectionOverlay()

        let vm = ScreenshotSelectionOverlayViewModel(
            frozenImage: frozenImage,
            screenFrame: screen.frame,
            scaleFactor: scaleFactor,
            capturableWindows: windows,
            showMagnifierLoupe: featureToggles.screenshotShowMagnifierLoupe,
            topSafeInset: ScreenshotSelectionOverlayViewModel.resolveTopSafeInset(for: screen)
        )
        let mouse = NSEvent.mouseLocation
        let initialLocal = CGPoint(
            x: mouse.x - screen.frame.minX,
            y: screen.frame.maxY - mouse.y
        )
        vm.updateHover(localTopLeftPoint: initialLocal)
        self.activeOverlayViewModel = vm
        ScreenshotLatencyTrace.mark("vm")

        let window = reusableOverlayWindow ?? ScreenshotSelectionOverlayWindow(screen: screen)
        reusableOverlayWindow = window
        if window.frame != screen.frame {
            window.setFrame(screen.frame, display: false)
        }
        window.onCancel = { [weak self] in
            self?.cancelSelectionOverlay()
        }
        window.onConfirmDefault = { [weak self] in
            self?.confirmSelectionOverlayDefault()
        }

        let overlayView = ScreenshotSelectionOverlayView(
            viewModel: vm,
            onFinishWithDefaultAction: { [weak self] result in
                guard let self else { return }
                self.dismissSelectionOverlay()
                self.handleCompletedCapture(result)
            },
            onOpenEditor: { [weak self] result in
                self?.finishOverlayCapture(result) {
                    ScreenshotEditorWindowController.shared.openEditor(with: $0)
                }
            },
            onPinToScreen: { [weak self] result in
                self?.finishOverlayCapture(result) {
                    _ = self?.pinController.pinImage($0)
                }
            },
            onSaveToDesktop: { [weak self] result in
                self?.finishOverlayCapture(result) {
                    self?.quickPreviewController.show(for: $0)
                    _ = self?.quickPreviewController.saveToDesktop()
                }
            },
            onCancel: { [weak self] in
                self?.cancelSelectionOverlay()
            }
        )

        let hostingView = FirstMouseOverlayHostingView(rootView: overlayView)
        hostingView.frame = CGRect(origin: .zero, size: screen.frame.size)
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView
        self.overlayWindow = window
        self.isSelectionOverlayActive = true

        installOverlayKeyHandlers()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(window)
        ScreenshotLatencyTrace.mark("ordered")
        firstFrameProbe.arm(on: hostingView)
        NSCursor.crosshair.push()
    }

    public func cancelSelectionOverlay() {
        dismissSelectionOverlay()
    }

    public func confirmSelectionOverlayDefault() {
        guard let vm = activeOverlayViewModel else { return }
        if vm.selectionRect.width >= 6,
           vm.selectionRect.height >= 6,
           let result = vm.makeCroppedCaptureResult(forLocalTopLeftRect: vm.selectionRect) {
            dismissSelectionOverlay()
            handleCompletedCapture(result)
        } else if vm.phase == .hoveringWindows,
                  let result = vm.makeFullScreenCaptureResult() {
            dismissSelectionOverlay()
            handleCompletedCapture(result)
        }
    }

    public func dismissSelectionOverlay() {
        removeOverlayKeyHandlers()

        let wasActive = isSelectionOverlayActive
        if wasActive {
            NSCursor.pop()
        }
        overlayWindow?.orderOut(nil)
        overlayWindow?.contentView = nil
        overlayWindow = nil
        activeOverlayViewModel = nil
        isSelectionOverlayActive = false
        if wasActive {
            Self.releaseScreenshotFreeze(clearHold: true)
            IconUnlockToastController.shared.flushPendingQueueIfReady()
        }
    }

    /// Mounts overlay-scoped key handlers so pressing `ESC` immediately cancels the screenshot
    /// even before the user clicks/drags inside the overlay (including when `.accessory` activation
    /// has not yet taken key focus or when on a full-screen Space), without requiring Accessibility
    /// permission and without leaking `ESC` to the underlying application.
    private func installOverlayKeyHandlers() {
        removeOverlayKeyHandlers()
        guard enableSystemSideEffects else { return }

        overlayLocalKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isSelectionOverlayActive else { return event }
            if event.keyCode == 53 { // ESC
                self.cancelSelectionOverlay()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
                self.confirmSelectionOverlayDefault()
                return nil
            }
            return event
        }

        // Temporary Carbon global hotkey for bare ESC (keyCode 53, modifiers 0) strictly scoped to overlay lifetime.
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        var handlerRef: EventHandlerRef?
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, hotKeyID.signature == 0x414C5353, hotKeyID.id == 199 else {
                    return OSStatus(eventNotHandledErr)
                }
                let controller = Unmanaged<ScreenshotController>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    if controller.isSelectionOverlayActive {
                        controller.cancelSelectionOverlay()
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )

        if installStatus == noErr, let handlerRef {
            overlayEscapeEventHandlerRef = handlerRef
            var escRef: EventHotKeyRef?
            let escID = EventHotKeyID(signature: 0x414C5353, id: 199)
            if RegisterEventHotKey(
                UInt32(kVK_Escape),
                0,
                escID,
                GetApplicationEventTarget(),
                0,
                &escRef
            ) == noErr {
                overlayEscapeHotKeyRef = escRef
            } else {
                RemoveEventHandler(handlerRef)
                overlayEscapeEventHandlerRef = nil
            }
        }
    }

    private func removeOverlayKeyHandlers() {
        if let overlayLocalKeyMonitor {
            NSEvent.removeMonitor(overlayLocalKeyMonitor)
            self.overlayLocalKeyMonitor = nil
        }
        if let overlayEscapeHotKeyRef {
            UnregisterEventHotKey(overlayEscapeHotKeyRef)
            self.overlayEscapeHotKeyRef = nil
        }
        if let overlayEscapeEventHandlerRef {
            RemoveEventHandler(overlayEscapeEventHandlerRef)
            self.overlayEscapeEventHandlerRef = nil
        }
    }

    // MARK: - Post-Capture Routing

    public func handleCompletedCapture(_ result: ScreenshotCaptureResult) {
        recordAndCopy(result)

        guard enableSystemSideEffects else { return }

        switch featureToggles.screenshotAfterCaptureAction {
        case .quickPreviewAndCopy:
            quickPreviewController.show(for: result)
        case .openEditorDirectly:
            ScreenshotEditorWindowController.shared.openEditor(with: result)
        case .copyOnly:
            break
        }
    }

    private func recordAndCopy(_ result: ScreenshotCaptureResult) {
        featureToggles.recordScreenshotCompleted()
        if enableSystemSideEffects {
            if featureToggles.screenshotAutoCopyToClipboard || featureToggles.screenshotAfterCaptureAction == .copyOnly {
                ScreenshotRenderer.copyToPasteboard(result.cgImage, pointSize: result.pointSize)
            }
            if featureToggles.screenshotPlayShutterSound {
                ShutterSoundEngine.shared.play(toggles: featureToggles)
            }
        }
    }

    // MARK: - Carbon Global HotKeys (IDs 101...104 for Customizable Screenshot Modes)

    private func registerGlobalHotKeys() {
        unregisterGlobalHotKeys()

        let interactiveSC = featureToggles.screenshotInteractiveShortcut
        let fullScreenSC = featureToggles.screenshotFullScreenShortcut
        let delayedSC = featureToggles.screenshotDelayedShortcut
        let clipboardSC = featureToggles.screenshotClipboardShortcut

        guard interactiveSC.isEnabled || fullScreenSC.isEnabled || delayedSC.isEnabled || clipboardSC.isEnabled else {
            return
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr, hotKeyID.signature == 0x414C5353 else {
                    return OSStatus(eventNotHandledErr)
                }
                let controller = Unmanaged<ScreenshotController>.fromOpaque(userData).takeUnretainedValue()
                switch hotKeyID.id {
                case 101:
                    ScreenshotLatencyTrace.begin(eventTime: GetEventTime(event))
                    DispatchQueue.main.async {
                        controller.triggerCapture(mode: .interactive)
                    }
                    return noErr
                case 102:
                    DispatchQueue.main.async {
                        controller.triggerCapture(mode: .fullScreen)
                    }
                    return noErr
                case 103:
                    DispatchQueue.main.async {
                        controller.triggerCapture(mode: .delayed3s)
                    }
                    return noErr
                case 104:
                    DispatchQueue.main.async {
                        controller.triggerCapture(mode: .clipboard)
                    }
                    return noErr
                default:
                    return OSStatus(eventNotHandledErr)
                }
            },
            1,
            &eventType,
            selfPtr,
            &carbonEventHandlerRef
        )

        guard status == noErr else { return }

        if interactiveSC.isEnabled {
            var sRef: EventHotKeyRef?
            let sID = EventHotKeyID(signature: 0x414C5353, id: 101)
            if RegisterEventHotKey(
                UInt32(interactiveSC.keyCode),
                interactiveSC.carbonModifiers,
                sID,
                GetApplicationEventTarget(),
                0,
                &sRef
            ) == noErr {
                self.interactiveHotKeyRef = sRef
            }
        }

        if fullScreenSC.isEnabled {
            var fRef: EventHotKeyRef?
            let fID = EventHotKeyID(signature: 0x414C5353, id: 102)
            if RegisterEventHotKey(
                UInt32(fullScreenSC.keyCode),
                fullScreenSC.carbonModifiers,
                fID,
                GetApplicationEventTarget(),
                0,
                &fRef
            ) == noErr {
                self.fullScreenHotKeyRef = fRef
            }
        }

        if delayedSC.isEnabled {
            var dRef: EventHotKeyRef?
            let dID = EventHotKeyID(signature: 0x414C5353, id: 103)
            if RegisterEventHotKey(
                UInt32(delayedSC.keyCode),
                delayedSC.carbonModifiers,
                dID,
                GetApplicationEventTarget(),
                0,
                &dRef
            ) == noErr {
                self.delayedHotKeyRef = dRef
            }
        }

        if clipboardSC.isEnabled {
            var cRef: EventHotKeyRef?
            let cID = EventHotKeyID(signature: 0x414C5353, id: 104)
            if RegisterEventHotKey(
                UInt32(clipboardSC.keyCode),
                clipboardSC.carbonModifiers,
                cID,
                GetApplicationEventTarget(),
                0,
                &cRef
            ) == noErr {
                self.clipboardHotKeyRef = cRef
            }
        }
    }

    private func unregisterGlobalHotKeys() {
        if let interactiveHotKeyRef {
            UnregisterEventHotKey(interactiveHotKeyRef)
            self.interactiveHotKeyRef = nil
        }
        if let fullScreenHotKeyRef {
            UnregisterEventHotKey(fullScreenHotKeyRef)
            self.fullScreenHotKeyRef = nil
        }
        if let delayedHotKeyRef {
            UnregisterEventHotKey(delayedHotKeyRef)
            self.delayedHotKeyRef = nil
        }
        if let clipboardHotKeyRef {
            UnregisterEventHotKey(clipboardHotKeyRef)
            self.clipboardHotKeyRef = nil
        }
        if let carbonEventHandlerRef {
            RemoveEventHandler(carbonEventHandlerRef)
            self.carbonEventHandlerRef = nil
        }
    }
}
