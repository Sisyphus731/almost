import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation

/// Coordinates the lifecycle of Clean Mode:
/// - Strict separation between `FeatureToggles.isCleanModeFeatureEnabled` (module availability)
///   and `CleanModeController.isActive` (blackout screen & input lock state).
/// - Multi-screen pure black overlay management (`CleanModeOverlayWindow`) with hotplug adaptation.
/// - Presentation options (`[.hideDock, .hideMenuBar]`) and balanced cursor hiding/restoration.
/// - `InputEventBlocker` + thread-safe 6x `⌘ Command` `CommandSequenceDetector`.
/// - Safety fuses that prevent entering a black screen without an active event tap and automatically
///   tear down the black screen if the event tap ever becomes disabled or invalid.
public final class CleanModeController: ObservableObject {
    public static let shared = CleanModeController()

    /// Whether Clean Mode (black screen + keyboard/mouse/trackpad lock) is currently active.
    /// Always `false` at launch! Never auto-activated by enabling `isCleanModeFeatureEnabled`.
    @Published public private(set) var isActive: Bool = false

    @Published public private(set) var currentUnlockCount: Int = 0

    @Published public private(set) var isHUDDimmed: Bool = false

    public let requiredUnlockTapCount: Int = FeatureToggles.Defaults.cleanModeUnlockTapCount

    /// Seconds of inactivity before the central Liquid Glass hint capsule dims to prevent screen burn-in.
    public var hudAutoDimDelay: TimeInterval = 4.0

    public var hudOpacity: Double {
        if currentUnlockCount > 0 {
            return 1.0
        }
        return isHUDDimmed ? 0.18 : 0.90
    }

    public let featureToggles: FeatureToggles
    public let permissionsManager: PermissionsManager
    public let commandDetector: CommandSequenceDetector
    public let inputBlocker: InputEventBlocker
    public let inputSourceGuard: CleanModeInputSourceGuard

    public var overlayWindowCount: Int {
        overlayWindows.count
    }

    private let enableSystemSideEffects: Bool
    private let customEventTapStarter: (() -> Bool)?
    private let customEventTapStopper: (() -> Void)?
    private let customPermissionPromptHandler: (() -> Void)?

    private var overlayWindows: [CleanModeOverlayWindow] = []
    private var previousFrontmostApplication: NSRunningApplication?
    private var engagedAtTimestamp: TimeInterval?
    private var screenParametersObserver: NSObjectProtocol?
    private var sessionResignObserver: NSObjectProtocol?
    private var workspaceSleepObserver: NSObjectProtocol?
    private var appActivationObserver: NSObjectProtocol?
    private var postActivationWorkItems: [DispatchWorkItem] = []
    private var hudDimWorkItem: DispatchWorkItem?
    private var watchdogTimer: Timer?
    private var isCursorHidden: Bool = false
    private var cancellables = Set<AnyCancellable>()

    public init(
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        enableSystemSideEffects: Bool = true,
        eventTapStarter: (() -> Bool)? = nil,
        eventTapStopper: (() -> Void)? = nil,
        permissionPromptHandler: (() -> Void)? = nil,
        inputSourceGuard: CleanModeInputSourceGuard? = nil
    ) {
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.enableSystemSideEffects = enableSystemSideEffects
        self.customEventTapStarter = eventTapStarter
        self.customEventTapStopper = eventTapStopper
        self.customPermissionPromptHandler = permissionPromptHandler

        let detector = CommandSequenceDetector(
            targetCount: FeatureToggles.Defaults.cleanModeUnlockTapCount,
            maxInterval: featureToggles.cleanModeUnlockTimeWindow
        )
        self.commandDetector = detector
        self.inputBlocker = InputEventBlocker(commandDetector: detector)
        self.inputSourceGuard = inputSourceGuard ?? (enableSystemSideEffects ? CleanModeInputSourceGuard() : .noOp())

        // Critical invariant: startup must NEVER enter Clean Mode automatically.
        self.isActive = false
        self.currentUnlockCount = 0

        configureCallbacks()
        bindFeatureToggles()
    }

    deinit {
        if isActive {
            disengage()
        }
    }

    // MARK: - Public Actions

    /// Explicitly engages Clean Mode when the user clicks "立即开启清洁模式" or triggers the shortcut.
    ///
    /// Safety guarantee:
    /// - Does nothing if `featureToggles.isCleanModeFeatureEnabled` is `false`.
    /// - If `CGEvent.tapCreate` fails (e.g. Accessibility / Input Monitoring permission not granted),
    ///   it **NEVER** shows the black overlay, keeps `isActive = false`, and presents the permission guide.
    @discardableResult
    public func engage() -> Bool {
        guard featureToggles.isCleanModeFeatureEnabled else {
            featureToggles.disengageCleanMode()
            return false
        }
        guard !isActive else { return true }

        permissionsManager.refresh()
        commandDetector.maxInterval = featureToggles.cleanModeUnlockTimeWindow
        commandDetector.reset(notify: false)
        currentUnlockCount = 0

        // Attempt to start the event tap before ever darkening the screen (Safety Fuse 2).
        let tapStarted: Bool
        if let customEventTapStarter {
            tapStarted = customEventTapStarter()
        } else if enableSystemSideEffects {
            tapStarted = inputBlocker.start(allowInitialLeftMouseUp: true)
        } else {
            tapStarted = true
        }

        guard tapStarted else {
            isActive = false
            featureToggles.disengageCleanMode()
            presentPermissionGuide()
            return false
        }

        isActive = true
        engagedAtTimestamp = ProcessInfo.processInfo.systemUptime
        featureToggles.engageCleanMode()
        isHUDDimmed = false

        // Switch away from third-party IMEs (e.g. WeType) to system ASCII layout before locking focus.
        _ = inputSourceGuard.engageAndSwitchToASCII()

        if enableSystemSideEffects {
            capturePreviousFrontmostApplication()
            StatusItemController.shared?.closePopover()
            applyPresentationOptionsAndHideCursor()
            showOverlaysForConnectedScreens()
            focusPrimaryOverlayWindow()
            // Re-enforce ASCII synchronously right AFTER overlay activation (macOS TSM restores per-app
            // IME upon activation) and reclaim HID head if WeType boosted on didActivateApplicationNotification.
            inputSourceGuard.enforceASCIIIfNeeded()
            if customEventTapStarter == nil {
                inputBlocker.reassertHeadEventTapIfNeeded()
            }
            installSystemObservers()
            startWatchdogTimer()
            schedulePostActivationHardening()
        }

        scheduleHUDAutoDim()
        return true
    }

    public func disengage() {
        guard isActive else {
            if featureToggles.isCleanModeEngaged {
                featureToggles.disengageCleanMode()
            }
            return
        }

        cancelHUDAutoDim()
        cancelPostActivationHardening()
        stopWatchdogTimer()

        if let customEventTapStopper {
            customEventTapStopper()
        } else if enableSystemSideEffects {
            inputBlocker.stop()
        }

        if enableSystemSideEffects {
            removeSystemObservers()
            hideAllOverlays()
            restorePresentationOptionsAndCursor()
        }

        // Restore the user's original input source AFTER Secure Event Input and the hidden
        // NSSecureTextField are fully torn down so macOS TSM accepts non-ASCII IME selection 1:1.
        _ = inputSourceGuard.restoreIfNeeded()

        if enableSystemSideEffects {
            restorePreviousFrontmostApplication()
        }

        let elapsedCleanSeconds = engagedAtTimestamp.map { max(0, ProcessInfo.processInfo.systemUptime - $0) } ?? 0
        engagedAtTimestamp = nil

        commandDetector.reset(notify: false)
        currentUnlockCount = 0
        isHUDDimmed = false
        isActive = false
        featureToggles.disengageCleanMode()
        if elapsedCleanSeconds > 0 {
            featureToggles.recordCleanSessionDuration(seconds: elapsedCleanSeconds)
        }
        if enableSystemSideEffects {
            IconUnlockToastController.shared.flushPendingQueueIfReady()
        }
    }

    public func notifyUserActivity() {
        guard isActive else { return }
        if isHUDDimmed {
            isHUDDimmed = false
        }
        scheduleHUDAutoDim()
    }

    // MARK: - Internal Wiring & Bindings

    private func configureCallbacks() {
        commandDetector.onProgressChanged = { [weak self] progress in
            guard let self, self.isActive else { return }
            self.currentUnlockCount = progress
            if progress > 0 {
                self.notifyUserActivity()
            }
        }

        commandDetector.onUnlockWithDuration = { [weak self] duration in
            self?.featureToggles.recordFastCleanUnlock(durationSeconds: duration)
        }

        commandDetector.onUnlock = { [weak self] in
            guard let self, self.isActive else { return }
            self.currentUnlockCount = self.requiredUnlockTapCount
            self.disengage()
        }

        inputBlocker.onUserActivity = { [weak self] in
            self?.notifyUserActivity()
        }

        // Safety Fuse 1: Immediately exit Clean Mode if the event tap fails or cannot be re-enabled.
        inputBlocker.onTapAbnormalFailure = { [weak self] in
            guard let self, self.isActive else { return }
            self.disengage()
        }
    }

    private func bindFeatureToggles() {
        featureToggles.$isCleanModeFeatureEnabled
            .sink { [weak self] isFeatureEnabled in
                guard let self else { return }
                if !isFeatureEnabled && self.isActive {
                    self.disengage()
                }
            }
            .store(in: &cancellables)

        featureToggles.$cleanModeUnlockTimeWindow
            .sink { [weak self] newWindow in
                self?.commandDetector.maxInterval = newWindow
            }
            .store(in: &cancellables)
    }

    // MARK: - Overlays, Presentation Options & Cursor Management

    private func showOverlaysForConnectedScreens() {
        let screens = NSScreen.screens
        let targetFrames: [NSRect] = screens.isEmpty
            ? [NSRect(x: 0, y: 0, width: 1440, height: 900)]
            : screens.map(\.frame)

        // Reuse existing overlay windows whose frames match to avoid flicker on redundant notifications.
        var reusable = overlayWindows
        overlayWindows = targetFrames.map { frame in
            if let existingIndex = reusable.firstIndex(where: { $0.frame == frame }) {
                let window = reusable.remove(at: existingIndex)
                window.orderFrontRegardless()
                return window
            }
            let window = CleanModeOverlayWindow(frame: frame, controller: self)
            window.orderFrontRegardless()
            return window
        }

        for unused in reusable {
            unused.orderOut(nil)
            unused.close()
        }

        focusPrimaryOverlayWindow()
    }

    /// Ensures `almost` holds active keyboard focus while `EnableSecureEventInput()` is active so
    /// WindowServer routes 100% of keyboard & modifier (`6x ⌘ Command`) events exclusively to `almost`,
    /// and macOS TSM engages password-field ASCII-only protection against third-party IME hotkeys.
    private func focusPrimaryOverlayWindow() {
        guard let primaryWindow = overlayWindows.first else { return }
        if !NSApp.isActive {
            _ = NSRunningApplication.current.activate(options: [.activateAllWindows])
            NSApp.activate(ignoringOtherApps: true)
        }
        if !primaryWindow.isKeyWindow {
            primaryWindow.makeKeyAndOrderFront(nil)
        }
        primaryWindow.orderFrontRegardless()
        primaryWindow.engageSecureInputFocus()
    }

    private func capturePreviousFrontmostApplication() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.processIdentifier != myPID,
           !frontmost.isTerminated {
            previousFrontmostApplication = frontmost
        } else {
            previousFrontmostApplication = nil
        }
    }

    private func restorePreviousFrontmostApplication() {
        defer { previousFrontmostApplication = nil }
        guard let previous = previousFrontmostApplication,
              !previous.isTerminated else {
            return
        }
        _ = previous.activate()
    }

    private func hideAllOverlays() {
        for window in overlayWindows {
            window.prepareForDismissal()
            window.orderOut(nil)
            window.close()
        }
        overlayWindows.removeAll()
    }

    private func applyPresentationOptionsAndHideCursor() {
        NSApp.presentationOptions = [
            .hideDock,
            .hideMenuBar,
            .disableProcessSwitching,
            .disableHideApplication
        ]
        hideCursorIfNeeded()
    }

    private func restorePresentationOptionsAndCursor() {
        NSApp.presentationOptions = []
        showCursorIfNeeded()
    }

    private func hideCursorIfNeeded() {
        guard !isCursorHidden else { return }
        isCursorHidden = true
        NSCursor.hide()
        CGDisplayHideCursor(CGMainDisplayID())
    }

    private func showCursorIfNeeded() {
        guard isCursorHidden else { return }
        isCursorHidden = false
        CGDisplayShowCursor(CGMainDisplayID())
        NSCursor.unhide()
    }

    // MARK: - System Observers & Watchdog Timer

    private func installSystemObservers() {
        removeSystemObservers()

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isActive else { return }
            self.showOverlaysForConnectedScreens()
        }

        sessionResignObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isActive else { return }
            self.disengage()
        }

        workspaceSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.isActive else { return }
            self.disengage()
        }

        let myPID = ProcessInfo.processInfo.processIdentifier
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, self.isActive else { return }
            let activatedApp = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if activatedApp?.processIdentifier != myPID {
                self.focusPrimaryOverlayWindow()
            }
        }
    }

    private func removeSystemObservers() {
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        if let sessionResignObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sessionResignObserver)
            self.sessionResignObserver = nil
        }
        if let workspaceSleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceSleepObserver)
            self.workspaceSleepObserver = nil
        }
        if let appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appActivationObserver)
            self.appActivationObserver = nil
        }
    }

    private func startWatchdogTimer() {
        stopWatchdogTimer()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.isActive else { return }

            _ = self.commandDetector.expireIfNeeded(now: ProcessInfo.processInfo.systemUptime)

            // Keep CleanModeOverlayWindow focused so Secure Event Input exclusively targets `almost`.
            self.focusPrimaryOverlayWindow()
            self.inputSourceGuard.enforceASCIIIfNeeded()

            if self.customEventTapStarter == nil && !self.inputBlocker.verifyTapHealth() {
                self.disengage()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
    }

    private func stopWatchdogTimer() {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    /// Immediately re-asserts `.cghidEventTap` index-0 priority and ASCII input source shortly after
    /// overlay activation to close the window where third-party IMEs (e.g. WeType) react to
    /// `NSWorkspace.didActivateApplicationNotification` before the first 0.25s watchdog tick.
    private func schedulePostActivationHardening() {
        cancelPostActivationHardening()
        let delays: [TimeInterval] = [0.05, 0.15]
        for delay in delays {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.isActive else { return }
                self.focusPrimaryOverlayWindow()
                self.inputSourceGuard.enforceASCIIIfNeeded()
                if self.customEventTapStarter == nil {
                    self.inputBlocker.reassertHeadEventTapIfNeeded()
                }
            }
            postActivationWorkItems.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        }
    }

    private func cancelPostActivationHardening() {
        for work in postActivationWorkItems {
            work.cancel()
        }
        postActivationWorkItems.removeAll()
    }

    // MARK: - HUD Burn-in Auto-Dimming

    private func scheduleHUDAutoDim() {
        cancelHUDAutoDim()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            if self.currentUnlockCount == 0 {
                self.isHUDDimmed = true
            }
        }
        hudDimWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + hudAutoDimDelay, execute: work)
    }

    private func cancelHUDAutoDim() {
        hudDimWorkItem?.cancel()
        hudDimWorkItem = nil
    }

    // MARK: - Permission Guidance (Safety Fuse 2)

    private func presentPermissionGuide() {
        if let customPermissionPromptHandler {
            customPermissionPromptHandler()
            return
        }
        guard enableSystemSideEffects else { return }

        SettingsWindowController.shared.showSettings(selecting: .permissionsAndAbout)

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "需要开启「辅助功能」与「输入监控」权限"
        alert.informativeText = """
        开启清洁模式需要拦截全屏键鼠输入，并监听「连按 6 次 ⌘ Command 键」以安全退出。

        请先在系统设置中授予 almost「辅助功能 (Accessibility)」与「输入监控 (Input Monitoring)」权限。在权限就绪前，almost 不会进入黑屏锁定状态。
        """
        alert.addButton(withTitle: "前往系统设置授权")
        alert.addButton(withTitle: "稍后")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if !permissionsManager.isAccessibilityGranted {
                permissionsManager.requestAccessibility(openSettingsIfDenied: true)
            }
            if !permissionsManager.isInputMonitoringGranted {
                permissionsManager.requestInputMonitoring(openSettingsIfDenied: true)
            }
        }
    }
}
