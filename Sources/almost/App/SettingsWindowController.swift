import AppKit
import Combine
import SwiftUI

public enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "通用"
    case iconWorkshop = "图标工坊"
    case screenshot = "截图与标注"
    case cleanMode = "清洁模式"
    case dockPreview = "Dock 预览"
    case systemMonitor = "系统监控"
    case permissionsAndAbout = "权限与关于"

    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .general:
            return "gearshape.2.fill"
        case .iconWorkshop:
            return "sparkles"
        case .screenshot:
            return "camera.viewfinder"
        case .cleanMode:
            return "lock.display"
        case .dockPreview:
            return "dock.rectangle"
        case .systemMonitor:
            return "cpu.fill"
        case .permissionsAndAbout:
            return "checkmark.shield.fill"
        }
    }
}

public final class SettingsRouter: ObservableObject {
    public static let shared = SettingsRouter(syncSystemMonitorDemand: true)

    private let syncSystemMonitorDemand: Bool

    @Published public var selectedTab: SettingsTab {
        didSet {
            syncSystemMonitorDemandIfNeeded()
        }
    }
    /// Whether the standalone Settings window is currently visible on screen (non-closed, non-miniaturized).
    /// Gates `TimelineView` flow previews in `SettingsView` so closing Settings drops animation CPU to 0%.
    @Published public var isWindowVisible: Bool {
        didSet {
            syncSystemMonitorDemandIfNeeded()
        }
    }

    public init(
        initialTab: SettingsTab = .general,
        isWindowVisible: Bool = false,
        syncSystemMonitorDemand: Bool = false
    ) {
        self.syncSystemMonitorDemand = syncSystemMonitorDemand
        self._selectedTab = Published(initialValue: initialTab)
        self._isWindowVisible = Published(initialValue: isWindowVisible)
    }

    private func syncSystemMonitorDemandIfNeeded() {
        guard syncSystemMonitorDemand else { return }
        SystemMonitorService.shared.setTopProcessesSamplingDemand(
            source: "settingsMonitor",
            active: isWindowVisible && selectedTab == .systemMonitor
        )
    }
}

/// Manages the standalone `NSWindow` hosting `SettingsView`.
/// Guarantees 100% reliable top-most window activation even when running as `LSUIElement = true`.
public final class SettingsWindowController: NSObject, NSWindowDelegate {
    public static let shared = SettingsWindowController()

    public private(set) var window: NSWindow?
    public let router: SettingsRouter
    private let featureToggles: FeatureToggles
    private let permissionsManager: PermissionsManager
    private let switchboard: FeatureSwitchboard
    private let launchAtLoginManager: LaunchAtLoginManager
    private var screenParametersObserver: NSObjectProtocol?
    public var onEngageCleanMode: (() -> Void)?

    public init(
        router: SettingsRouter = .shared,
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        switchboard: FeatureSwitchboard = .shared,
        launchAtLoginManager: LaunchAtLoginManager = .shared
    ) {
        self.router = router
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.switchboard = switchboard
        self.launchAtLoginManager = launchAtLoginManager
        super.init()

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenParametersDidChange()
        }
    }

    deinit {
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
        }
    }

    /// Rescues the Settings window if an external display it occupied was disconnected or shrunk.
    public func handleScreenParametersDidChange() {
        guard let window, window.isVisible else { return }
        ensureWindowWithinVisibleScreens(window)
    }

    /// Pure geometry helper: returns a safe re-anchored origin if `windowFrame` has insufficient
    /// overlap with all active `visibleFrames`, or `nil` if the window is already safely reachable.
    public static func rescuedWindowOrigin(
        for windowFrame: CGRect,
        visibleFrames: [CGRect]
    ) -> CGPoint? {
        guard !visibleFrames.isEmpty else { return nil }
        let titleBarRect = CGRect(
            x: windowFrame.minX,
            y: windowFrame.maxY - 36,
            width: windowFrame.width,
            height: 36
        )
        let isReachable = visibleFrames.contains { visible in
            let bodyIntersection = visible.intersection(windowFrame)
            let titleIntersection = visible.intersection(titleBarRect)
            return !bodyIntersection.isNull
                && bodyIntersection.width >= 120
                && bodyIntersection.height >= 80
                && !titleIntersection.isNull
                && titleIntersection.width >= 80
        }
        guard !isReachable else { return nil }

        let fallback = visibleFrames[0]
        let originX = (fallback.midX - windowFrame.width * 0.5).rounded()
        let originY = (fallback.midY - windowFrame.height * 0.5).rounded()
        let clampedX = min(max(fallback.minX, originX), max(fallback.minX, fallback.maxX - windowFrame.width))
        let clampedY = min(max(fallback.minY, originY), max(fallback.minY, fallback.maxY - windowFrame.height))
        return CGPoint(x: clampedX, y: clampedY)
    }

    public func ensureWindowWithinVisibleScreens(_ targetWindow: NSWindow) {
        let visibleFrames = NSScreen.screens.map(\.visibleFrame)
        if let rescuedOrigin = Self.rescuedWindowOrigin(for: targetWindow.frame, visibleFrames: visibleFrames) {
            targetWindow.setFrameOrigin(rescuedOrigin)
        }
    }

    public func showSettings(selecting tab: SettingsTab? = nil) {
        if let tab {
            router.selectedTab = tab
        }

        permissionsManager.refresh()
        launchAtLoginManager.refreshStatus()

        let isNewWindow = (window == nil)
        let targetWindow = ensureWindow()

        if isNewWindow {
            centerWindowOnActiveScreen(targetWindow)
        } else {
            ensureWindowWithinVisibleScreens(targetWindow)
        }

        // Promote from .accessory to .regular while Settings is open so WindowServer
        // grants immediate key focus and top-most ordering.
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }

        NSApp.activate(ignoringOtherApps: true)
        targetWindow.makeKeyAndOrderFront(nil)
        targetWindow.orderFrontRegardless()
        router.isWindowVisible = true
    }

    @discardableResult
    public func ensureWindow() -> NSWindow {
        if let existing = window {
            return existing
        }

        let rootView = SettingsView(
            router: router,
            featureToggles: featureToggles,
            permissionsManager: permissionsManager,
            switchboard: switchboard,
            launchAtLoginManager: launchAtLoginManager,
            onEngageCleanMode: { [weak self] in
                if let handler = self?.onEngageCleanMode {
                    handler()
                } else {
                    CleanModeController.shared.engage()
                }
            }
        )

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []

        let newWindow = NSWindow(contentViewController: hostingController)
        newWindow.title = "almost 设置"
        newWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        newWindow.titlebarAppearsTransparent = true
        newWindow.toolbarStyle = .unified
        newWindow.setContentSize(NSSize(width: 780, height: 600))
        newWindow.minSize = NSSize(width: 740, height: 520)
        newWindow.contentMinSize = NSSize(width: 740, height: 520)
        newWindow.isReleasedWhenClosed = false
        newWindow.isRestorable = false
        newWindow.hidesOnDeactivate = false
        newWindow.isMovableByWindowBackground = false
        newWindow.delegate = self

        self.window = newWindow
        return newWindow
    }

    private func centerWindowOnActiveScreen(_ targetWindow: NSWindow) {
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let screen = activeScreen {
            let visible = screen.visibleFrame
            let frame = targetWindow.frame
            let originX = visible.midX - frame.width / 2.0
            let originY = visible.midY - frame.height / 2.0
            targetWindow.setFrameOrigin(NSPoint(x: originX, y: originY))
        } else {
            targetWindow.center()
        }
    }

    // MARK: - NSWindowDelegate

    public func windowDidBecomeKey(_ notification: Notification) {
        router.isWindowVisible = true
        permissionsManager.refresh()
        launchAtLoginManager.refreshStatus()
    }

    public func windowDidMiniaturize(_ notification: Notification) {
        router.isWindowVisible = false
    }

    public func windowDidDeminiaturize(_ notification: Notification) {
        router.isWindowVisible = true
    }

    public func windowWillClose(_ notification: Notification) {
        router.isWindowVisible = false
        // Restore accessory policy ONLY if the standalone Screenshot Editor window is not currently visible,
        // preventing Settings closure from stealing focus/menu bar from an active annotation session.
        DispatchQueue.main.async {
            let editorVisible = ScreenshotEditorWindowController.shared.window?.isVisible == true
            if !editorVisible && NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
