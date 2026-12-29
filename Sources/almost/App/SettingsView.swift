import AppKit
import SwiftUI

/// Native macOS 26/27 Tahoe Settings Center hosted inside `SettingsWindowController`.
/// Features authentic `NSVisualEffectView(.sidebar)` translucency and crisp Light/Dark dual-mode surfaces.
public struct SettingsView: View {
    @ObservedObject var router: SettingsRouter
    @ObservedObject var featureToggles: FeatureToggles
    @ObservedObject var permissionsManager: PermissionsManager
    let switchboard: FeatureSwitchboard
    @ObservedObject var launchAtLoginManager: LaunchAtLoginManager
    var onEngageCleanMode: (() -> Void)?

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var showResetConfirmation: Bool = false
    @State var selectedIconThemeFilter: MenuBarIconTheme? = nil
    @State var selectedIconRarityFilter: MenuBarIconRarity? = nil
    @State var selectedStudioPackFilter: StudioVectorPack? = nil
    @State var customEmojiDraft: String = ""
    @State var customImportError: String? = nil
    @State var isCustomDropTargeted: Bool = false

    static let cardIconIndigo = Color(red: 0.35, green: 0.42, blue: 0.92)
    static let cardIconTeal = Color(red: 0.12, green: 0.62, blue: 0.76)
    static let cardIconEmerald = Color(red: 0.18, green: 0.72, blue: 0.42)
    static let cardIconViolet = Color(red: 0.50, green: 0.40, blue: 0.92)
    static let cardIconGold = Color(red: 0.88, green: 0.58, blue: 0.12)

    public init(
        router: SettingsRouter = .shared,
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        switchboard: FeatureSwitchboard = .shared,
        launchAtLoginManager: LaunchAtLoginManager = .shared,
        onEngageCleanMode: (() -> Void)? = nil
    ) {
        self.router = router
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.switchboard = switchboard
        self.launchAtLoginManager = launchAtLoginManager
        self.onEngageCleanMode = onEngageCleanMode
    }

    public var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 204)
                .background(
                    SettingsSidebarBackdrop()
                        .ignoresSafeArea(.container, edges: .top)
                )

            Rectangle()
                .fill(SettingsPalette.dividerColor(for: colorScheme))
                .frame(width: 0.75)
                .ignoresSafeArea(.container, edges: .top)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 18) {
                    pageTitleHeader

                    if featureToggles.isMenuBarHidden {
                        hiddenMenuBarRestoreBanner
                    }

                    activeTabContent
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(router.selectedTab)
            .transition(reduceMotion ? .identity : .opacity)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: router.selectedTab)
            .background(
                SettingsPalette.canvasBackground(for: colorScheme)
                    .ignoresSafeArea(.container, edges: .top)
            )
        }
        .frame(minWidth: 760, minHeight: 540)
        .confirmationDialog(
            "确定要恢复所有默认设置吗？",
            isPresented: $showResetConfirmation,
            titleVisibility: .visible
        ) {
            Button("恢复默认设置", role: .destructive) {
                featureToggles.resetToDefaults()
                switchboard.syncAllServices()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("菜单栏显示模式、Dock 预览流光主题、截图偏好与自定义快捷键将恢复为出厂默认值（已累积的任务解锁进度会予以保留）。")
        }
    }

    // MARK: - 1. Native Translucent Left Sidebar (Small Refined Colored Icons Only Here)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            Spacer()
                .frame(height: 12)

            ForEach([SettingsTab.general, .iconWorkshop, .dockPreview, .screenshot, .cleanMode, .systemMonitor]) { tab in
                sidebarRow(for: tab)
            }

            Spacer()

            Rectangle()
                .fill(SettingsPalette.dividerColor(for: colorScheme))
                .frame(height: 0.75)
                .padding(.horizontal, 6)
                .padding(.vertical, 6)

            sidebarRow(for: .permissionsAndAbout)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
    }

    private func sidebarRow(for tab: SettingsTab) -> some View {
        let isSelected = (router.selectedTab == tab)

        return Button {
            router.selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(sidebarBadgeColor(for: tab))
                        .frame(width: 20, height: 20)

                    Image(systemName: tab.symbolName)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.white)
                }

                Text(tab.rawValue)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                if tab == .iconWorkshop && !featureToggles.unreadUnlockedIconIDs.isEmpty {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                }

                if tab == .permissionsAndAbout && !permissionsManager.allPermissionsGranted {
                    Circle()
                        .fill(DesignTokens.SemanticColor.warning)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SettingsSidebarButtonStyle(isSelected: isSelected))
    }

    private func sidebarBadgeColor(for tab: SettingsTab) -> Color {
        switch tab {
        case .general:
            return Color(red: 0.44, green: 0.48, blue: 0.56)
        case .iconWorkshop:
            return Self.cardIconIndigo
        case .dockPreview:
            return Color(red: 0.08, green: 0.52, blue: 0.96)
        case .screenshot:
            return Self.cardIconViolet
        case .cleanMode:
            return Self.cardIconEmerald
        case .systemMonitor:
            return Self.cardIconTeal
        case .permissionsAndAbout:
            return Color(red: 0.90, green: 0.54, blue: 0.16)
        }
    }

    // MARK: - 2. Crisp Native Page Header (No Redundant 36px Block or Wall of Subtitle)

    private var pageTitleHeader: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(router.selectedTab.rawValue)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)

            SettingsInfoPopoverButton(
                title: router.selectedTab.rawValue,
                message: pageSubtitle(for: router.selectedTab)
            )

            Spacer()
        }
    }

    private func pageSubtitle(for tab: SettingsTab) -> String {
        switch tab {
        case .general:
            return "定制菜单栏显示样式、常驻硬件指标与开机启动偏好。"
        case .iconWorkshop:
            return "自由切换 40 款经典成就图标、3 套自绘矢量包，或导入任意 Emoji / PNG / SVG 定制专属 18×18 高清顶栏标志。"
        case .dockPreview:
            return "配置 Dock 图标悬停窗口预览、全局多窗口总览 (⌥⌘D) 以及纯正水滴折射与 8 款流光特效。"
        case .screenshot:
            return "管理区域/窗口/全屏截图快捷键、捕获后默认动作、渐变衬底与完成快门音效。"
        case .cleanMode:
            return "一键全屏置黑并拦截键鼠与触控板误触，连按 6 次 ⌘ Command 键安全解除。"
        case .systemMonitor:
            return "调整 Apple Silicon CPU、GPU、芯片温度与内存压力的采样周期，查看实时硬件仪表曲线。"
        case .permissionsAndAbout:
            return "管理 macOS 系统隐私授权状态、软件版本信息与默认设置恢复。"
        }
    }

    // MARK: - Hidden Menu Bar Restore Banner

    private var hiddenMenuBarRestoreBanner: some View {
        SettingsGroupCard {
            HStack(spacing: 12) {
                SettingsRowGlyph(symbolName: "eye.slash", tint: DesignTokens.SemanticColor.warning)

                VStack(alignment: .leading, spacing: 2) {
                    Text("菜单栏图标当前处于隐藏状态")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("按 ⌥⌘A 或点击右侧按钮即可立即恢复顶部菜单栏显示。")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                SettingsActionButton(title: "立即恢复", symbolName: "eye", isProminent: true) {
                    featureToggles.isMenuBarHidden = false
                }
            }
        }
    }

    // MARK: - Active Tab Router

    @ViewBuilder
    private var activeTabContent: some View {
        switch router.selectedTab {
        case .general:
            generalSettingsTab
        case .iconWorkshop:
            iconWorkshopSettingsTab
        case .dockPreview:
            dockPreviewSettingsTab
        case .screenshot:
            screenshotSettingsTab
        case .cleanMode:
            cleanModeSettingsTab
        case .systemMonitor:
            systemMonitorSettingsTab
        case .permissionsAndAbout:
            permissionsAndAboutTab
        }
    }
}
