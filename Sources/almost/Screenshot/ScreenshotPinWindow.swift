import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Pinned Screenshot Item State

public final class ScreenshotPinnedItem: ObservableObject, Identifiable {
    public let id: UUID
    public let captureResult: ScreenshotCaptureResult
    public let nsImage: NSImage
    @Published public var zoomScale: CGFloat = 1.0
    @Published public var opacity: Double = 1.0
    @Published public var isHovered: Bool = false
    @Published public var didRecentlyCopy: Bool = false

    public init(captureResult: ScreenshotCaptureResult) {
        self.id = captureResult.id
        self.captureResult = captureResult
        self.nsImage = ScreenshotRenderer.makeNSImage(
            from: captureResult.cgImage,
            pointSize: captureResult.pointSize
        )
    }

    public var baseSize: CGSize {
        let raw = captureResult.pointSize
        let maxInitialEdge: CGFloat = 560
        let edge = max(raw.width, raw.height, 1)
        if edge > maxInitialEdge {
            let ratio = maxInitialEdge / edge
            return CGSize(
                width: max(140, (raw.width * ratio).rounded()),
                height: max(100, (raw.height * ratio).rounded())
            )
        }
        return CGSize(
            width: max(140, raw.width.rounded()),
            height: max(100, raw.height.rounded())
        )
    }

    public var displaySize: CGSize {
        let base = baseSize
        return CGSize(
            width: (base.width * zoomScale).rounded(),
            height: (base.height * zoomScale).rounded()
        )
    }
}

// MARK: - Borderless Always-On-Top Pin Panel

public final class ScreenshotPinPanel: NSPanel {
    public var onScrollScaleDelta: ((CGFloat) -> Void)?
    public var onCloseRequested: (() -> Void)?

    public init(contentRect: CGRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.level = .floating
        self.isOpaque = false
        self.backgroundColor = .clear
        self.appearance = NSAppearance(named: .darkAqua)
        self.hasShadow = true
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.isMovableByWindowBackground = true
        self.acceptsMouseMovedEvents = true
        self.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary
        ]
    }

    override public var canBecomeKey: Bool { true }
    override public var canBecomeMain: Bool { false }

    @objc(_hasActiveAppearance)
    public func _hasActiveAppearance() -> Bool {
        true
    }

    @objc(_hasActiveAppearanceIgnoringKeyFocus)
    public func _hasActiveAppearanceIgnoringKeyFocus() -> Bool {
        true
    }

    override public func scrollWheel(with event: NSEvent) {
        let dy = event.scrollingDeltaY
        guard abs(dy) > 0.05 else { return }
        let step: CGFloat = event.hasPreciseScrollingDeltas ? (dy * 0.004) : (dy * 0.04)
        onScrollScaleDelta?(step)
    }

    override public func magnify(with event: NSEvent) {
        onScrollScaleDelta?(event.magnification)
    }

    override public func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // ESC
            onCloseRequested?()
        } else {
            super.keyDown(with: event)
        }
    }
}

// MARK: - ScreenshotPinController

public final class ScreenshotPinController: ObservableObject {
    public static let shared = ScreenshotPinController()

    @Published public private(set) var pinnedItems: [ScreenshotPinnedItem] = []

    private var panels: [UUID: ScreenshotPinPanel] = [:]
    private let enableSystemSideEffects: Bool
    private let featureToggles: FeatureToggles

    public init(
        enableSystemSideEffects: Bool = true,
        featureToggles: FeatureToggles = .shared
    ) {
        self.enableSystemSideEffects = enableSystemSideEffects
        self.featureToggles = featureToggles
    }

    @discardableResult
    public func pinImage(
        _ result: ScreenshotCaptureResult,
        initialOrigin: CGPoint? = nil
    ) -> ScreenshotPinnedItem {
        let item = ScreenshotPinnedItem(captureResult: result)
        pinnedItems.append(item)
        featureToggles.recordPinCompleted()

        guard enableSystemSideEffects else {
            return item
        }

        let size = item.displaySize
        let origin = initialOrigin ?? resolveCascadedOrigin(for: size, index: pinnedItems.count - 1)
        let frame = CGRect(origin: origin, size: size)

        let panel = ScreenshotPinPanel(contentRect: frame)
        panel.onScrollScaleDelta = { [weak self, weak item] delta in
            guard let self, let item else { return }
            self.adjustZoom(for: item.id, delta: delta)
        }
        panel.onCloseRequested = { [weak self, weak item] in
            guard let self, let item else { return }
            self.closePin(id: item.id)
        }

        let view = ScreenshotPinnedCardView(
            item: item,
            onEdit: {
                ScreenshotEditorWindowController.shared.openEditor(with: item.captureResult)
            },
            onCopy: {
                ScreenshotRenderer.copyToPasteboard(
                    item.captureResult.cgImage,
                    pointSize: item.captureResult.pointSize
                )
                item.didRecentlyCopy = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                    item.didRecentlyCopy = false
                }
            },
            onCycleOpacity: { [weak self] in
                self?.cycleOpacity(for: item.id)
            },
            onClose: { [weak self] in
                self?.closePin(id: item.id)
            }
        )

        panel.contentViewController = NSHostingController(rootView: view)
        panels[item.id] = panel
        panel.orderFrontRegardless()
        return item
    }

    public func adjustZoom(for id: UUID, delta: CGFloat) {
        guard let item = pinnedItems.first(where: { $0.id == id }) else { return }
        let newScale = min(2.8, max(0.35, item.zoomScale + delta))
        guard abs(newScale - item.zoomScale) > 0.005 else { return }
        item.zoomScale = newScale

        guard enableSystemSideEffects, let panel = panels[id] else { return }
        let oldFrame = panel.frame
        let newSize = item.displaySize
        let newOrigin = CGPoint(
            x: (oldFrame.midX - newSize.width * 0.5).rounded(),
            y: (oldFrame.midY - newSize.height * 0.5).rounded()
        )
        panel.setFrame(CGRect(origin: newOrigin, size: newSize), display: true, animate: false)
    }

    public func cycleOpacity(for id: UUID) {
        guard let item = pinnedItems.first(where: { $0.id == id }) else { return }
        if item.opacity > 0.9 {
            item.opacity = 0.75
        } else if item.opacity > 0.6 {
            item.opacity = 0.48
        } else {
            item.opacity = 1.0
        }
        if enableSystemSideEffects {
            panels[id]?.alphaValue = item.opacity
        }
    }

    public func closePin(id: UUID) {
        if enableSystemSideEffects, let panel = panels.removeValue(forKey: id) {
            panel.orderOut(nil)
        }
        pinnedItems.removeAll { $0.id == id }
    }

    private func resolveCascadedOrigin(for size: CGSize, index: Int) -> CGPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let cascadeOffset = CGFloat(index % 6) * 24.0
        let x = min(
            visible.maxX - size.width - 24,
            max(visible.minX + 24, visible.maxX - size.width - 44 - cascadeOffset)
        )
        let y = min(
            visible.maxY - size.height - 24,
            max(visible.minY + 24, visible.maxY - size.height - 64 - cascadeOffset)
        )
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

// MARK: - Pinned Screenshot SwiftUI View

private struct ScreenshotPinnedCardView: View {
    @ObservedObject var item: ScreenshotPinnedItem
    let onEdit: () -> Void
    let onCopy: () -> Void
    let onCycleOpacity: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: item.nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fill)
                .frame(width: item.displaySize.width, height: item.displaySize.height)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    DesignTokens.SemanticColor.accentCyan.opacity(item.isHovered ? 0.90 : 0.45),
                                    Color.white.opacity(item.isHovered ? 0.55 : 0.22)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: item.isHovered ? 2.0 : 1.2
                        )
                )

            if item.isHovered {
                VStack {
                    HStack {
                        HStack(spacing: 4) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(DesignTokens.SemanticColor.accentCyan)
                            Text("置顶贴图 · \(Int((item.zoomScale * 100).rounded()))%")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.68))
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.7)
                        )
                        Spacer()
                    }
                    Spacer()
                }
                .padding(8)
                .allowsHitTesting(false)
            }

            if item.isHovered {
                HStack(spacing: 4) {
                    PinOverlayIconButton(
                        symbolName: "pencil.and.outline",
                        label: "标注",
                        tint: DesignTokens.SemanticColor.accentCyan,
                        action: onEdit
                    )
                    .help("在标注工作台中打开并编辑此贴图")

                    PinOverlayIconButton(
                        symbolName: item.didRecentlyCopy ? "checkmark" : "doc.on.doc",
                        label: item.didRecentlyCopy ? "已复制" : "复制",
                        tint: item.didRecentlyCopy ? DesignTokens.SemanticColor.normal : .white,
                        action: onCopy
                    )
                    .help("复制贴图到剪贴板")

                    PinOverlayIconButton(
                        symbolName: "circle.lefthalf.filled",
                        label: "\(Int((item.opacity * 100).rounded()))%",
                        tint: .white,
                        action: onCycleOpacity
                    )
                    .help("切换贴图透明度 (100% / 75% / 48%)，方便透视对照底层代码")

                    PinOverlayIconButton(
                        symbolName: "xmark",
                        label: nil,
                        tint: DesignTokens.SemanticColor.danger,
                        action: onClose
                    )
                    .help("关闭贴图 (ESC)")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.75))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
                )
                .padding(8)
                .transition(.opacity)
            }
        }
        .frame(width: item.displaySize.width, height: item.displaySize.height)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                item.isHovered = hovering
            }
        }
    }
}

private struct PinOverlayIconButton: View {
    let symbolName: String
    let label: String?
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: symbolName)
                    .font(.system(size: 10.5, weight: .semibold))
                if let label {
                    Text(label)
                        .font(.system(size: 10.5, weight: .medium))
                }
            }
            .foregroundStyle(tint)
            .padding(.horizontal, label != nil ? 6 : 5)
            .padding(.vertical, 3.5)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.10))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
