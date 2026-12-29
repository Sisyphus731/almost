import AppKit
import CoreGraphics
import SwiftUI

// MARK: - Individual Window Preview Card

public struct DockWindowPreviewCard: View {
    public let window: DockWindowItem
    public let thumbnail: CGImage?
    public let isSelected: Bool
    public let flowTheme: LiquidGlassFlowTheme?
    public let flowSpeed: Double
    public let onHoverChanged: (Bool) -> Void
    public let onActivate: () -> Void
    public let onToggleMinimize: () -> Void
    public let onToggleMaximize: () -> Void
    public let onClose: () -> Void

    public init(
        window: DockWindowItem,
        thumbnail: CGImage?,
        isSelected: Bool,
        flowTheme: LiquidGlassFlowTheme? = nil,
        flowSpeed: Double = 3.0,
        onHoverChanged: @escaping (Bool) -> Void,
        onActivate: @escaping () -> Void,
        onToggleMinimize: @escaping () -> Void,
        onToggleMaximize: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.window = window
        self.thumbnail = thumbnail
        self.isSelected = isSelected
        self.flowTheme = flowTheme
        self.flowSpeed = flowSpeed
        self.onHoverChanged = onHoverChanged
        self.onActivate = onActivate
        self.onToggleMinimize = onToggleMinimize
        self.onToggleMaximize = onToggleMaximize
        self.onClose = onClose
    }

    @State private var isCardHovered: Bool = false
    @State private var isMinimizeHovered: Bool = false
    @State private var isMaximizeHovered: Bool = false
    @State private var isCloseHovered: Bool = false

    private var isHighlighted: Bool {
        isCardHovered || isSelected
    }

    public var body: some View {
        let cardRadius = DockPreviewLayoutCalculator.cardCornerRadius
        let cardShape = RoundedRectangle(cornerRadius: cardRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 7) {
            cardTopHeaderRow
            thumbnailWell
        }
        .padding(10)
        .frame(
            width: DockPreviewLayoutCalculator.cardWidth,
            height: DockPreviewLayoutCalculator.cardHeight
        )
        .background(
            cardShape
                .fill(
                    flowTheme != nil
                        ? (isHighlighted ? flowTheme!.primaryAccent.opacity(0.11) : Color.white.opacity(0.022))
                        : Color.white.opacity(isHighlighted ? 0.065 : 0.016)
                )
        )
        .overlay {
            if let flowTheme {
                Color.clear
                    .almostFlowCard(
                        theme: flowTheme,
                        speed: flowSpeed,
                        cornerRadius: cardRadius,
                        reverseRotation: !flowTheme.isSecondBatchNew,
                        isHero: isHighlighted,
                        lineWidth: isHighlighted ? 1.50 : 0.85,
                        isEnabled: true
                    )
            } else {
                cardShape
                    .strokeBorder(
                        isHighlighted
                            ? AnyShapeStyle(DesignTokens.HDR.cyanGlow)
                            : AnyShapeStyle(
                                DesignTokens.HDR.rimGradient(topOpacity: 0.22, bottomOpacity: 0.05)
                            ),
                        lineWidth: isHighlighted ? 1.25 : 0.65
                    )
                    .allowsHitTesting(false)
            }
        }
        .clipShape(cardShape)
        .scaleEffect(isHighlighted ? 1.008 : 1.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.80), value: isHighlighted)
        .onHover { hovering in
            isCardHovered = hovering
            onHoverChanged(hovering)
        }
    }

    // MARK: - Card Top Header: Title + Apple Traffic Light Window Controls (Red / Yellow / Green)

    private var isTrafficLightsHovered: Bool {
        isCloseHovered || isMinimizeHovered || isMaximizeHovered
    }

    private func trafficLightButton(
        fill: Color,
        stroke: Color,
        symbol: String,
        symbolSize: CGFloat,
        symbolColor: Color,
        help: String,
        onHover: @escaping (Bool) -> Void,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(fill)
                    .frame(width: 13, height: 13)
                    .overlay(Circle().strokeBorder(stroke, lineWidth: 0.7))

                Image(systemName: symbol)
                    .font(.system(size: symbolSize, weight: .black))
                    .foregroundStyle(symbolColor.opacity(isHighlighted || isTrafficLightsHovered ? 0.92 : 0.65))
            }
            .frame(width: 16, height: 16)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .help(help)
    }

    private var cardTopHeaderRow: some View {
        HStack(spacing: 6) {
            Text(window.displayTitle)
                .font(.system(size: 11.5, weight: isHighlighted ? .semibold : .medium))
                .foregroundStyle(isHighlighted ? DesignTokens.HDR.specularWhite : DesignTokens.HDR.crispWhite)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                trafficLightButton(
                    fill: Color(red: 1.0, green: 0.373, blue: 0.337),
                    stroke: Color(red: 0.878, green: 0.267, blue: 0.243),
                    symbol: "xmark",
                    symbolSize: 7.5,
                    symbolColor: Color(red: 0.30, green: 0.0, blue: 0.0),
                    help: "关闭此窗口",
                    onHover: { isCloseHovered = $0 },
                    action: onClose
                )

                trafficLightButton(
                    fill: Color(red: 1.0, green: 0.741, blue: 0.180),
                    stroke: Color(red: 0.871, green: 0.631, blue: 0.137),
                    symbol: window.isMinimized ? "arrow.up.to.line" : "minus",
                    symbolSize: 7.5,
                    symbolColor: Color(red: 0.36, green: 0.19, blue: 0.0),
                    help: window.isMinimized ? "从 Dock 恢复并打开窗口 (⌘M)" : "最小化窗口到 Dock (⌘M)",
                    onHover: { isMinimizeHovered = $0 },
                    action: onToggleMinimize
                )

                trafficLightButton(
                    fill: Color(red: 0.157, green: 0.784, blue: 0.251),
                    stroke: Color(red: 0.102, green: 0.671, blue: 0.161),
                    symbol: window.isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    symbolSize: 7.2,
                    symbolColor: Color(red: 0.0, green: 0.29, blue: 0.0),
                    help: window.isMaximized ? "还原窗口原始尺寸" : "最大化 / 铺满屏幕",
                    onHover: { isMaximizeHovered = $0 },
                    action: onToggleMaximize
                )
            }
        }
        .frame(height: 20)
    }

    // MARK: - Thumbnail Well (Click to Open/Minimize or Switch Window)

    private var thumbnailWell: some View {
        ZStack(alignment: .bottom) {
            Button(action: onActivate) {
                ZStack {
                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm, style: .continuous)
                        .fill(Color.black.opacity(0.10))

                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 2.0)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .padding(4)
                    } else {
                        fallbackWindowCardContent
                    }
                }
                .frame(
                    width: DockPreviewLayoutCalculator.cardThumbnailWidth,
                    height: DockPreviewLayoutCalculator.cardThumbnailHeight
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                )
                .contentShape(RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(window.isMinimized ? "点击从 Dock 恢复并打开「\(window.displayTitle)」" : "点击打开或最小化「\(window.displayTitle)」")

            HStack(alignment: .bottom, spacing: 5) {
                if let icon = window.appIcon {
                    Button(action: onActivate) {
                        Image(nsImage: icon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                            .shadow(color: .black.opacity(0.42), radius: 2.5, y: 1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(window.isMinimized ? "点击图标从 Dock 恢复并显示到台前" : "点击图标显示到最台前（若已在最台前则最小化）")
                }

                Spacer(minLength: 0)

                windowStatusBadges
                    .allowsHitTesting(false)
            }
            .padding(6)
        }
        .frame(
            width: DockPreviewLayoutCalculator.cardThumbnailWidth,
            height: DockPreviewLayoutCalculator.cardThumbnailHeight
        )
    }

    // MARK: - Graceful Fallback When Screen Recording Is Not Granted or Minimized

    private var fallbackWindowCardContent: some View {
        VStack(spacing: 6) {
            if let icon = window.appIcon {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 42, height: 42)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(DesignTokens.SemanticColor.accentCyan.opacity(0.75))
            }

            HStack(spacing: 5) {
                Text(window.dimensionsText)
                    .font(DesignTokens.Typography.monoSmall)
                    .foregroundStyle(.secondary)

                Text("·")
                    .foregroundStyle(.tertiary)

                Text(window.spaceState.label)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(window.spaceState.semanticColor)
            }
        }
        .padding(.bottom, 12)
    }

    // MARK: - Status Badges

    private var windowStatusBadges: some View {
        HStack(spacing: 4) {
            if window.isMinimized {
                statePill(
                    label: "已最小化",
                    symbol: "minus.rectangle.fill",
                    color: DesignTokens.SemanticColor.warning
                )
            } else if window.isFullscreen {
                statePill(
                    label: "全屏",
                    symbol: "arrow.up.left.and.arrow.down.right",
                    color: DesignTokens.SemanticColor.accentViolet
                )
            } else if window.isMaximized {
                statePill(
                    label: "已最大化",
                    symbol: "rectangle.inset.filled",
                    color: DesignTokens.SemanticColor.accentCyan
                )
            } else if !window.isOnScreen {
                statePill(
                    label: "其他空间",
                    symbol: "rectangle.on.rectangle",
                    color: DesignTokens.SemanticColor.accentCyan
                )
            }

            Text(window.dimensionsText)
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.88))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(Color.black.opacity(0.52))
                )
        }
    }

    private func statePill(label: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(Color.black.opacity(0.62))
        )
        .overlay(
            Capsule()
                .strokeBorder(color.opacity(0.45), lineWidth: 0.6)
        )
    }
}
