import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Non-Activating Liquid Glass Floating Panel

public final class DockPreviewPanel: NSPanel {
    public init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .statusBar
        self.sharingType = .readOnly
        self.isOpaque = false
        self.backgroundColor = .clear
        self.appearance = NSAppearance(named: .darkAqua)
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.acceptsMouseMovedEvents = true
        self.animationBehavior = .utilityWindow
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
    }

    override public var canBecomeKey: Bool {
        true
    }

    override public var canBecomeMain: Bool {
        false
    }

    /// Forces macOS 26/27 AppKit `NSGlassEffectView` to stay in its active water-droplet `.clear` optical
    /// refraction state even though `DockPreviewPanel` is a non-activating floating panel.
    @objc(_hasActiveAppearance)
    public func _hasActiveAppearance() -> Bool {
        true
    }

    @objc(_hasActiveAppearanceIgnoringKeyFocus)
    public func _hasActiveAppearanceIgnoringKeyFocus() -> Bool {
        true
    }
}

// MARK: - DockPreviewController

public final class DockPreviewController: ObservableObject {
    public static let shared = DockPreviewController()

    @Published public private(set) var isMonitoring: Bool = false
    @Published public private(set) var isPanelVisible: Bool = false
    @Published public private(set) var displayMode: DockPreviewDisplayMode = .hidden
    @Published public private(set) var activeTile: DockTileItem?
    @Published public internal(set) var windows: [DockWindowItem] = []
    @Published public internal(set) var appGroups: [DockAppWindowGroup] = []
    @Published public internal(set) var thumbnails: [CGWindowID: CGImage] = [:]
    @Published public var hoveredWindowID: CGWindowID?
    @Published public private(set) var dockOrientation: DockOrientation = .bottom

    public private(set) var activePanelFrame: CGRect?
    public private(set) var activeCorridor: DockHoverCorridor?
    /// When `true`, suppresses auto-hide of the Dock preview panel so screenshot tools can capture it without the panel disappearing.
    public var isFrozenForScreenshot: Bool = false

    public var panelWindowID: CGWindowID? {
        guard isPanelVisible, let panel, panel.windowNumber > 0 else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    public let featureToggles: FeatureToggles
    public let permissionsManager: PermissionsManager
    public let tileResolver: DockTileResolver
    public let windowEnumerator: DockWindowEnumerator
    public let thumbnailCapture: WindowThumbnailCapture
    public let hoverMonitor: DockHoverMonitor
    let enableSystemSideEffects: Bool

    public var customWindowEnumerator: ((DockTileItem) -> [DockWindowItem])?
    public var customOverviewEnumerator: (() -> [DockAppWindowGroup])?
    public var customActivateHandler: ((DockWindowItem) -> Bool)?
    public var customMinimizeHandler: ((DockWindowItem) -> Bool?)?
    public var customMaximizeHandler: ((DockWindowItem) -> (Bool, Bool, CGRect?))?
    public var customCloseHandler: ((DockWindowItem) -> Bool)?

    var panel: DockPreviewPanel?
    private var panelHostContainer: AlmostLiquidGlassHostContainerView?
    private var panelHostingController: NSHostingController<DockPreviewPanelView>?
    private var cancellables = Set<AnyCancellable>()
    private var workspaceActivationObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    /// Tracks which window and app owned the #1 topmost visible layer-0 position at the moment the hover preview opened.
    public internal(set) var topmostWindowIDAtHoverStart: CGWindowID?
    public internal(set) var topmostAppPIDAtHoverStart: pid_t?
    /// Tracks the most recent application activation via `NSWorkspace.didActivateApplicationNotification` and its timestamp.
    public internal(set) var lastWorkspaceActivePID: pid_t?
    public internal(set) var lastWorkspaceActivationTime: TimeInterval = 0

    public init(
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        tileResolver: DockTileResolver = .shared,
        windowEnumerator: DockWindowEnumerator = .shared,
        thumbnailCapture: WindowThumbnailCapture = .shared,
        hoverMonitor: DockHoverMonitor? = nil,
        enableSystemSideEffects: Bool = true
    ) {
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.tileResolver = tileResolver
        self.windowEnumerator = windowEnumerator
        self.thumbnailCapture = thumbnailCapture
        self.hoverMonitor = hoverMonitor ?? DockHoverMonitor(
            hoverDelay: featureToggles.dockPreviewHoverDelay
        )
        self.enableSystemSideEffects = enableSystemSideEffects
        self.lastWorkspaceActivePID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        self.lastWorkspaceActivationTime = 0

        configureHoverMonitorCallbacks()
        bindFeatureToggles()
        if enableSystemSideEffects {
            installWorkspaceActivationObserver()
            installScreenParametersObserver()
        }
    }

    deinit {
        if let workspaceActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivationObserver)
        }
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
        }
        stop()
    }

    private func installScreenParametersObserver() {
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenParametersDidChange()
        }
    }

    /// Safeguards against stranded or off-screen Dock preview panels when displays are hot-plugged or resized.
    public func handleScreenParametersDidChange() {
        guard isPanelVisible, !isFrozenForScreenshot else { return }
        switch displayMode {
        case .hidden:
            break
        case .singleAppHover:
            hidePanel()
        case .allAppsOverview:
            recalculatePanelFrameAfterWindowRemoval()
        }
    }

    private func installWorkspaceActivationObserver() {
        workspaceActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            if let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                let newPID = app.processIdentifier
                if self.lastWorkspaceActivePID != newPID {
                    self.lastWorkspaceActivePID = newPID
                    self.lastWorkspaceActivationTime = ProcessInfo.processInfo.systemUptime
                }
                self.hoverMonitor.notifyExternalAppActivated(pid: newPID)
            }
        }
    }

    // MARK: - Bindings & Lifecycle

    private func configureHoverMonitorCallbacks() {
        hoverMonitor.panelFrameProvider = { [weak self] in
            guard let self, self.isPanelVisible else { return nil }
            return self.activePanelFrame
        }
        hoverMonitor.corridorProvider = { [weak self] in
            guard let self, self.isPanelVisible else { return nil }
            return self.activeCorridor
        }
        hoverMonitor.onAction = { [weak self] action in
            self?.handleStateMachineAction(action)
        }
    }

    private func bindFeatureToggles() {
        featureToggles.$isDockPreviewEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    self.start()
                } else {
                    self.stop()
                }
            }
            .store(in: &cancellables)

        featureToggles.$isDockHoverTriggerEnabled
            .dropFirst()
            .sink { [weak self] hoverEnabled in
                guard let self else { return }
                self.hoverMonitor.isHoverTriggerEnabled = hoverEnabled
                if !hoverEnabled, case .singleAppHover = self.displayMode {
                    self.hidePanel()
                }
            }
            .store(in: &cancellables)

        featureToggles.$dockPreviewHoverDelay
            .dropFirst()
            .sink { [weak self] newDelay in
                self?.hoverMonitor.updateHoverDelay(newDelay)
            }
            .store(in: &cancellables)
    }

    public func startIfEnabled() {
        if featureToggles.isDockPreviewEnabled {
            start()
        } else {
            stop()
        }
    }

    public func start() {
        guard featureToggles.isDockPreviewEnabled else {
            stop()
            return
        }
        hoverMonitor.isHoverTriggerEnabled = featureToggles.isDockHoverTriggerEnabled
        hoverMonitor.updateHoverDelay(featureToggles.dockPreviewHoverDelay)
        if enableSystemSideEffects {
            hoverMonitor.start()
        }
        isMonitoring = true
    }

    public func stop() {
        if enableSystemSideEffects {
            hoverMonitor.stop()
        } else {
            _ = hoverMonitor.stateMachine.reset()
        }
        thumbnailCapture.cancelActiveCapture()
        thumbnailCapture.clearCache()
        hidePanel()
        isMonitoring = false
    }

    // MARK: - State Machine Action Handling

    public func handleStateMachineAction(_ action: DockHoverStateMachine.Action) {
        switch action {
        case .none:
            break
        case let .openHoverPanel(tile):
            showHoverPreview(for: tile)
        case let .switchHoverPanel(tile):
            showHoverPreview(for: tile)
        case .openOverviewPanel:
            showAllAppsOverview()
        case .closePanel:
            if isFrozenForScreenshot
                || ScreenshotController.shared.isSelectionOverlayActive
                || StatusItemController.isExternalOrInternalScreenshotActive() {
                return
            }
            hidePanel()
        }
    }

    // MARK: - Present Single-App Dock Hover Preview

    private var hasPermissionBanner: Bool {
        !permissionsManager.isScreenRecordingGranted || !permissionsManager.isAccessibilityGranted
    }

    private func snapshotTopmostAtHoverStart() {
        guard enableSystemSideEffects else { return }
        permissionsManager.refresh()
        let currentFrontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let topAtHover = windowEnumerator.topmostOnScreenLayer0Window()
        if let currentFrontPID, let topAtHover, currentFrontPID == topAtHover.pid {
            topmostAppPIDAtHoverStart = topAtHover.pid
            topmostWindowIDAtHoverStart = topAtHover.windowID
        } else {
            topmostAppPIDAtHoverStart = nil
            topmostWindowIDAtHoverStart = nil
        }
    }

    private func layoutHoverPanel(
        tile: DockTileItem,
        windowCount: Int,
        preferences: DockPreferences,
        orientation: DockOrientation
    ) -> CGRect {
        let screenVisibleFrame = resolveScreenVisibleFrame(near: tile.appKitFrame)
        let size = DockPreviewLayoutCalculator.panelSize(
            windowCount: max(1, windowCount),
            screenVisibleFrame: screenVisibleFrame,
            orientation: orientation,
            hasPermissionBanner: hasPermissionBanner
        )
        let effectiveAnchor = enableSystemSideEffects
            ? DockPreviewLayoutCalculator.effectiveHoverAnchorRect(for: tile.appKitFrame, preferences: preferences)
            : tile.appKitFrame
        let frame = DockPreviewLayoutCalculator.panelFrame(
            anchorRect: effectiveAnchor,
            panelSize: size,
            screenVisibleFrame: screenVisibleFrame,
            orientation: orientation
        )
        activePanelFrame = frame
        activeCorridor = DockPreviewLayoutCalculator.hoverCorridor(
            iconFrame: tile.appKitFrame,
            panelFrame: frame,
            orientation: orientation
        )
        return frame
    }

    public func showHoverPreview(
        for tile: DockTileItem,
        customWindows: [DockWindowItem]? = nil
    ) {
        guard featureToggles.isDockPreviewEnabled else {
            hidePanel()
            return
        }

        thumbnailCapture.cancelActiveCapture()
        snapshotTopmostAtHoverStart()

        let enumeratedWindows: [DockWindowItem]
        if let customWindows {
            enumeratedWindows = customWindows
        } else if let customWindowEnumerator {
            enumeratedWindows = customWindowEnumerator(tile)
        } else {
            enumeratedWindows = windowEnumerator.enumerateWindows(
                for: tile.pid,
                appName: tile.appName,
                bundleIdentifier: tile.bundleIdentifier,
                appIcon: tile.appIcon
            )
        }

        let prefs = DockPreferences.readFromSystem()
        dockOrientation = prefs.orientation
        activeTile = tile
        displayMode = .singleAppHover(tile: tile)
        windows = enumeratedWindows
        featureToggles.recordObservedWindowCount(enumeratedWindows.count)
        appGroups = [
            DockAppWindowGroup(
                pid: tile.pid,
                appName: tile.appName,
                bundleIdentifier: tile.bundleIdentifier,
                appIcon: tile.appIcon,
                windows: enumeratedWindows
            )
        ]
        hoveredWindowID = nil

        thumbnails = thumbnailCapture.cachedThumbnails(for: enumeratedWindows)
        startThumbnailCapture(for: enumeratedWindows)

        let frame = layoutHoverPanel(
            tile: tile,
            windowCount: enumeratedWindows.count,
            preferences: prefs,
            orientation: prefs.orientation
        )
        isPanelVisible = true

        if enableSystemSideEffects {
            presentPanel(withFrame: frame)
        }
    }

    // MARK: - Present All-Apps Overview Panel (⌥⌘D / Menu Bar Button)

    public func showAllAppsOverview(customGroups: [DockAppWindowGroup]? = nil) {
        guard featureToggles.isDockPreviewEnabled else { return }

        thumbnailCapture.cancelActiveCapture()
        _ = hoverMonitor.stateMachine.openOverview()
        snapshotTopmostAtHoverStart()

        let groups: [DockAppWindowGroup]
        if let customGroups {
            groups = customGroups
        } else if let customOverviewEnumerator {
            groups = customOverviewEnumerator()
        } else {
            groups = windowEnumerator.enumerateAllRunningAppWindowGroups()
        }

        let allWindows = groups.flatMap(\.windows)
        activeTile = nil
        displayMode = .allAppsOverview
        appGroups = groups
        windows = allWindows
        featureToggles.recordObservedWindowCount(allWindows.count)
        hoveredWindowID = nil

        thumbnails = thumbnailCapture.cachedThumbnails(for: allWindows)
        startThumbnailCapture(for: allWindows)

        let screenVisibleFrame = resolveScreenVisibleFrame(near: nil)
        let frame = DockPreviewLayoutCalculator.overviewPanelFrame(
            groupCount: groups.count,
            totalWindowCount: allWindows.count,
            screenVisibleFrame: screenVisibleFrame,
            hasPermissionBanner: hasPermissionBanner
        )

        activePanelFrame = frame
        activeCorridor = nil
        isPanelVisible = true

        if enableSystemSideEffects {
            presentPanel(withFrame: frame)
        }
    }

    public func toggleAllAppsOverview() {
        if isPanelVisible, case .allAppsOverview = displayMode {
            hidePanel()
        } else {
            showAllAppsOverview()
        }
    }

    // MARK: - Hide & Teardown Panel

    public func hidePanel() {
        thumbnailCapture.cancelActiveCapture()
        _ = hoverMonitor.stateMachine.reset()

        if enableSystemSideEffects {
            panel?.orderOut(nil)
        }

        isPanelVisible = false
        displayMode = .hidden
        activeTile = nil
        windows = []
        appGroups = []
        thumbnails = [:]
        hoveredWindowID = nil
        activePanelFrame = nil
        activeCorridor = nil
    }

    // MARK: - Private Helpers

    func startThumbnailCapture(for targetWindows: [DockWindowItem]) {
        thumbnailCapture.captureThumbnails(for: targetWindows) { [weak self] windowID, cgImage in
            guard let self, self.isPanelVisible else { return }
            guard self.windows.contains(where: { $0.windowID == windowID }) else { return }
            self.thumbnails[windowID] = cgImage
        }
    }

    func replaceWindowInState(_ updatedItem: DockWindowItem) {
        windows = windows.map { existing in
            existing.windowID == updatedItem.windowID ? updatedItem : existing
        }
        appGroups = appGroups.map { group in
            guard group.pid == updatedItem.pid else { return group }
            var copy = group
            copy.windows = copy.windows.map { existing in
                existing.windowID == updatedItem.windowID ? updatedItem : existing
            }
            return copy
        }
    }

    func recalculatePanelFrameAfterWindowRemoval() {
        guard isPanelVisible else { return }

        switch displayMode {
        case .hidden:
            break
        case let .singleAppHover(tile):
            let frame = layoutHoverPanel(
                tile: tile,
                windowCount: windows.count,
                preferences: DockPreferences.readFromSystem(),
                orientation: dockOrientation
            )
            if enableSystemSideEffects {
                panel?.setFrame(frame, display: true, animate: true)
            }
        case .allAppsOverview:
            let screenVisibleFrame = resolveScreenVisibleFrame(near: nil)
            let frame = DockPreviewLayoutCalculator.overviewPanelFrame(
                groupCount: appGroups.count,
                totalWindowCount: windows.count,
                screenVisibleFrame: screenVisibleFrame,
                hasPermissionBanner: hasPermissionBanner
            )
            activePanelFrame = frame
            if enableSystemSideEffects {
                panel?.setFrame(frame, display: true, animate: true)
            }
        }
    }

    private func ensurePanel() -> DockPreviewPanel {
        if let existing = panel {
            return existing
        }
        let newPanel = DockPreviewPanel()
        let rootView = DockPreviewPanelView(
            controller: self,
            permissionsManager: permissionsManager
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        // Host inside `AlmostLiquidGlassHostContainerView` (water-droplet `.clear` `AlmostNativeGlassView`
        // with `tintColor = nil`, `_adaptiveAppearance = 1`, and `AlmostGradientScrimView`
        // at index 0, plus `hosting.view` as a sibling subview on top at index 1).
        let hostContainer = AlmostLiquidGlassHostContainerView(
            frame: CGRect(origin: .zero, size: newPanel.frame.size),
            hostingView: hosting.view,
            cornerRadius: DockPreviewLayoutCalculator.panelCornerRadius,
            scrimAlphaStops: [0.44, 0.40, 0.38, 0.36]
        )
        hostContainer.autoresizingMask = [.width, .height]
        newPanel.contentView = hostContainer

        self.panelHostContainer = hostContainer
        self.panelHostingController = hosting
        self.panel = newPanel
        return newPanel
    }

    private func presentPanel(withFrame frame: CGRect) {
        let targetPanel = ensurePanel()
        targetPanel.setFrame(frame, display: true, animate: false)
        if let hostContainer = panelHostContainer {
            hostContainer.frame = CGRect(origin: .zero, size: frame.size)
            hostContainer.glassBackgroundView.cornerRadius = DockPreviewLayoutCalculator.panelCornerRadius
        }
        if let hostingView = panelHostingController?.view {
            hostingView.frame = CGRect(origin: .zero, size: frame.size)
            hostingView.layoutSubtreeIfNeeded()
        }
        targetPanel.orderFrontRegardless()
    }

    private func resolveScreenVisibleFrame(near rect: CGRect?) -> CGRect {
        if let rect {
            let center = CGPoint(x: rect.midX, y: rect.midY)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) {
                return screen.visibleFrame
            }
        }
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return screen.visibleFrame
        }
        return (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
