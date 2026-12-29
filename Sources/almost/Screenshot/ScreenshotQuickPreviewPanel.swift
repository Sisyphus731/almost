import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Bottom-Right Liquid Glass Quick Preview Panel

public final class ScreenshotQuickPreviewFloatingPanel: NSPanel {
    public init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 340, height: 216),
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
        self.acceptsMouseMovedEvents = true
        self.animationBehavior = .utilityWindow
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle
        ]
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }

    /// Forces macOS 26/27 AppKit `NSGlassEffectView` to stay in its active water-droplet `.clear` optical
    /// refraction state even though `ScreenshotQuickPreviewFloatingPanel` is a non-activating floating panel.
    @objc(_hasActiveAppearance)
    public func _hasActiveAppearance() -> Bool {
        true
    }

    @objc(_hasActiveAppearanceIgnoringKeyFocus)
    public func _hasActiveAppearanceIgnoringKeyFocus() -> Bool {
        true
    }
}

// MARK: - ScreenshotQuickPreviewController

public final class ScreenshotQuickPreviewController: ObservableObject {
    public static let shared = ScreenshotQuickPreviewController()
    public static let defaultAutoDismissDuration: TimeInterval = 4.0

    @Published public private(set) var activeResult: ScreenshotCaptureResult?
    @Published public private(set) var isVisible: Bool = false
    @Published public var isHovered: Bool = false {
        didSet {
            if isHovered {
                pauseDismissTimer()
            } else if isVisible {
                scheduleDismissTimer()
            }
        }
    }
    @Published public var statusMessage: String = "已复制到剪贴板"

    public var autoDismissDuration: TimeInterval
    private let enableSystemSideEffects: Bool
    private let featureToggles: FeatureToggles
    private var panel: ScreenshotQuickPreviewFloatingPanel?

    public var panelWindowID: CGWindowID? {
        guard isVisible, let panel, panel.windowNumber > 0 else { return nil }
        return CGWindowID(panel.windowNumber)
    }
    private var panelHostContainer: AlmostLiquidGlassHostContainerView?
    private var panelHostingController: NSHostingController<ScreenshotQuickPreviewCardView>?
    private var dismissTimer: Timer?

    public init(
        autoDismissDuration: TimeInterval = ScreenshotQuickPreviewController.defaultAutoDismissDuration,
        enableSystemSideEffects: Bool = true,
        featureToggles: FeatureToggles = .shared
    ) {
        self.autoDismissDuration = autoDismissDuration
        self.enableSystemSideEffects = enableSystemSideEffects
        self.featureToggles = featureToggles
    }

    deinit {
        pauseDismissTimer()
    }

    public func show(for result: ScreenshotCaptureResult, initialStatus: String = "已复制到剪贴板") {
        pauseDismissTimer()
        activeResult = result
        statusMessage = initialStatus
        isHovered = false
        isVisible = true

        if enableSystemSideEffects {
            presentFloatingPanel()
        }
        scheduleDismissTimer()
    }

    public func dismiss() {
        pauseDismissTimer()
        isVisible = false
        activeResult = nil
        isHovered = false
        if enableSystemSideEffects {
            panel?.orderOut(nil)
        }
    }

    // MARK: - 4 Quick Actions

    public func openInEditor() {
        guard let result = activeResult else { return }
        dismiss()
        if enableSystemSideEffects {
            ScreenshotEditorWindowController.shared.openEditor(with: result)
        }
    }

    public func pinToScreen() {
        guard let result = activeResult else { return }
        dismiss()
        if enableSystemSideEffects {
            _ = ScreenshotPinController.shared.pinImage(result)
        }
    }

    @discardableResult
    public func saveToDesktop(directory: URL? = nil) -> URL? {
        guard let result = activeResult else { return nil }
        pauseDismissTimer()
        do {
            let url = try ScreenshotRenderer.saveToDisk(
                result.cgImage,
                directory: directory,
                date: result.capturedAt
            )
            statusMessage = "✓ 已保存至 \(url.lastPathComponent)"
            if !isHovered {
                scheduleDismissTimer(after: 2.0)
            }
            return url
        } catch {
            statusMessage = "保存失败：\(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Auto-Dismiss Timer Management

    private func scheduleDismissTimer(after customDuration: TimeInterval? = nil) {
        pauseDismissTimer()
        guard enableSystemSideEffects else { return }
        let interval = max(0.5, customDuration ?? autoDismissDuration)
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            guard let self else { return }
            if !self.isHovered {
                self.dismiss()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        dismissTimer = timer
    }

    private func pauseDismissTimer() {
        dismissTimer?.invalidate()
        dismissTimer = nil
    }

    // MARK: - Floating Panel Positioning

    private func presentFloatingPanel() {
        let targetPanel = ensurePanel()
        let panelSize = CGSize(width: 344, height: 224)
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let targetOrigin = CGPoint(
            x: (visible.maxX - panelSize.width - 20).rounded(),
            y: (visible.minY + 20).rounded()
        )
        let startOrigin = CGPoint(x: targetOrigin.x + 28, y: targetOrigin.y)

        targetPanel.setFrame(CGRect(origin: startOrigin, size: panelSize), display: true, animate: false)
        panelHostContainer?.frame = CGRect(origin: .zero, size: panelSize)
        targetPanel.alphaValue = 0.0
        targetPanel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.20
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            targetPanel.animator().setFrame(CGRect(origin: targetOrigin, size: panelSize), display: true)
            targetPanel.animator().alphaValue = 1.0
        }
    }

    private func ensurePanel() -> ScreenshotQuickPreviewFloatingPanel {
        if let existing = panel {
            return existing
        }
        let newPanel = ScreenshotQuickPreviewFloatingPanel()
        let view = ScreenshotQuickPreviewCardView(controller: self)
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let hostContainer = AlmostLiquidGlassHostContainerView(
            frame: CGRect(origin: .zero, size: newPanel.frame.size),
            hostingView: hosting.view,
            cornerRadius: 24,
            scrimAlphaStops: [0.46, 0.42, 0.40, 0.38]
        )
        hostContainer.autoresizingMask = [.width, .height]
        newPanel.contentView = hostContainer

        self.panelHostContainer = hostContainer
        self.panelHostingController = hosting
        self.panel = newPanel
        return newPanel
    }
}

// MARK: - Quick Preview Liquid Glass Card View

public struct ScreenshotQuickPreviewCardView: View {
    @ObservedObject var controller: ScreenshotQuickPreviewController

    public init(controller: ScreenshotQuickPreviewController) {
        self.controller = controller
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Circle()
                    .fill(DesignTokens.HDR.emeraldGlow)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(color: DesignTokens.SemanticColor.normal.opacity(0.75), radius: 3)

                Text(controller.statusMessage)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(DesignTokens.HDR.specularWhite)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let result = controller.activeResult {
                    Text(result.dimensionsSummary)
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                Button {
                    controller.dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(
                            Circle()
                                .fill(Color.primary.opacity(0.08))
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("关闭快览浮窗")
            }

            if let result = controller.activeResult {
                Button {
                    controller.openInEditor()
                } label: {
                    ZStack(alignment: .bottomTrailing) {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.35))
                            .frame(maxWidth: .infinity)
                            .frame(height: 116)

                        Image(
                            nsImage: ScreenshotRenderer.makeNSImage(
                                from: result.cgImage,
                                pointSize: result.pointSize
                            )
                        )
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .frame(height: 110)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(3)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击打开截图标注工作台")
            }

            HStack(spacing: 6) {
                QuickPreviewActionButton(
                    symbolName: "pencil.and.outline",
                    title: "编辑标注",
                    isPrimary: true
                ) {
                    controller.openInEditor()
                }

                QuickPreviewActionButton(
                    symbolName: "pin.fill",
                    title: "置顶贴图",
                    isPrimary: false
                ) {
                    controller.pinToScreen()
                }

                QuickPreviewActionButton(
                    symbolName: "square.and.arrow.down",
                    title: "保存 PNG",
                    isPrimary: false
                ) {
                    _ = controller.saveToDesktop()
                }
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
        .padding(12)
        .frame(width: 344, height: 224)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    DesignTokens.HDR.rimGradient(topOpacity: 0.34, bottomOpacity: 0.08),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
        .onHover { hovering in
            controller.isHovered = hovering
        }
    }
}

private struct QuickPreviewActionButton: View {
    let symbolName: String
    let title: String
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbolName)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: isPrimary ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isPrimary
                            ? Color.accentColor
                            : Color.primary.opacity(0.09)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isPrimary ? Color.white.opacity(0.24) : Color.white.opacity(0.10),
                        lineWidth: 0.7
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
