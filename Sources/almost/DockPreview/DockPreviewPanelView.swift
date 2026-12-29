import AppKit
import CoreGraphics
import SwiftUI

public struct DockPreviewPanelView: View {
    @ObservedObject var controller: DockPreviewController
    @ObservedObject var permissionsManager: PermissionsManager
    @ObservedObject var featureToggles: FeatureToggles

    public init(
        controller: DockPreviewController = .shared,
        permissionsManager: PermissionsManager = .shared,
        featureToggles: FeatureToggles = .shared
    ) {
        self.controller = controller
        self.permissionsManager = permissionsManager
        self.featureToggles = featureToggles
    }

    private var isOverviewMode: Bool {
        if case .allAppsOverview = controller.displayMode {
            return true
        }
        return false
    }

    private var stacksVertically: Bool {
        controller.dockOrientation.stacksVertically(isOverview: isOverviewMode)
    }

    private var needsPermissionBanner: Bool {
        !permissionsManager.isScreenRecordingGranted || !permissionsManager.isAccessibilityGranted
    }

    public var body: some View {
        let panelRadius = DockPreviewLayoutCalculator.panelCornerRadius
        let outerShape = RoundedRectangle(cornerRadius: panelRadius, style: .continuous)
        let isFlowActive = featureToggles.isDockFlowEffectEnabled
        let isFlowAnimating = isFlowActive && controller.isPanelVisible
        let activeTheme = featureToggles.liquidGlassFlowTheme
        let activeSpeed = featureToggles.flowAnimationSpeed

        VStack(alignment: .leading, spacing: 0) {
            if isOverviewMode {
                panelHeaderBar

                Divider()
                    .opacity(0.24)

                overviewContentBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                singleAppHoverBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            if needsPermissionBanner {
                Divider()
                    .opacity(0.24)
                permissionPromptBanner
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 1.2, x: 0, y: 0.5)
        .frame(
            width: controller.activePanelFrame?.width,
            height: controller.activePanelFrame?.height,
            alignment: .top
        )
        .background(
            LiquidGlassFlowBackdropView(
                theme: activeTheme,
                speed: activeSpeed,
                intensity: isFlowAnimating ? 0.68 : 0.0
            )
        )
        .almostFlowCard(
            theme: activeTheme,
            speed: activeSpeed,
            cornerRadius: panelRadius,
            reverseRotation: activeTheme.isSecondBatchNew,
            isHero: true,
            lineWidth: isFlowActive ? 1.65 : 0.8,
            isEnabled: isFlowAnimating
        )
        .clipShape(outerShape)
        .environment(\.colorScheme, .dark)
    }

    // MARK: - Top Header Bar (Only shown in ⌥⌘D All-Apps Overview Mode)

    private var panelHeaderBar: some View {
        let isFlowActive = featureToggles.isDockFlowEffectEnabled
        let activeTheme = featureToggles.liquidGlassFlowTheme

        return HStack(spacing: 8) {
            GlassIconBadge(
                symbolName: "macwindow.on.rectangle",
                tint: isFlowActive ? activeTheme.primaryAccent : DesignTokens.HDR.violetGlow,
                size: 26
            )

            Text("Dock 窗口总览")
                .font(DesignTokens.Typography.headline)
                .foregroundStyle(DesignTokens.HDR.specularWhite)
                .lineLimit(1)

            HStack(spacing: 4) {
                Image(systemName: isFlowActive ? activeTheme.symbolName : "drop.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(isFlowActive ? activeTheme.shortTitle : "纯正液态玻璃")
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(isFlowActive ? activeTheme.primaryAccent : DesignTokens.GlassText.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill((isFlowActive ? activeTheme.primaryAccent : Color.white).opacity(0.12))
            )

            Spacer(minLength: 6)

            Button {
                controller.hidePanel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("收起预览面板 (ESC)")
        }
        .padding(.horizontal, DockPreviewLayoutCalculator.panelPadding + 2)
        .frame(height: DockPreviewLayoutCalculator.panelHeaderHeight)
    }

    // MARK: - Single-App Hover Content

    @ViewBuilder
    private var singleAppHoverBody: some View {
        if controller.windows.isEmpty {
            emptyWindowsPlaceholder(
                title: "当前应用暂无已打开的标准窗口",
                subtitle: "点击应用图标或创建新窗口后，悬停此处即可预览并管理所有窗口。"
            )
            .padding(DockPreviewLayoutCalculator.panelPadding)
        } else {
            ScrollView(stacksVertically ? .vertical : .horizontal, showsIndicators: false) {
                if stacksVertically {
                    VStack(spacing: DockPreviewLayoutCalculator.cardSpacing) {
                        ForEach(controller.windows) { item in
                            windowCard(for: item)
                        }
                    }
                    .padding(DockPreviewLayoutCalculator.panelPadding)
                } else {
                    HStack(spacing: DockPreviewLayoutCalculator.cardSpacing) {
                        ForEach(controller.windows) { item in
                            windowCard(for: item)
                        }
                    }
                    .padding(DockPreviewLayoutCalculator.panelPadding)
                }
            }
        }
    }

    // MARK: - All-Apps Overview Content (⌥⌘D)

    @ViewBuilder
    private var overviewContentBody: some View {
        if controller.appGroups.isEmpty {
            emptyWindowsPlaceholder(
                title: "当前没有已开启的标准应用窗口",
                subtitle: "当您打开 Finder、浏览器或编辑器窗口后，按 ⌥⌘D 即可总览并切换所有窗口。"
            )
            .padding(DesignTokens.Spacing.xl)
        } else {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
                    ForEach(controller.appGroups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                if let icon = group.appIcon {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        .frame(width: 18, height: 18)
                                } else {
                                    Image(systemName: "app.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(DesignTokens.SemanticColor.accentCyan)
                                }

                                Text(group.appName)
                                    .font(DesignTokens.Typography.callout)
                                    .foregroundStyle(.primary)

                                Spacer()
                            }
                            .padding(.horizontal, 4)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: DockPreviewLayoutCalculator.cardSpacing) {
                                    ForEach(group.windows) { item in
                                        windowCard(for: item)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                                .fill(Color.white.opacity(0.03))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DesignTokens.CornerRadius.md, style: .continuous)
                                .strokeBorder(
                                    featureToggles.isDockFlowEffectEnabled
                                        ? featureToggles.liquidGlassFlowTheme.primaryAccent.opacity(0.22)
                                        : Color.white.opacity(0.10),
                                    lineWidth: 0.7
                                )
                                .allowsHitTesting(false)
                        )
                    }
                }
                .padding(DockPreviewLayoutCalculator.panelPadding)
            }
        }
    }

    @ViewBuilder
    private func windowCard(for item: DockWindowItem) -> some View {
        DockWindowPreviewCard(
            window: item,
            thumbnail: controller.thumbnails[item.windowID],
            isSelected: controller.hoveredWindowID == item.windowID,
            flowTheme: (featureToggles.isDockFlowEffectEnabled && controller.isPanelVisible)
                ? featureToggles.liquidGlassFlowTheme
                : nil,
            flowSpeed: featureToggles.flowAnimationSpeed,
            onHoverChanged: { hovering in
                if hovering {
                    controller.hoveredWindowID = item.windowID
                } else if controller.hoveredWindowID == item.windowID {
                    controller.hoveredWindowID = nil
                }
            },
            onActivate: {
                controller.activateWindow(item)
            },
            onToggleMinimize: {
                controller.toggleMinimizeWindow(item)
            },
            onToggleMaximize: {
                controller.toggleMaximizeWindow(item)
            },
            onClose: {
                controller.closeWindow(item)
            }
        )
    }

    private func emptyWindowsPlaceholder(title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            GlassIconBadge(
                symbolName: "macwindow.badge.plus",
                tint: DesignTokens.SemanticColor.accentCyan,
                size: 36
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(DesignTokens.Typography.callout)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(DesignTokens.Typography.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(minWidth: 260, minHeight: 96)
    }

    // MARK: - Bottom Permission Graceful Degradation Banner

    private func permissionRow(message: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        Group {
            Text(message)
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Spacer(minLength: 6)

            Button(action: action) {
                HStack(spacing: 4) {
                    Text(buttonTitle)
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 8.5, weight: .bold))
                }
            }
            .buttonStyle(
                GlassButtonStyle(
                    cornerRadius: 7,
                    tint: DesignTokens.SemanticColor.warning,
                    isProminent: true,
                    horizontalPadding: 9,
                    verticalPadding: 4
                )
            )
        }
    }

    private var permissionPromptBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DesignTokens.SemanticColor.warning)

            if !permissionsManager.isScreenRecordingGranted {
                permissionRow(
                    message: "未授予屏幕录制权限，已降级为应用图标与窗口尺寸状态卡片",
                    buttonTitle: "一键授权屏幕录制"
                ) {
                    permissionsManager.requestScreenRecording()
                }
            } else if !permissionsManager.isAccessibilityGranted {
                permissionRow(
                    message: "未授予辅助功能权限，开启后可枚举最小化窗口并执行缩放/关闭",
                    buttonTitle: "一键授权辅助功能"
                ) {
                    permissionsManager.requestAccessibility()
                }
            }
        }
        .padding(.horizontal, DockPreviewLayoutCalculator.panelPadding)
        .frame(height: DockPreviewLayoutCalculator.permissionBannerHeight)
    }
}
