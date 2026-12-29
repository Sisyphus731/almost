import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

public struct MenuBarMetricsSnapshot: Equatable, Sendable {
    public var cpuUsagePercent: Double
    public var gpuUsagePercent: Double
    public var socTemperatureCelsius: Double?
    public var memoryUsagePercent: Double
    public var memoryUsedGB: Double
    public var memoryTotalGB: Double
    public var memoryPressureLevel: MemoryPressureLevel

    public init(
        cpuUsagePercent: Double = 14.0,
        gpuUsagePercent: Double = 0.0,
        socTemperatureCelsius: Double? = 46.5,
        memoryUsagePercent: Double = 58.0,
        memoryUsedGB: Double = 14.0,
        memoryTotalGB: Double = 24.0,
        memoryPressureLevel: MemoryPressureLevel = .normal
    ) {
        self.cpuUsagePercent = cpuUsagePercent
        self.gpuUsagePercent = gpuUsagePercent
        self.socTemperatureCelsius = socTemperatureCelsius
        self.memoryUsagePercent = memoryUsagePercent
        self.memoryUsedGB = memoryUsedGB
        self.memoryTotalGB = memoryTotalGB
        self.memoryPressureLevel = memoryPressureLevel
    }
}

/// Borderless, non-activating floating `NSPanel` for the menu bar control center.
/// Replaces legacy `NSPopover` so the menu bar panel renders authentic water-droplet `.clear`
/// `NSGlassEffectView` refraction without a legacy popover triangle arrow,
/// and never shrinks or auto-closes during screenshot capture.
public final class MenuBarFloatingPanel: NSPanel {
    public var onEscapePressed: (() -> Void)?

    public init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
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
        self.animationBehavior = .none
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }

    /// Forces macOS 26/27 AppKit `NSGlassEffectView` to stay in its active water-droplet `.clear` optical
    /// refraction state even though `almost` runs as a non-activating `.accessory` menu bar app.
    /// Without these two selectors, AppKit puts `NSGlassEffectView` into an inactive ~100pt blurred opaque fallback.
    @objc(_hasActiveAppearance)
    public func _hasActiveAppearance() -> Bool {
        true
    }

    @objc(_hasActiveAppearanceIgnoringKeyFocus)
    public func _hasActiveAppearanceIgnoringKeyFocus() -> Bool {
        true
    }

    override public func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // ESC
            onEscapePressed?()
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Manages the macOS menu bar `NSStatusItem` (brand glyph + compact live metrics),
/// the water-droplet `.clear` Liquid Glass floating panel (`MenuBarFloatingPanel`),
/// and the global `⌥⌘A` summon/restore shortcut.
public final class StatusItemController: NSObject, ObservableObject {
    public static weak var shared: StatusItemController?
    public static let popoverWidth: CGFloat = 344
    public static let panelCornerRadius: CGFloat = 24

    public private(set) var statusItem: NSStatusItem!

    public var onOpenSettings: (() -> Void)?
    public var onOpenPermissions: (() -> Void)?
    public var onEngageCleanMode: (() -> Void)?
    public var onOpenDockOverview: (() -> Void)?
    public var onQuit: (() -> Void)?

    @Published public private(set) var metricsSnapshot = MenuBarMetricsSnapshot()
    @Published public private(set) var isPanelVisible: Bool = false
    /// When `true`, pins the menu bar panel on screen so clicking outside or taking screenshots never closes it.
    @Published public var isPinned: Bool = false
    /// Set to `true` while a screenshot freeze/overlay is active so the panel remains 100% stationary.
    public var isFrozenForScreenshot: Bool = false
    public private(set) var activePanelFrame: CGRect?

    public var panelWindowID: CGWindowID? {
        guard isPanelVisible, let menuPanel, menuPanel.windowNumber > 0 else { return nil }
        return CGWindowID(menuPanel.windowNumber)
    }

    public var contentViewForContextMenu: NSView? {
        menuHostingController?.view
    }

    @Published public var isExpanded: Bool = false {
        didSet {
            updatePopoverContentSize()
            syncTopProcessesDemand()
        }
    }

    let featureToggles: FeatureToggles
    private let permissionsManager: PermissionsManager
    private let systemMonitor: SystemMonitorService
    let switchboard: FeatureSwitchboard
    private var menuPanel: MenuBarFloatingPanel?
    private var menuHostContainer: AlmostLiquidGlassHostContainerView?
    private var menuHostingController: NSHostingController<MenuPopoverView>?
    private var cancellables = Set<AnyCancellable>()
    private var eventMonitor: Any?
    private var localEventMonitor: Any?
    private var carbonHotKeyRef: EventHotKeyRef?
    private var carbonEventHandlerRef: EventHandlerRef?
    private var buttonAppearanceObservation: NSKeyValueObservation?
    private var appAppearanceObservation: NSKeyValueObservation?
    private var themeChangeObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?

    public init(
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        systemMonitor: SystemMonitorService = .shared,
        switchboard: FeatureSwitchboard = .shared
    ) {
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.systemMonitor = systemMonitor
        self.switchboard = switchboard
        super.init()
        if featureToggles === FeatureToggles.shared {
            Self.shared = self
        } else if Self.shared == nil {
            Self.shared = self
        }
        setupPopover()
        setupStatusItem()
        bindState()
        registerRestoreHotKey()
    }

    deinit {
        stopEventMonitor()
        unregisterRestoreHotKey()
        buttonAppearanceObservation?.invalidate()
        appAppearanceObservation?.invalidate()
        if let themeChangeObserver {
            DistributedNotificationCenter.default().removeObserver(themeChangeObserver)
        }
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
        }
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
    }

    // MARK: - Popover Sizing

    public static func preferredPopoverSize(for toggles: FeatureToggles, isExpanded: Bool = false) -> NSSize {
        let desiredHeight: CGFloat
        if !toggles.isSystemMonitorEnabled {
            desiredHeight = isExpanded ? 356 : 292
        } else {
            desiredHeight = isExpanded ? 628 : 424
        }
        let screenMaxHeight: CGFloat
        if let visibleHeight = NSScreen.main?.visibleFrame.height, visibleHeight > 300 {
            screenMaxHeight = max(320, visibleHeight - 36)
        } else {
            screenMaxHeight = 760
        }
        return NSSize(width: popoverWidth, height: min(desiredHeight, screenMaxHeight))
    }

    public func updatePopoverContentSize() {
        let targetSize = Self.preferredPopoverSize(for: featureToggles, isExpanded: isExpanded)
        if isPanelVisible, let menuPanel {
            let newFrame = computePanelFrame(for: targetSize)
            activePanelFrame = newFrame
            menuPanel.setFrame(newFrame, display: true, animate: false)
            menuHostContainer?.frame = CGRect(origin: .zero, size: newFrame.size)
            menuHostingController?.view.frame = CGRect(origin: .zero, size: newFrame.size)
            menuHostingController?.view.layoutSubtreeIfNeeded()
        }
    }

    // MARK: - Setup

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "com.sisyphus731.almost.statusItem"
        item.behavior = []
        item.isVisible = !featureToggles.isMenuBarHidden

        if let button = item.button {
            button.image = Self.makeMenuBarGlyph()
            button.imagePosition = .imageLeading
            button.font = DesignTokens.Typography.menuBarFont()
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "almost — macOS 原生效率工具箱 (右键快捷菜单 · ⌥⌘A 唤回)"

            // Immediately redraw status bar glyphs (especially duotone icons) when macOS switches
            // Light/Dark appearance or wallpaper luminance behind the translucent menu bar,
            // even when System Monitor polling is disabled.
            buttonAppearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.refreshMenuBarAppearance()
                }
            }
        }

        self.statusItem = item
        refreshMenuBarAppearance()
    }

    private func setupPopover() {
        let initialSize = Self.preferredPopoverSize(for: featureToggles, isExpanded: isExpanded)

        let rootView = MenuPopoverView(
            statusController: self,
            featureToggles: featureToggles,
            permissionsManager: permissionsManager,
            systemMonitor: systemMonitor,
            switchboard: switchboard,
            onOpenSettings: { [weak self] in
                self?.closePopover(force: true)
                self?.onOpenSettings?()
            },
            onOpenPermissions: { [weak self] in
                self?.closePopover(force: true)
                if let handler = self?.onOpenPermissions {
                    handler()
                } else {
                    SettingsWindowController.shared.showSettings(selecting: .permissionsAndAbout)
                }
            },
            onEngageCleanMode: { [weak self] in
                self?.closePopover(force: true)
                self?.onEngageCleanMode?()
            },
            onOpenDockOverview: { [weak self] in
                if self?.isPinned != true {
                    self?.closePopover(force: true)
                }
                if let handler = self?.onOpenDockOverview {
                    handler()
                } else {
                    DockPreviewController.shared.showAllAppsOverview()
                }
            },
            onQuit: { [weak self] in
                self?.closePopover(force: true)
                self?.onQuit?()
            }
        )
        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor

        let initialRect = CGRect(origin: .zero, size: initialSize)
        let floatingPanel = MenuBarFloatingPanel(contentRect: initialRect)
        floatingPanel.onEscapePressed = { [weak self] in
            self?.closePopover(force: true)
        }
        let hostContainer = AlmostLiquidGlassHostContainerView(
            frame: initialRect,
            hostingView: hostingController.view,
            cornerRadius: Self.panelCornerRadius,
            scrimAlphaStops: [0.46, 0.42, 0.40, 0.38]
        )
        hostContainer.autoresizingMask = [.width, .height]
        floatingPanel.contentView = hostContainer

        self.menuHostingController = hostingController
        self.menuHostContainer = hostContainer
        self.menuPanel = floatingPanel
    }

    public func openSettings(selecting tab: SettingsTab) {
        closePopover(force: true)
        SettingsWindowController.shared.showSettings(selecting: tab)
    }

    private func bindState() {
        // Double main-queue hop: `objectWillChange` fires before the property finishes mutating.
        featureToggles.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.refreshMenuBarAppearance()
                }
            }
            .store(in: &cancellables)

        systemMonitor.$snapshot
            .receive(on: DispatchQueue.main)
            .sink { [weak self] systemSnapshot in
                self?.updateMetricsSnapshot(systemSnapshot.toMenuBarSnapshot())
            }
            .store(in: &cancellables)

        if let app = NSApp {
            appAppearanceObservation = app.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.refreshMenuBarAppearance()
                }
            }
        }

        themeChangeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshMenuBarAppearance()
        }

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenParametersDidChange()
        }
    }

    /// Re-anchors a pinned/frozen panel onto live visible displays or safely dismisses an unpinned
    /// popover when external displays are connected, disconnected, or resized.
    public func handleScreenParametersDidChange() {
        guard isPanelVisible else { return }
        if isPinned || isFrozenForScreenshot {
            updatePopoverContentSize()
        } else {
            closePopover()
        }
    }

    // MARK: - Global Summon / Restore Shortcut (⌥⌘A)

    private func registerRestoreHotKey() {
        unregisterRestoreHotKey()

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
                if err == noErr && hotKeyID.signature == 0x414C4D53 && hotKeyID.id == 1 {
                    let controller = Unmanaged<StatusItemController>.fromOpaque(userData).takeUnretainedValue()
                    DispatchQueue.main.async {
                        controller.handleSummonOrRestoreShortcut()
                    }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventType,
            selfPtr,
            &carbonEventHandlerRef
        )

        if status == noErr {
            let hotKeyID = EventHotKeyID(signature: 0x414C4D53, id: 1)
            var hotKeyRef: EventHotKeyRef?
            let modifiers = UInt32(optionKey | cmdKey)
            let regErr = RegisterEventHotKey(
                UInt32(kVK_ANSI_A),
                modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &hotKeyRef
            )
            if regErr == noErr {
                self.carbonHotKeyRef = hotKeyRef
            }
        }
    }

    private func unregisterRestoreHotKey() {
        if let carbonHotKeyRef {
            UnregisterEventHotKey(carbonHotKeyRef)
            self.carbonHotKeyRef = nil
        }
        if let carbonEventHandlerRef {
            RemoveEventHandler(carbonEventHandlerRef)
            self.carbonEventHandlerRef = nil
        }
    }

    public func handleSummonOrRestoreShortcut() {
        if featureToggles.isMenuBarHidden {
            featureToggles.isMenuBarHidden = false
            refreshMenuBarAppearance()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                guard let self else { return }
                if self.statusItem?.button != nil {
                    self.showPopover()
                } else {
                    self.onOpenSettings?()
                }
            }
        } else {
            togglePopover()
        }
    }

    // MARK: - Metrics & Title Rendering

    public func updateMetricsSnapshot(_ snapshot: MenuBarMetricsSnapshot) {
        self.metricsSnapshot = snapshot
        refreshMenuBarAppearance()
    }

    public static func formattedMenuBarTitle(
        snapshot: MenuBarMetricsSnapshot,
        toggles: FeatureToggles
    ) -> String {
        guard toggles.isSystemMonitorEnabled else { return "" }

        switch toggles.menuBarDisplayStyle {
        case .iconOnly:
            return ""
        case .descriptive:
            return formattedDescriptiveMenuBarTitle(snapshot: snapshot, toggles: toggles)
        case .compact:
            var segments: [String] = []
            if toggles.showCPUInMenuBar {
                segments.append(String(format: "%d%%", Int(snapshot.cpuUsagePercent.rounded())))
            }
            if toggles.showGPUInMenuBar {
                segments.append(String(format: "G:%d%%", Int(snapshot.gpuUsagePercent.rounded())))
            }
            if toggles.showTemperatureInMenuBar, let temp = snapshot.socTemperatureCelsius {
                segments.append(String(format: "%d°C", Int(temp.rounded())))
            }
            if toggles.showMemoryInMenuBar {
                segments.append(String(format: "M:%d%%", Int(snapshot.memoryUsagePercent.rounded())))
            }
            if toggles.showMemoryPressureInMenuBar {
                segments.append("内存:\(snapshot.memoryPressureLevel.label)")
            }
            return segments.joined(separator: " · ")
        }
    }

    public static func formattedDescriptiveMenuBarTitle(
        snapshot: MenuBarMetricsSnapshot,
        toggles: FeatureToggles
    ) -> String {
        guard toggles.isSystemMonitorEnabled else { return "" }

        var segments: [String] = []
        if toggles.showCPUInMenuBar {
            segments.append(String(format: "CPU %d%%", Int(snapshot.cpuUsagePercent.rounded())))
        }
        if toggles.showGPUInMenuBar {
            segments.append(String(format: "GPU %d%%", Int(snapshot.gpuUsagePercent.rounded())))
        }
        if toggles.showTemperatureInMenuBar, let temp = snapshot.socTemperatureCelsius {
            segments.append(String(format: "%d°C", Int(temp.rounded())))
        }
        if toggles.showMemoryInMenuBar && toggles.showMemoryPressureInMenuBar {
            segments.append(
                String(
                    format: "内存 %d%%(%@)",
                    Int(snapshot.memoryUsagePercent.rounded()),
                    snapshot.memoryPressureLevel.label
                )
            )
        } else if toggles.showMemoryInMenuBar || toggles.showMemoryPressureInMenuBar {
            segments.append("内存 \(snapshot.memoryPressureLevel.label)")
        }
        return segments.joined(separator: " · ")
    }

    public func refreshMenuBarAppearance() {
        updatePopoverContentSize()

        if featureToggles.isMenuBarHidden {
            if isPanelVisible {
                closePopover(force: true)
            }
            statusItem?.isVisible = false
            return
        }

        if statusItem?.isVisible == false {
            statusItem?.isVisible = true
        }

        guard let button = statusItem?.button else { return }
        let compactText = Self.formattedMenuBarTitle(snapshot: metricsSnapshot, toggles: featureToggles)
        let isDarkBar = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let activeGlyph = Self.makeActiveMenuBarGlyph(toggles: featureToggles, isDarkBar: isDarkBar)

        if compactText.isEmpty {
            button.image = activeGlyph
            button.attributedTitle = NSAttributedString(string: "")
            button.imagePosition = .imageOnly
        } else {
            let showIcon = featureToggles.showIconInMenuBar
            button.image = showIcon ? activeGlyph : nil
            button.attributedTitle = NSAttributedString(
                string: showIcon ? " " + compactText : compactText,
                attributes: [
                    .font: DesignTokens.Typography.menuBarFont(size: 11.5),
                    .baselineOffset: -0.3
                ]
            )
            button.imagePosition = showIcon ? .imageLeading : .noImage
        }
    }

    // MARK: - Click & Floating Glass Panel Management

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            presentContextMenu(from: sender)
        } else {
            togglePopover()
        }
    }

    public func togglePopover() {
        if isPanelVisible {
            closePopover(force: true)
        } else {
            showPopover()
        }
    }

    public func showPopover() {
        if featureToggles.isMenuBarHidden {
            featureToggles.isMenuBarHidden = false
            refreshMenuBarAppearance()
        }
        permissionsManager.refresh()
        featureToggles.recordUserInteractionPresence()
        let targetSize = Self.preferredPopoverSize(for: featureToggles, isExpanded: isExpanded)

        guard let menuPanel else { return }
        let targetFrame = computePanelFrame(for: targetSize)
        activePanelFrame = targetFrame
        isPanelVisible = true

        menuPanel.setFrame(targetFrame, display: true, animate: false)
        menuHostContainer?.frame = CGRect(origin: .zero, size: targetFrame.size)
        menuHostingController?.view.frame = CGRect(origin: .zero, size: targetFrame.size)
        menuHostingController?.view.layoutSubtreeIfNeeded()
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            menuPanel.alphaValue = 1.0
            menuPanel.orderFrontRegardless()
        } else {
            menuPanel.alphaValue = 0.0
            menuPanel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.13
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                menuPanel.animator().alphaValue = 1.0
            }
        }
        startEventMonitor()
        syncTopProcessesDemand()
    }

    public func closePopover(force: Bool = false) {
        if !force {
            if isPinned || isFrozenForScreenshot || Self.isExternalOrInternalScreenshotActive() {
                return
            }
        }
        if isPanelVisible || menuPanel?.isVisible == true {
            menuPanel?.orderOut(nil)
        }
        isPanelVisible = false
        activePanelFrame = nil
        stopEventMonitor()
        syncTopProcessesDemand()
    }

    private func syncTopProcessesDemand() {
        systemMonitor.setTopProcessesSamplingDemand(
            source: "menuBarPanel",
            active: isPanelVisible && isExpanded
        )
    }

    public func computePanelFrame(for size: NSSize) -> CGRect {
        if let button = statusItem?.button,
           let buttonWindow = button.window {
            let rectInWindow = button.convert(button.bounds, to: nil)
            let buttonScreenRect = buttonWindow.convertToScreen(rectInWindow)
            let screen = buttonWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
            let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

            let rawX = (buttonScreenRect.midX - size.width * 0.5).rounded()
            let clampedX = min(
                max(visible.minX + 10, rawX),
                max(visible.minX + 10, visible.maxX - size.width - 10)
            )
            let topAnchorY = min(buttonScreenRect.minY - 6, visible.maxY - 6)
            let originY = max(visible.minY + 10, (topAnchorY - size.height).rounded())
            return CGRect(x: clampedX, y: originY, width: size.width, height: size.height)
        }

        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGRect(
            x: (visible.maxX - size.width - 16).rounded(),
            y: (visible.maxY - size.height - 8).rounded(),
            width: size.width,
            height: size.height
        )
    }

    /// Detects whether `almost`'s own screenshot selection overlay OR any macOS / third-party screenshot tool
    /// (`screencapture`, `Screenshot`, `CleanShot`, `Snipaste`, `Xnip`, `iShot`, `PixPin`, `Shottr`) is active
    /// so `MenuBarFloatingPanel` and `DockPreviewPanel` remain 100% fixed during screenshot capture.
    public static func isExternalOrInternalScreenshotActive() -> Bool {
        if ScreenshotController.shared.isSelectionOverlayActive
            || DockPreviewController.shared.isFrozenForScreenshot
            || StatusItemController.shared?.isFrozenForScreenshot == true {
            return true
        }

        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        let knownScreenshotProcesses: [String] = [
            "screencapture",
            "screencaptureui",
            "screenshot",
            "截图",
            "cleanshot",
            "snipaste",
            "xnip",
            "ishot",
            "pixpin",
            "shottr",
            "flameshot"
        ]

        let statusLayer = Int(CGWindowLevelForKey(.statusWindow))
        let ownPID = ProcessInfo.processInfo.processIdentifier

        for entry in windowList {
            let ownerPID = (entry[kCGWindowOwnerPID as String] as? pid_t) ?? 0
            if ownerPID == ownPID { continue }

            let ownerName = ((entry[kCGWindowOwnerName as String] as? String) ?? "").lowercased()
            let windowName = ((entry[kCGWindowName as String] as? String) ?? "").lowercased()
            let layer = (entry[kCGWindowLayer as String] as? Int) ?? 0

            if knownScreenshotProcesses.contains(where: { ownerName.contains($0) || windowName.contains($0) }) {
                if layer >= statusLayer {
                    return true
                }
            }
        }
        return false
    }

    private func shouldDismissPanel(at mouse: NSPoint) -> Bool {
        guard !isPinned,
              !isFrozenForScreenshot,
              !Self.isExternalOrInternalScreenshotActive()
        else {
            return false
        }
        if let panelFrame = menuPanel?.frame, panelFrame.contains(mouse) {
            return false
        }
        if let buttonWindowFrame = statusItem?.button?.window?.frame,
           buttonWindowFrame.insetBy(dx: -4, dy: -4).contains(mouse) {
            return false
        }
        return true
    }

    private func startEventMonitor() {
        stopEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.shouldDismissPanel(at: NSEvent.mouseLocation) else { return }
            self.closePopover()
        }

        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, self.isPanelVisible, self.shouldDismissPanel(at: NSEvent.mouseLocation) else { return event }
            self.closePopover()
            return event
        }
    }

    private func stopEventMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
    }

    // MARK: - Brand & Native SF Symbol Menu Bar Glyphs (40 Styles Across 5 Themes & 4 Rarities)

    public static func makeMenuBarGlyph(
        style: MenuBarIconStyle = .starRing,
        maskedMystery: Bool = false
    ) -> NSImage {
        MenuBarIconRenderer.makeMenuBarGlyph(style: style, maskedMystery: maskedMystery)
    }

    public static func makeActiveMenuBarGlyph(
        toggles: FeatureToggles,
        isDarkBar: Bool = true
    ) -> NSImage {
        CustomMenuBarIconStore.resolveActiveMenuBarGlyph(toggles: toggles, isDarkBar: isDarkBar)
    }
}
