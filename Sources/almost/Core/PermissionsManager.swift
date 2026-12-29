import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation

public enum PermissionKind: String, CaseIterable, Identifiable {
    case accessibility
    case inputMonitoring
    case screenRecording

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .accessibility:
            return "辅助功能"
        case .inputMonitoring:
            return "输入监控"
        case .screenRecording:
            return "屏幕录制"
        }
    }

    public var usageDescription: String {
        switch self {
        case .accessibility:
            return "用于清洁模式拦截键鼠误触，以及读取 Dock 图标关联的应用窗口列表。"
        case .inputMonitoring:
            return "用于全局监听连按 6 次 ⌘ Command 键以安全解除清洁模式。"
        case .screenRecording:
            return "用于 Dock 窗口实时缩略预览与区域/全屏高清截图捕获。"
        }
    }

    public var symbolName: String {
        switch self {
        case .accessibility:
            return "hand.raised.fingers.spread.fill"
        case .inputMonitoring:
            return "keyboard.badge.eye.fill"
        case .screenRecording:
            return "rectangle.dashed.badge.record"
        }
    }

    public var tccServiceName: String {
        switch self {
        case .accessibility:
            return "Accessibility"
        case .inputMonitoring:
            return "ListenEvent"
        case .screenRecording:
            return "ScreenCapture"
        }
    }

    public var systemSettingsURL: URL {
        let pane: String
        switch self {
        case .accessibility:
            pane = "Privacy_Accessibility"
        case .inputMonitoring:
            pane = "Privacy_ListenEvent"
        case .screenRecording:
            pane = "Privacy_ScreenCapture"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
    }
}

public final class PermissionsManager: ObservableObject {
    public static let shared = PermissionsManager()

    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isInputMonitoringGranted: Bool = false
    @Published public private(set) var isScreenRecordingGranted: Bool = false

    private let observeAppActivation: Bool
    private let customStatusProber: (() -> (accessibility: Bool, inputMonitoring: Bool, screenRecording: Bool))?
    private var activationObserver: NSObjectProtocol?
    private var pollTimer: Timer?

    /// Exposed for diagnostics and unit tests: `true` only when the 1.5s live polling timer is active
    /// (automatically paused when all 3 macOS permissions are already granted).
    public var isPollingActive: Bool {
        pollTimer?.isValid == true
    }

    public init(
        observeAppActivation: Bool = true,
        customStatusProber: (() -> (accessibility: Bool, inputMonitoring: Bool, screenRecording: Bool))? = nil
    ) {
        self.observeAppActivation = observeAppActivation
        self.customStatusProber = customStatusProber
        refresh()
        if observeAppActivation {
            activationObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.refresh()
            }
            syncPollingTimerState()
        }
    }

    deinit {
        stopLivePolling()
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
        }
    }

    private func startLivePolling() {
        guard pollTimer?.isValid != true else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopLivePolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    private func syncPollingTimerState() {
        guard observeAppActivation else { return }
        if allPermissionsGranted {
            stopLivePolling()
        } else {
            startLivePolling()
        }
    }

    // MARK: - Computed Status

    public var allPermissionsGranted: Bool {
        isAccessibilityGranted && isInputMonitoringGranted && isScreenRecordingGranted
    }

    public var grantedCount: Int {
        [isAccessibilityGranted, isInputMonitoringGranted, isScreenRecordingGranted]
            .filter { $0 }
            .count
    }

    public func isGranted(_ kind: PermissionKind) -> Bool {
        switch kind {
        case .accessibility:
            return isAccessibilityGranted
        case .inputMonitoring:
            return isInputMonitoringGranted
        case .screenRecording:
            return isScreenRecordingGranted
        }
    }

    // MARK: - Synchronous Probing

    public static func checkAccessibility(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            if AXIsProcessTrustedWithOptions(options) {
                return true
            }
        } else if AXIsProcessTrusted() {
            return true
        }
        // Secondary live probe: verify if macOS Accessibility server permits reading Dock's AX children
        return probeAccessibilityViaDock()
    }

    /// Probes whether the current process can actually read Accessibility attributes from `com.apple.dock`.
    private static func probeAccessibilityViaDock() -> Bool {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return false
        }
        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(dockElement, kAXChildrenAttribute as CFString, &value)
        if err == .success, let children = value as? [AXUIElement], !children.isEmpty {
            return true
        }
        return false
    }

    public static func checkInputMonitoring() -> Bool {
        CGPreflightListenEventAccess()
    }

    public static func checkScreenRecording() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    public func refresh() {
        let states: (accessibility: Bool, inputMonitoring: Bool, screenRecording: Bool)
        if let customStatusProber {
            states = customStatusProber()
        } else {
            states = (
                Self.checkAccessibility(prompt: false),
                Self.checkInputMonitoring(),
                Self.checkScreenRecording()
            )
        }

        if Thread.isMainThread {
            applyStates(
                accessibility: states.accessibility,
                inputMonitoring: states.inputMonitoring,
                screenRecording: states.screenRecording
            )
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.applyStates(
                    accessibility: states.accessibility,
                    inputMonitoring: states.inputMonitoring,
                    screenRecording: states.screenRecording
                )
            }
        }
    }

    private func applyStates(accessibility: Bool, inputMonitoring: Bool, screenRecording: Bool) {
        if isAccessibilityGranted != accessibility {
            isAccessibilityGranted = accessibility
        }
        if isInputMonitoringGranted != inputMonitoring {
            isInputMonitoringGranted = inputMonitoring
        }
        if isScreenRecordingGranted != screenRecording {
            isScreenRecordingGranted = screenRecording
        }
        syncPollingTimerState()
    }

    // MARK: - Permission Requests & Stale TCC Cache Reset

    @discardableResult
    public func requestAccessibility(openSettingsIfDenied: Bool = true) -> Bool {
        request(.accessibility, openSettingsIfDenied: openSettingsIfDenied)
    }

    @discardableResult
    public func requestInputMonitoring(openSettingsIfDenied: Bool = true) -> Bool {
        request(.inputMonitoring, openSettingsIfDenied: openSettingsIfDenied)
    }

    @discardableResult
    public func requestScreenRecording(openSettingsIfDenied: Bool = true) -> Bool {
        request(.screenRecording, openSettingsIfDenied: openSettingsIfDenied)
    }

    @discardableResult
    public func request(_ kind: PermissionKind, openSettingsIfDenied: Bool = true) -> Bool {
        let granted: Bool
        switch kind {
        case .accessibility:
            granted = Self.checkAccessibility(prompt: true)
        case .inputMonitoring:
            granted = CGRequestListenEventAccess()
        case .screenRecording:
            granted = CGRequestScreenCaptureAccess()
        }
        refresh()
        if !granted && openSettingsIfDenied {
            openSystemSettings(for: kind)
        }
        return granted
    }

    /// Resets a stale TCC entry for this app (`tccutil reset <Service> com.sisyphus731.almost`)
    /// and immediately triggers a fresh system authorization prompt.
    ///
    /// Crucial when an app was rebuilt and its signature changed: System Settings still shows
    /// the old switch as ON while macOS denies the new binary until the stale entry is reset.
    public func resetAndRequest(_ kind: PermissionKind) {
        let bundleID = Bundle.main.bundleIdentifier ?? FeatureToggles.bundleIdentifier
        let service = kind.tccServiceName

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", service, bundleID]
            try? process.run()
            process.waitUntilExit()

            DispatchQueue.main.async {
                guard let self else { return }
                self.refresh()
                _ = self.request(kind, openSettingsIfDenied: true)
            }
        }
    }

    // MARK: - Deep Links to System Settings

    public func openSystemSettings(for kind: PermissionKind) {
        NSWorkspace.shared.open(kind.systemSettingsURL)
    }
}
