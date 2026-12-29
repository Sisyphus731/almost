import AppKit
import SwiftUI

/// Strictly non-activating Liquid Glass toast panel for celebrating newly unlocked menu bar icons.
/// Never becomes key or steals keyboard focus from the user's active application.
public final class IconUnlockToastPanel: NSPanel {
    static let panelSize = CGSize(width: 296, height: 64)

    public init() {
        super.init(
            contentRect: CGRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .statusBar
        self.isOpaque = false
        self.backgroundColor = .clear
        self.appearance = NSAppearance(named: .darkAqua)
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.animationBehavior = .none
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle
        ]
    }

    override public var canBecomeKey: Bool { false }
    override public var canBecomeMain: Bool { false }

    @objc(_hasActiveAppearance)
    public func _hasActiveAppearance() -> Bool {
        true
    }

    @objc(_hasActiveAppearanceIgnoringKeyFocus)
    public func _hasActiveAppearanceIgnoringKeyFocus() -> Bool {
        true
    }
}

/// Manages restrained 3.2-second Liquid Glass toast notifications when new menu bar icons unlock.
///
/// Key UX guarantees:
/// - **Zero Focus Stealing**: Never activates `almost` or interrupts typing.
/// - **Strict Clean Mode & Screenshot Deferral**: If an icon unlocks while Clean Mode is locked or
///   a screenshot selection overlay is active, the toast is queued silently and only presented
///   after exiting Clean Mode / finishing the screenshot (never interrupts cleaning, never gets captured).
public final class IconUnlockToastController: ObservableObject {
    public static let shared = IconUnlockToastController()

    @Published public private(set) var activeStyle: MenuBarIconStyle?
    @Published public private(set) var isVisible: Bool = false

    public private(set) var pendingQueue: [MenuBarIconStyle] = []

    /// Injectable deferral check; defaults to Clean Mode active OR screenshot active.
    public var shouldDeferPresentation: () -> Bool

    private let enableSystemSideEffects: Bool
    private var panel: IconUnlockToastPanel?
    private var hostContainer: AlmostLiquidGlassHostContainerView?
    private var hostingController: NSHostingController<IconUnlockToastView>?
    private var dismissWorkItem: DispatchWorkItem?
    private var flushWorkItem: DispatchWorkItem?

    public init(
        enableSystemSideEffects: Bool = true,
        shouldDeferPresentation: (() -> Bool)? = nil
    ) {
        self.enableSystemSideEffects = enableSystemSideEffects
        self.shouldDeferPresentation = shouldDeferPresentation ?? {
            CleanModeController.shared.isActive
                || ScreenshotController.shared.isSelectionOverlayActive
                || StatusItemController.isExternalOrInternalScreenshotActive()
        }
    }

    deinit {
        dismissWorkItem?.cancel()
        flushWorkItem?.cancel()
    }

    public func enqueue(styles: [MenuBarIconStyle]) {
        guard !styles.isEmpty else { return }
        let work = { [weak self] in
            guard let self else { return }
            for style in styles where !self.pendingQueue.contains(style) && self.activeStyle != style {
                self.pendingQueue.append(style)
            }
            if !self.shouldDeferPresentation() && !self.isVisible {
                self.presentNextIfReady()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    public func flushPendingQueueIfReady(delay: TimeInterval = 0.35) {
        guard !pendingQueue.isEmpty else { return }
        flushWorkItem?.cancel()
        if !enableSystemSideEffects || delay <= 0.001 {
            presentNextIfReady()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.presentNextIfReady()
        }
        flushWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public func dismissCurrent(advanceQueue: Bool = true) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        isVisible = false
        activeStyle = nil
        if enableSystemSideEffects {
            panel?.orderOut(nil)
        }
        if advanceQueue && !pendingQueue.isEmpty && !shouldDeferPresentation() {
            flushPendingQueueIfReady(delay: 0.25)
        }
    }

    private func presentNextIfReady() {
        guard !isVisible, !shouldDeferPresentation(), !pendingQueue.isEmpty else {
            return
        }
        let next = pendingQueue.removeFirst()
        activeStyle = next
        isVisible = true

        if enableSystemSideEffects {
            showPanel()
            let dismiss = DispatchWorkItem { [weak self] in
                self?.dismissCurrent(advanceQueue: true)
            }
            dismissWorkItem = dismiss
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2, execute: dismiss)
        }
    }

    private func showPanel() {
        let targetPanel = ensurePanel()
        let size = IconUnlockToastPanel.panelSize
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let targetOrigin = CGPoint(
            x: (visible.maxX - size.width - 18).rounded(),
            y: (visible.maxY - size.height - 14).rounded()
        )
        let startOrigin = CGPoint(x: targetOrigin.x, y: targetOrigin.y + 12)

        targetPanel.setFrame(CGRect(origin: startOrigin, size: size), display: true, animate: false)
        hostContainer?.frame = CGRect(origin: .zero, size: size)
        targetPanel.alphaValue = 0.0
        targetPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            targetPanel.animator().setFrame(CGRect(origin: targetOrigin, size: size), display: true)
            targetPanel.animator().alphaValue = 1.0
        }
    }

    private func ensurePanel() -> IconUnlockToastPanel {
        if let existing = panel {
            return existing
        }
        let newPanel = IconUnlockToastPanel()
        let rootView = IconUnlockToastView(
            controller: self,
            onTapEquip: { [weak self] style in
                FeatureToggles.shared.selectedMenuBarIcon = style
                FeatureToggles.shared.showIconInMenuBar = true
                self?.dismissCurrent(advanceQueue: true)
            },
            onDismiss: { [weak self] in
                self?.dismissCurrent(advanceQueue: true)
            }
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let container = AlmostLiquidGlassHostContainerView(
            frame: CGRect(origin: .zero, size: newPanel.frame.size),
            hostingView: hosting.view,
            cornerRadius: 18,
            scrimAlphaStops: [0.50, 0.46, 0.44, 0.42]
        )
        container.autoresizingMask = [.width, .height]
        newPanel.contentView = container

        self.hostingController = hosting
        self.hostContainer = container
        self.panel = newPanel
        return newPanel
    }
}

private struct IconUnlockToastView: View {
    @ObservedObject var controller: IconUnlockToastController
    let onTapEquip: (MenuBarIconStyle) -> Void
    let onDismiss: () -> Void

    var body: some View {
        if let style = controller.activeStyle {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(style.rarity.badgeColor.opacity(0.20))
                        .frame(width: 38, height: 38)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(style.rarity.badgeColor.opacity(0.55), lineWidth: 0.9)
                        )

                    Image(nsImage: MenuBarIconRenderer.makeMenuBarGlyph(style: style))
                        .renderingMode(style.usesChromaticPalette ? .original : .template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 19, height: 19)
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(style.isMystery ? "发现隐藏彩蛋" : "解锁新图标")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DesignTokens.GlassText.secondary)

                        Text(style.rarity.title)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(
                                Capsule()
                                    .fill(style.rarity.badgeColor.opacity(0.82))
                            )
                    }

                    Text(style.title)
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(DesignTokens.GlassText.primary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    onTapEquip(style)
                } label: {
                    Text("佩戴")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(Color.accentColor.opacity(0.88))
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(width: 296, height: 64)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        DesignTokens.HDR.rimGradient(topOpacity: 0.36, bottomOpacity: 0.10),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture {
                onDismiss()
            }
            .environment(\.colorScheme, .dark)
        } else {
            Color.clear.frame(width: 296, height: 64)
        }
    }
}
