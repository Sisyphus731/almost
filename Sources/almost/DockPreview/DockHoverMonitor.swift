import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

// MARK: - Runtime Dock Hover & Hotkey Monitor

public final class DockHoverMonitor {
    public static let ansiDKeyCode: UInt16 = 2
    public static let ansiMKeyCode: UInt16 = 46
    public static let escapeKeyCode: UInt16 = 53

    public let stateMachine: DockHoverStateMachine
    public private(set) var isMonitoring: Bool = false
    public var isHoverTriggerEnabled: Bool = true

    public var onAction: ((DockHoverStateMachine.Action) -> Void)?
    public var panelFrameProvider: (() -> CGRect?)?
    public var corridorProvider: (() -> DockHoverCorridor?)?
    public var tileHitTester: ((CGPoint, CGFloat) -> DockTileItem?)?

    private struct PendingDockTileClick {
        let tile: DockTileItem
        let downPoint: CGPoint
        let wasFrontmostWithVisibleWindow: Bool
        let timestamp: TimeInterval
    }

    private var globalMouseMoveMonitor: Any?
    private var localMouseMoveMonitor: Any?
    private var globalMouseDownMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var globalKeyDownMonitor: Any?
    private var localKeyDownMonitor: Any?
    private var globalFlagsChangedMonitor: Any?
    private var localFlagsChangedMonitor: Any?
    private var fallbackTimer: Timer?
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var pendingDockTileClick: PendingDockTileClick?
    /// Tracks which app owned the #1 topmost visible layer-0 window on screen while hovering (before leftMouseDown),
    /// preventing a race where Dock.app activates a background app on mouse-down before our global monitor runs.
    private var lastPreClickFrontmostAppPID: pid_t?
    private var lastPreClickTopmostWindowPID: pid_t?

    private var cachedDockPreferences = DockPreferences.readFromSystem()
    private var lastPreferenceRefreshTime: TimeInterval = 0
    private var lastSampledTimestamp: TimeInterval = 0
    private var screenshotHoldUntil: TimeInterval = 0
    private static let minimumSampleInterval: TimeInterval = 1.0 / 60.0
    /// Generous extra wake-up margin (in points) beyond `dockProximityBand` so fast mouse sweeps
    /// or auto-hidden Dock reveal immediately wake the 20Hz hover timer without sluggishness,
    /// while keeping CPU at ~0% whenever the pointer is resting or working away from the Dock.
    public static let dockWakeUpExtraMargin: CGFloat = 96.0

    public var isFallbackTimerActive: Bool {
        fallbackTimer?.isValid == true
    }

    public var isScreenshotHoldActive: Bool {
        if DockPreviewController.shared.isFrozenForScreenshot || ScreenshotController.shared.isSelectionOverlayActive {
            return true
        }
        return ProcessInfo.processInfo.systemUptime < screenshotHoldUntil
    }

    public func armScreenshotHold(duration: TimeInterval = 4.5) {
        guard stateMachine.isPanelActiveState else { return }
        stateMachine.cancelPendingHideForScreenshot()
        screenshotHoldUntil = max(screenshotHoldUntil, ProcessInfo.processInfo.systemUptime + duration)
    }

    public func clearScreenshotHold() {
        screenshotHoldUntil = 0
    }

    public func notifyExternalAppActivated(pid: pid_t) {
        if NSEvent.pressedMouseButtons == 0 {
            lastPreClickFrontmostAppPID = pid
            lastPreClickTopmostWindowPID = DockPreviewController.shared.windowEnumerator.topmostOnScreenLayer0Window()?.pid ?? pid
        }
    }

    /// Clears pre-click topmost tracking for `pid` when its window is minimized so the very next click restores it.
    public func notifyWindowMinimized(pid: pid_t) {
        if lastPreClickTopmostWindowPID == pid {
            lastPreClickTopmostWindowPID = -1
        }
    }

    public init(
        hoverDelay: TimeInterval = FeatureToggles.Defaults.dockPreviewHoverDelay,
        tileHitTester: ((CGPoint, CGFloat) -> DockTileItem?)? = nil
    ) {
        self.stateMachine = DockHoverStateMachine(hoverDelay: hoverDelay)
        self.tileHitTester = tileHitTester
    }

    deinit {
        stop()
    }

    // MARK: - Hotkey Matching Helper

    public static func isOverviewHotkey(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        let relevant = modifierFlags.intersection([.command, .option, .control, .shift])
        return keyCode == ansiDKeyCode && relevant == [.command, .option]
    }

    // MARK: - Start & Stop Lifecycle

    public func start() {
        guard !isMonitoring else { return }
        isMonitoring = true
        cachedDockPreferences = DockPreferences.readFromSystem()
        lastPreferenceRefreshTime = ProcessInfo.processInfo.systemUptime

        installMouseMonitors()
        installKeyboardMonitors()
        registerCarbonHotKey()
        updateFallbackTimerLifecycle(for: NSEvent.mouseLocation)
    }

    public func stop() {
        removeMouseMonitors()
        removeKeyboardMonitors()
        unregisterCarbonHotKey()
        stopFallbackTimer()
        isMonitoring = false
        let action = stateMachine.reset()
        if action != .none {
            onAction?(action)
        }
    }

    public func updateHoverDelay(_ seconds: TimeInterval) {
        stateMachine.hoverDelay = FeatureToggles.sanitizeHoverDelay(seconds)
    }

    // MARK: - Event Monitors

    private func installMouseMonitors() {
        removeMouseMonitors()

        globalMouseMoveMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged]
        ) { [weak self] _ in
            self?.samplePointerNow(throttled: true)
        }

        localMouseMoveMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved]
        ) { [weak self] event in
            self?.samplePointerNow(throttled: true)
            return event
        }

        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self, self.isMonitoring else { return }
            if self.isScreenshotHoldActive {
                return
            }
            let point = NSEvent.mouseLocation
            let primaryHeight = DockPreviewLayoutCalculator.primaryScreenHeight()

            if event.type == .leftMouseDown,
               event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
               let tile = self.resolveHoveredTile(at: point, primaryHeight: primaryHeight),
               tile.isRunning {
                let liveFrontmost = DockPreviewController.shared.isAppFrontmostWithVisibleActiveSpaceWindow(pid: tile.pid)
                let preClickMatches: Bool = {
                    if let preApp = self.lastPreClickFrontmostAppPID,
                       let preTopWin = self.lastPreClickTopmostWindowPID {
                        return preApp == tile.pid && preTopWin == tile.pid
                    }
                    if let hoverStartPID = DockPreviewController.shared.topmostAppPIDAtHoverStart {
                        return hoverStartPID == tile.pid
                    }
                    return false
                }()
                let wasFrontmost = liveFrontmost && preClickMatches
                self.pendingDockTileClick = PendingDockTileClick(
                    tile: tile,
                    downPoint: point,
                    wasFrontmostWithVisibleWindow: wasFrontmost,
                    timestamp: ProcessInfo.processInfo.systemUptime
                )
            } else {
                self.pendingDockTileClick = nil
            }

            let action = self.stateMachine.handleMouseDown(
                appKitPoint: point,
                panelFrame: self.panelFrameProvider?()
            )
            if action != .none {
                self.onAction?(action)
            }
        }

        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseUp]
        ) { [weak self] event in
            guard let self, self.isMonitoring else { return }
            guard let pending = self.pendingDockTileClick else { return }
            self.pendingDockTileClick = nil

            let now = ProcessInfo.processInfo.systemUptime
            guard now - pending.timestamp <= 0.85,
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            else {
                return
            }

            let upPoint = NSEvent.mouseLocation
            let dragDist = hypot(upPoint.x - pending.downPoint.x, upPoint.y - pending.downPoint.y)
            guard dragDist <= 18.0 else { return }

            let tileToToggle = pending.tile
            let wasFrontmost = pending.wasFrontmostWithVisibleWindow
            if wasFrontmost {
                // App will now be minimized -> next click on same icon without moving should bring it to front
                self.lastPreClickTopmostWindowPID = -1
            } else {
                // App will now be brought to front -> next click on same icon without moving should minimize it
                self.lastPreClickFrontmostAppPID = tileToToggle.pid
                self.lastPreClickTopmostWindowPID = tileToToggle.pid
            }

            // Run 45ms after leftMouseUp so Dock.app finishes its native click handler first without conflict
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.045) {
                DockPreviewController.shared.handleDockTileClickToggle(
                    for: tileToToggle,
                    wasFrontmostWithVisibleWindow: wasFrontmost
                )
            }
        }
    }

    private static let trackedModifierMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    private func emit(_ action: DockHoverStateMachine.Action) {
        if action != .none {
            onAction?(action)
        }
    }

    private func removeMonitor(_ monitor: inout Any?) {
        if let active = monitor {
            NSEvent.removeMonitor(active)
            monitor = nil
        }
    }

    private static func hasMultiModifierChord(_ flags: NSEvent.ModifierFlags) -> Bool {
        let mods = flags.intersection(trackedModifierMask)
        let count = (mods.contains(.command) ? 1 : 0)
            + (mods.contains(.option) ? 1 : 0)
            + (mods.contains(.control) ? 1 : 0)
            + (mods.contains(.shift) ? 1 : 0)
        return count >= 2
    }

    private func removeMouseMonitors() {
        removeMonitor(&globalMouseMoveMonitor)
        removeMonitor(&localMouseMoveMonitor)
        removeMonitor(&globalMouseDownMonitor)
        removeMonitor(&globalMouseUpMonitor)
        pendingDockTileClick = nil
    }

    private func installKeyboardMonitors() {
        removeKeyboardMonitors()

        globalKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            self?.handleKeyEvent(event)
        }

        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if self?.handleKeyEvent(event) == true {
                return nil
            }
            return event
        }

        globalFlagsChangedMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.handleFlagsChangedEvent(event)
        }

        localFlagsChangedMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            self?.handleFlagsChangedEvent(event)
            return event
        }
    }

    private func removeKeyboardMonitors() {
        removeMonitor(&globalKeyDownMonitor)
        removeMonitor(&localKeyDownMonitor)
        removeMonitor(&globalFlagsChangedMonitor)
        removeMonitor(&localFlagsChangedMonitor)
    }

    private func handleFlagsChangedEvent(_ event: NSEvent) {
        guard isMonitoring, stateMachine.isPanelActiveState else { return }
        // Only hold the preview panel for multi-modifier screenshot chords (e.g. ⌥⌘, ⌃⌘, ⇧⌘, ⌃⇧),
        // never on a single ⌘ key press so native shortcuts like ⌘M (Minimize), ⌘W, ⌘H work without freezing the panel.
        if Self.hasMultiModifierChord(event.modifierFlags) {
            armScreenshotHold(duration: 4.5)
        }
    }

    @discardableResult
    private func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard isMonitoring else { return false }

        if Self.isOverviewHotkey(keyCode: event.keyCode, modifierFlags: event.modifierFlags) {
            // If Carbon hotkey is installed, Carbon already fires the callback; only handle here if Carbon hotkey wasn't registered.
            if hotKeyRef == nil {
                emit(stateMachine.toggleOverview())
            }
            return true
        }

        if event.keyCode == Self.escapeKeyCode && stateMachine.state != .idle {
            clearScreenshotHold()
            emit(stateMachine.reset())
            return true
        }

        let mods = event.modifierFlags.intersection(Self.trackedModifierMask)

        // Apple native ⌘M (Minimize Window): never block or freeze the panel; keep preview state synchronized
        if event.keyCode == Self.ansiMKeyCode && mods == [.command] {
            clearScreenshotHold()
            if stateMachine.isPanelActiveState {
                DockPreviewController.shared.handleCommandMWhilePreviewVisible()
            }
            return false
        }

        if Self.hasMultiModifierChord(event.modifierFlags) && stateMachine.isPanelActiveState {
            armScreenshotHold(duration: 4.5)
        }

        return false
    }

    // MARK: - Carbon Global Hotkey (⌥⌘D)

    private func registerCarbonHotKey() {
        unregisterCarbonHotKey()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return noErr }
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
                guard err == noErr, hotKeyID.id == 1 else { return noErr }
                let monitor = Unmanaged<DockHoverMonitor>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    guard monitor.isMonitoring else { return }
                    let action = monitor.stateMachine.toggleOverview()
                    if action != .none {
                        monitor.onAction?(action)
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        guard status == noErr else { return }

        let hotKeyID = EventHotKeyID(signature: OSType(0x414C_4D44), id: 1) // 'ALMD'
        var ref: EventHotKeyRef?
        let regStatus = RegisterEventHotKey(
            UInt32(Self.ansiDKeyCode),
            UInt32(cmdKey | optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        if regStatus == noErr {
            hotKeyRef = ref
        }
    }

    private func unregisterCarbonHotKey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    // MARK: - Event-Driven Fallback Timer & Pointer Sampling

    private func ensureFallbackTimerRunning() {
        guard isMonitoring else { return }
        if fallbackTimer?.isValid == true {
            return
        }
        startFallbackTimer()
    }

    private func startFallbackTimer() {
        stopFallbackTimer()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, self.isMonitoring else { return }
            self.handleFallbackTimerTick()
        }
        timer.tolerance = 0.015
        RunLoop.main.add(timer, forMode: .common)
        fallbackTimer = timer
    }

    private func stopFallbackTimer() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    /// Keeps the 20Hz fallback timer running ONLY when a hover transition is active or the pointer
    /// is inside the generous Dock wake-up band (`dockProximityBand + 96pt`), putting it cleanly to sleep
    /// when idle away from the Dock.
    public func updateFallbackTimerLifecycle(for appKitPoint: CGPoint) {
        guard isMonitoring else {
            stopFallbackTimer()
            return
        }
        switch stateMachine.state {
        case .pendingHover, .showingHover, .pendingSwitch, .pendingHide:
            ensureFallbackTimerRunning()
        case .showingOverview:
            stopFallbackTimer()
        case .idle:
            if isHoverTriggerEnabled && isPointInDockWakeBand(appKitPoint) {
                ensureFallbackTimerRunning()
            } else {
                stopFallbackTimer()
            }
        }
    }

    private func handleFallbackTimerTick() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastPreferenceRefreshTime >= 8.0 {
            cachedDockPreferences = DockPreferences.readFromSystem()
            lastPreferenceRefreshTime = now
        }

        switch stateMachine.state {
        case .pendingHover, .showingHover, .pendingSwitch, .pendingHide:
            samplePointerNow(throttled: false)
        case .idle:
            let point = NSEvent.mouseLocation
            if isHoverTriggerEnabled && isPointInDockWakeBand(point) {
                if isPointNearCurrentScreenDock(point) {
                    samplePointerNow(throttled: false)
                }
            } else {
                stopFallbackTimer()
            }
        case .showingOverview:
            stopFallbackTimer()
        }
    }

    private func samplePointerNow(throttled: Bool) {
        guard isMonitoring else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if throttled && (now - lastSampledTimestamp < Self.minimumSampleInterval) {
            return
        }
        lastSampledTimestamp = now

        if case .showingOverview = stateMachine.state {
            stopFallbackTimer()
            return
        }

        if isScreenshotHoldActive && stateMachine.isPanelActiveState {
            stateMachine.cancelPendingHideForScreenshot()
            return
        }

        if !isHoverTriggerEnabled {
            emit(stateMachine.reset())
            stopFallbackTimer()
            return
        }

        let appKitPoint = NSEvent.mouseLocation

        // Fast idle exit: when completely idle and outside the generous Dock wake-up band,
        // keep the 20Hz timer asleep and skip all Accessibility / WindowServer queries.
        if case .idle = stateMachine.state {
            if now - lastPreferenceRefreshTime >= 8.0 {
                cachedDockPreferences = DockPreferences.readFromSystem()
                lastPreferenceRefreshTime = now
            }
            guard isPointInDockWakeBand(appKitPoint) else {
                stopFallbackTimer()
                return
            }
            ensureFallbackTimerRunning()
            guard isPointNearCurrentScreenDock(appKitPoint) else {
                return
            }
        }

        let panelFrame = panelFrameProvider?()
        let corridor = corridorProvider?()

        if NSEvent.pressedMouseButtons == 0 && (stateMachine.isPanelActiveState || isPointNearCurrentScreenDock(appKitPoint)) {
            lastPreClickFrontmostAppPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            lastPreClickTopmostWindowPID = DockPreviewController.shared.windowEnumerator.topmostOnScreenLayer0Window()?.pid
        }

        // Fast-path: if pointer is inside the open preview panel, skip Accessibility Dock hit-test
        if let panelFrame,
           panelFrame.insetBy(
               dx: -DockPreviewLayoutCalculator.panelStayMargin,
               dy: -DockPreviewLayoutCalculator.panelStayMargin
           ).contains(appKitPoint) {
            emit(
                stateMachine.evaluate(
                    appKitPoint: appKitPoint,
                    hoveredTile: nil,
                    panelFrame: panelFrame,
                    corridor: corridor,
                    timestamp: now
                )
            )
            updateFallbackTimerLifecycle(for: appKitPoint)
            return
        }

        let hoveredTile = resolveHoveredTile(
            at: appKitPoint,
            primaryHeight: DockPreviewLayoutCalculator.primaryScreenHeight()
        )

        emit(
            stateMachine.evaluate(
                appKitPoint: appKitPoint,
                hoveredTile: hoveredTile,
                panelFrame: panelFrame,
                corridor: corridor,
                timestamp: now
            )
        )
        updateFallbackTimerLifecycle(for: appKitPoint)
    }

    private func resolveHoveredTile(at appKitPoint: CGPoint, primaryHeight: CGFloat) -> DockTileItem? {
        guard isPointNearCurrentScreenDock(appKitPoint) else { return nil }
        let axPoint = DockPreviewLayoutCalculator.axPoint(
            fromAppKit: appKitPoint,
            primaryScreenHeight: primaryHeight
        )
        if let customTester = tileHitTester {
            return customTester(axPoint, primaryHeight)
        }
        return DockTileResolver.shared.hitTestRunningDockTile(
            atAXPoint: axPoint,
            primaryScreenHeight: primaryHeight
        )
    }

    private func isPointNearCurrentScreenDock(_ appKitPoint: CGPoint, extraMargin: CGFloat = 0) -> Bool {
        let screen = NSScreen.screens.first { NSMouseInRect(appKitPoint, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screenFrame = screen?.frame else { return true }
        return DockPreviewLayoutCalculator.isPointNearDock(
            appKitPoint,
            screenFrame: screenFrame,
            preferences: cachedDockPreferences,
            extraMargin: extraMargin
        )
    }

    private func isPointInDockWakeBand(_ appKitPoint: CGPoint) -> Bool {
        isPointNearCurrentScreenDock(appKitPoint, extraMargin: Self.dockWakeUpExtraMargin)
    }
}
