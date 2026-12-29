import AppKit
import SwiftUI

/// Unified macOS 26/27 Liquid Glass menu bar control center popover.
/// Single cohesive water-droplet glass surface, zero inline gear clutter, zero text truncation,
/// restrained 3-column core telemetry + full-width amber-aware memory pressure bar.
public struct MenuPopoverView: View {
    @ObservedObject var statusController: StatusItemController
    @ObservedObject var featureToggles: FeatureToggles
    @ObservedObject var permissionsManager: PermissionsManager
    @ObservedObject var systemMonitor: SystemMonitorService
    let switchboard: FeatureSwitchboard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var onOpenSettings: () -> Void
    var onOpenPermissions: (() -> Void)?
    var onEngageCleanMode: () -> Void
    var onOpenDockOverview: (() -> Void)?
    var onQuit: () -> Void

    public init(
        statusController: StatusItemController,
        featureToggles: FeatureToggles = .shared,
        permissionsManager: PermissionsManager = .shared,
        systemMonitor: SystemMonitorService = .shared,
        switchboard: FeatureSwitchboard = .shared,
        onOpenSettings: @escaping () -> Void,
        onOpenPermissions: (() -> Void)? = nil,
        onEngageCleanMode: @escaping () -> Void,
        onOpenDockOverview: (() -> Void)? = nil,
        onQuit: @escaping () -> Void
    ) {
        self.statusController = statusController
        self.featureToggles = featureToggles
        self.permissionsManager = permissionsManager
        self.systemMonitor = systemMonitor
        self.switchboard = switchboard
        self.onOpenSettings = onOpenSettings
        self.onOpenPermissions = onOpenPermissions
        self.onEngageCleanMode = onEngageCleanMode
        self.onOpenDockOverview = onOpenDockOverview
        self.onQuit = onQuit
    }

    private var snap: SystemMetricsSnapshot {
        systemMonitor.snapshot
    }

    public var body: some View {
        let targetSize = StatusItemController.preferredPopoverSize(
            for: featureToggles,
            isExpanded: statusController.isExpanded
        )
        let panelRadius = StatusItemController.panelCornerRadius
        let outerShape = RoundedRectangle(cornerRadius: panelRadius, style: .continuous)

        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    cleanModeRow
                        .padding(.horizontal, 14)
                        .padding(.top, 12)
                        .padding(.bottom, 9)

                    hairlineDivider

                    dockPreviewRow
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                    hairlineDivider

                    screenshotSection
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                    hairlineDivider

                    systemMonitorSection
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                }
            }

            hairlineDivider

            footerBar
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
        }
        .shadow(color: .black.opacity(0.24), radius: 1.0, x: 0, y: 0.5)
        .frame(width: targetSize.width, height: targetSize.height, alignment: .top)
        .overlay(
            outerShape
                .strokeBorder(
                    DesignTokens.HDR.rimGradient(topOpacity: 0.34, bottomOpacity: 0.08),
                    lineWidth: 0.8
                )
                .allowsHitTesting(false)
        )
        .clipShape(outerShape)
        .environment(\.colorScheme, .dark)
    }

    private func moduleGlyph(symbolName: String, isOn: Bool, accent: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isOn ? accent.opacity(0.18) : Color.white.opacity(0.06))
                .frame(width: 26, height: 26)

            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? accent : DesignTokens.GlassText.tertiary)
        }
    }

    private func engageCleanModeAction() {
        if !featureToggles.isCleanModeFeatureEnabled {
            switchboard.setCleanModeModuleEnabled(true)
        }
        onEngageCleanMode()
    }

    private func triggerScreenshot(_ mode: ScreenshotCaptureMode) {
        if !featureToggles.isScreenshotEnabled {
            switchboard.setScreenshotEnabled(true)
        }
        if !statusController.isPinned {
            statusController.closePopover(force: true)
        }
        ScreenshotController.shared.triggerCapture(mode: mode)
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.11))
            .frame(height: 0.5)
            .padding(.horizontal, 14)
    }

    // MARK: - 1. Clean Mode Row (Single-Line, Zero Truncation, Zero Inline Gear)

    private var cleanModeRow: some View {
        HStack(spacing: 10) {
            moduleGlyph(
                symbolName: "lock.display",
                isOn: featureToggles.isCleanModeFeatureEnabled,
                accent: DesignTokens.HDR.emeraldGlow
            )

            Button(action: engageCleanModeAction) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("清洁模式")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(DesignTokens.GlassText.primary)
                        .lineLimit(1)

                    Text(
                        permissionsManager.isAccessibilityGranted
                            ? "黑屏锁键鼠 · 6×⌘ 解除"
                            : "需辅助功能权限以启用防误触"
                    )
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(DesignTokens.GlassText.secondary)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: engageCleanModeAction) {
                Text("进入")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DesignTokens.GlassText.primary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.11))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
            .help("立即进入黑屏清洁模式（连按 6 次 ⌘ 解除）")

            PopoverModuleToggle(isOn: featureToggles.isCleanModeFeatureEnabled) {
                switchboard.setCleanModeModuleEnabled(!featureToggles.isCleanModeFeatureEnabled)
            }
            .help(featureToggles.isCleanModeFeatureEnabled ? "停用清洁模式模块" : "启用清洁模式模块")
        }
    }

    // MARK: - 2. Dock Window Previews Row (Single-Line, Zero Truncation, Zero Inline Gear)

    private var dockPreviewRow: some View {
        HStack(spacing: 10) {
            moduleGlyph(
                symbolName: "dock.rectangle",
                isOn: featureToggles.isDockPreviewEnabled,
                accent: Color.accentColor
            )

            Button {
                if !featureToggles.isDockPreviewEnabled {
                    switchboard.setDockPreviewEnabled(true)
                }
                if let onOpenDockOverview {
                    onOpenDockOverview()
                } else {
                    DockPreviewController.shared.showAllAppsOverview()
                }
            } label: {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text("Dock 窗口预览")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(DesignTokens.GlassText.primary)
                            .lineLimit(1)

                        if featureToggles.isDockPreviewEnabled {
                            PopoverShortcutBadge(text: "⌥⌘D")
                        }
                    }

                    Text(
                        featureToggles.isDockPreviewEnabled
                            ? "悬停图标预览窗口 · 点击打开总览"
                            : "已停用 · 点击开启窗口总览"
                    )
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(DesignTokens.GlassText.secondary)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            PopoverModuleToggle(isOn: featureToggles.isDockPreviewEnabled) {
                switchboard.setDockPreviewEnabled(!featureToggles.isDockPreviewEnabled)
            }
            .help(featureToggles.isDockPreviewEnabled ? "关闭 Dock 窗口预览" : "开启 Dock 窗口预览")
        }
    }

    // MARK: - 3. Screenshot Row + Single Restrained Action Strip (Zero Truncation, Zero Inline Gear)

    private var screenshotSection: some View {
        let interactiveKey = featureToggles.screenshotInteractiveShortcut.isEnabled
            ? featureToggles.screenshotInteractiveShortcut.displayString
            : nil

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                moduleGlyph(
                    symbolName: "camera.viewfinder",
                    isOn: featureToggles.isScreenshotEnabled,
                    accent: DesignTokens.HDR.violetGlow
                )

                Button {
                    triggerScreenshot(.interactive)
                } label: {
                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text("截图与标注")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(DesignTokens.GlassText.primary)
                                .lineLimit(1)

                            if let interactiveKey {
                                PopoverShortcutBadge(text: interactiveKey)
                            }
                        }

                        Text(
                            featureToggles.isScreenshotEnabled
                                ? "区域框选 · 窗口识别 · 贴图"
                                : "已停用 · 点击开启并立即截图"
                        )
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(DesignTokens.GlassText.secondary)
                        .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                PopoverModuleToggle(isOn: featureToggles.isScreenshotEnabled) {
                    switchboard.setScreenshotEnabled(!featureToggles.isScreenshotEnabled)
                }
                .help(featureToggles.isScreenshotEnabled ? "关闭截图与标注模块" : "开启截图与标注模块")
            }

            HStack(spacing: 6) {
                PopoverQuickActionPill(symbolName: "viewfinder", title: "区域") {
                    triggerScreenshot(.interactive)
                }
                .help("区域 / 窗口智能截图")

                PopoverQuickActionPill(symbolName: "rectangle.inset.filled", title: "全屏") {
                    triggerScreenshot(.fullScreen)
                }
                .help("全屏截图 (\(featureToggles.screenshotFullScreenShortcut.displayString))")

                PopoverQuickActionPill(symbolName: "doc.on.clipboard", title: "剪贴板") {
                    triggerScreenshot(.clipboard)
                }
                .help("从剪贴板图片打开标注 (\(featureToggles.screenshotClipboardShortcut.displayString))")

                Button {
                    featureToggles.screenshotPlayShutterSound.toggle()
                    if featureToggles.screenshotPlayShutterSound {
                        ShutterSoundEngine.shared.play(toggles: featureToggles)
                    }
                } label: {
                    Image(
                        systemName: featureToggles.screenshotPlayShutterSound
                            ? "speaker.wave.2"
                            : "speaker.slash"
                    )
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(
                        featureToggles.screenshotPlayShutterSound
                            ? DesignTokens.GlassText.primary
                            : DesignTokens.GlassText.tertiary
                    )
                    .frame(width: 30, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(featureToggles.screenshotPlayShutterSound ? 0.10 : 0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(
                    featureToggles.screenshotPlayShutterSound
                        ? "快门提示音已开启（\(featureToggles.activeShutterSoundDisplayTitle)）· 点此静音"
                        : "快门提示音已静音 · 点此开启"
                )
            }
        }
    }

    // MARK: - 4. Unified System Monitor (3-Column Core Telemetry + Full-Width Amber Memory Bar)

    private var systemMonitorSection: some View {
        let cpuColor = DesignTokens.SemanticColor.statusColor(forPercentage: snap.cpuUsagePercent)
        let gpuColor = DesignTokens.SemanticColor.statusColor(forPercentage: snap.gpuUsagePercent)
        let tempColor = snap.cpuTemperatureCelsius.map {
            DesignTokens.SemanticColor.temperatureColor(celsius: $0)
        } ?? DesignTokens.SemanticColor.normal
        let pressure = snap.memoryPressure
        let pressureColor = pressure.semanticColor

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text("系统监控")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.GlassText.primary)

                Text(featureToggles.isSystemMonitorEnabled ? snap.gpuModelName : "已暂停")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(DesignTokens.GlassText.tertiary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if featureToggles.isSystemMonitorEnabled {
                    PopoverIconButton(symbolName: "arrow.clockwise") {
                        systemMonitor.sampleNow()
                    }
                    .help("立即刷新传感器采样")
                }

                PopoverModuleToggle(isOn: featureToggles.isSystemMonitorEnabled) {
                    switchboard.setSystemMonitorEnabled(!featureToggles.isSystemMonitorEnabled)
                }
                .help(featureToggles.isSystemMonitorEnabled ? "关闭系统监控" : "开启系统监控")
            }

            if featureToggles.isSystemMonitorEnabled {
                HStack(spacing: 7) {
                    CompactTelemetryTile(
                        symbolName: "cpu",
                        label: "CPU",
                        value: SystemMonitorFormatter.formatPercentage(snap.cpuUsagePercent),
                        ratio: snap.cpuUsagePercent / 100.0,
                        statusColor: cpuColor,
                        isPinned: featureToggles.menuBarDisplayStyle != .iconOnly && featureToggles.showCPUInMenuBar
                    ) {
                        toggleMetricInMenuBar(\.showCPUInMenuBar)
                    }

                    CompactTelemetryTile(
                        symbolName: "cube.transparent",
                        label: "GPU",
                        value: SystemMonitorFormatter.formatPercentage(snap.gpuUsagePercent),
                        ratio: snap.gpuUsagePercent / 100.0,
                        statusColor: gpuColor,
                        isPinned: featureToggles.menuBarDisplayStyle != .iconOnly && featureToggles.showGPUInMenuBar
                    ) {
                        toggleMetricInMenuBar(\.showGPUInMenuBar)
                    }

                    CompactTelemetryTile(
                        symbolName: "thermometer.medium",
                        label: "温度",
                        value: SystemMonitorFormatter.formatTemperature(snap.cpuTemperatureCelsius),
                        ratio: min(1.0, max(0.08, ((snap.cpuTemperatureCelsius ?? 38.0) - 25.0) / 75.0)),
                        statusColor: tempColor,
                        isPinned: featureToggles.menuBarDisplayStyle != .iconOnly && featureToggles.showTemperatureInMenuBar
                    ) {
                        toggleMetricInMenuBar(\.showTemperatureInMenuBar)
                    }
                }

                // Full-width memory pressure bar (restrained amber warning, never flat white when stressed)
                Button {
                    toggleMetricInMenuBar(\.showMemoryInMenuBar)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Image(systemName: "memorychip")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(DesignTokens.GlassText.secondary)

                            Text(
                                String(
                                    format: "内存 %.1f / %.0f GB",
                                    snap.memoryUsedGB,
                                    snap.memoryTotalGB
                                )
                            )
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(DesignTokens.GlassText.primary)
                            .lineLimit(1)

                            Spacer(minLength: 4)

                            HStack(spacing: 4) {
                                Circle()
                                    .fill(pressureColor)
                                    .frame(width: 5.5, height: 5.5)
                                Text(pressure.label)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(
                                        pressure == .normal
                                            ? DesignTokens.GlassText.secondary
                                            : pressureColor
                                    )
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(
                                        pressure == .normal
                                            ? Color.white.opacity(0.08)
                                            : pressureColor.opacity(0.16)
                                    )
                            )

                            Text(SystemMonitorFormatter.formatPercentage(snap.memoryUsagePercent))
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(
                                    pressure == .normal
                                        ? DesignTokens.GlassText.primary
                                        : pressureColor
                                )
                        }

                        GeometryReader { geo in
                            let clamped = min(1.0, max(0.03, snap.memoryUsagePercent / 100.0))
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.white.opacity(0.12))
                                Capsule()
                                    .fill(
                                        pressure == .normal
                                            ? Color.white.opacity(0.84)
                                            : pressureColor
                                    )
                                    .frame(width: max(4, geo.size.width * clamped))
                            }
                        }
                        .frame(height: 4)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.white.opacity(0.055))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(
                                pressure == .normal
                                    ? Color.white.opacity(0.10)
                                    : pressureColor.opacity(0.32),
                                lineWidth: 0.6
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("点击切换是否在顶部菜单栏常驻显示内存占用")
            }

            if statusController.isExpanded {
                VStack(alignment: .leading, spacing: 9) {
                    Rectangle()
                        .fill(Color.white.opacity(0.10))
                        .frame(height: 0.5)

                    menuBarQuickSelectorBlock

                    if featureToggles.isSystemMonitorEnabled {
                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 0.5)

                        SystemMonitorDashboardView(
                            monitorService: systemMonitor,
                            featureToggles: featureToggles,
                            compactLayout: true
                        )
                    }
                }
                .padding(.top, 2)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
            }

            Button {
                if reduceMotion {
                    statusController.isExpanded.toggle()
                } else {
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.88)) {
                        statusController.isExpanded.toggle()
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Spacer()
                    Image(systemName: statusController.isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                    Text(statusController.isExpanded ? "收起详情" : "展开曲线与菜单栏选项")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(DesignTokens.GlassText.secondary)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Expandable Menu Bar Quick Selector Block

    private var menuBarQuickSelectorBlock: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("菜单栏显示项")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DesignTokens.GlassText.secondary)

                Spacer()

                Button {
                    statusController.closePopover()
                    featureToggles.isMenuBarHidden = true
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("隐藏顶栏 (⌥⌘A)")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(DesignTokens.GlassText.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("彻底隐藏顶部菜单栏图标，按 ⌥⌘A 或重新打开 almost 即可恢复")
            }

            let metricPills: [(title: String, keyPath: ReferenceWritableKeyPath<FeatureToggles, Bool>)] = [
                ("CPU", \.showCPUInMenuBar),
                ("温度", \.showTemperatureInMenuBar),
                ("内存", \.showMemoryInMenuBar),
                ("压力", \.showMemoryPressureInMenuBar),
                ("GPU", \.showGPUInMenuBar)
            ]

            HStack(spacing: 5) {
                CleanMenuBarPill(title: "图标", isSelected: featureToggles.showIconInMenuBar) {
                    featureToggles.showIconInMenuBar.toggle()
                }

                ForEach(metricPills, id: \.title) { pill in
                    CleanMenuBarPill(
                        title: pill.title,
                        isSelected: featureToggles.menuBarDisplayStyle != .iconOnly && featureToggles[keyPath: pill.keyPath]
                    ) {
                        toggleMetricInMenuBar(pill.keyPath)
                    }
                }
            }
        }
    }

    private func toggleMetricInMenuBar(_ keyPath: ReferenceWritableKeyPath<FeatureToggles, Bool>) {
        if !featureToggles.isSystemMonitorEnabled {
            switchboard.setSystemMonitorEnabled(true)
        }
        if featureToggles.menuBarDisplayStyle == .iconOnly {
            featureToggles.menuBarDisplayStyle = .compact
            featureToggles[keyPath: keyPath] = true
        } else {
            featureToggles[keyPath: keyPath].toggle()
        }
    }

    // MARK: - 5. Clean Bottom Footer Bar (No Version Clutter)

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button(action: onOpenSettings) {
                HStack(spacing: 5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                    Text("设置…")
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(DesignTokens.GlassText.secondary)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("打开 almost 设置中心 (⌘,)")

            if !permissionsManager.allPermissionsGranted {
                Button {
                    if let onOpenPermissions {
                        onOpenPermissions()
                    } else {
                        onOpenSettings()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(DesignTokens.SemanticColor.warning)
                            .frame(width: 5.5, height: 5.5)
                        Text("权限 \(permissionsManager.grantedCount)/3")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(DesignTokens.SemanticColor.warning)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(DesignTokens.SemanticColor.warning.opacity(0.14))
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("点此查看并授予剩余系统权限")
            }

            Spacer()

            Button {
                statusController.isPinned.toggle()
            } label: {
                Image(systemName: statusController.isPinned ? "pin.fill" : "pin")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(statusController.isPinned ? Color.accentColor : DesignTokens.GlassText.secondary)
                    .rotationEffect(.degrees(statusController.isPinned ? 0 : 45))
                    .frame(width: 24, height: 22)
                    .background(
                        Circle()
                            .fill(statusController.isPinned ? Color.white.opacity(0.14) : Color.clear)
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(statusController.isPinned ? "已固定面板 · 点此取消固定" : "固定面板在屏幕上")

            MoreActionsMenuButton(statusController: statusController)
        }
    }
}

// MARK: - Subcomponents

private struct PopoverShortcutBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(DesignTokens.GlassText.secondary)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(Color.white.opacity(0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )
    }
}

private struct PopoverModuleToggle: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Color.accentColor : Color.white.opacity(0.16))
                    .frame(width: 30, height: 17)

                Circle()
                    .fill(Color.white)
                    .frame(width: 13, height: 13)
                    .padding(2)
                    .shadow(color: .black.opacity(0.22), radius: 1, y: 0.5)
            }
            .animation(.easeInOut(duration: 0.14), value: isOn)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct PopoverQuickActionPill: View {
    let symbolName: String
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbolName)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(DesignTokens.GlassText.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.white.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct PopoverIconButton: View {
    let symbolName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(DesignTokens.GlassText.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct CompactTelemetryTile: View {
    let symbolName: String
    let label: String
    let value: String
    let ratio: Double
    let statusColor: Color
    let isPinned: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: symbolName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(isPinned ? DesignTokens.GlassText.primary : DesignTokens.GlassText.secondary)

                    Text(label)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(DesignTokens.GlassText.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    Circle()
                        .fill(statusColor)
                        .frame(width: 5, height: 5)
                }

                Text(value)
                    .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(DesignTokens.GlassText.primary)
                    .lineLimit(1)

                GeometryReader { geo in
                    let clamped = min(1.0, max(0.05, ratio))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(statusColor == DesignTokens.SemanticColor.normal ? Color.white.opacity(0.80) : statusColor)
                            .frame(width: max(3, geo.size.width * clamped))
                    }
                }
                .frame(height: 3)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.white.opacity(isPinned ? 0.08 : 0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        Color.white.opacity(isPinned ? 0.16 : 0.09),
                        lineWidth: 0.6
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("点击切换是否在菜单栏显示\(label)（当前：\(isPinned ? "已显示" : "未显示")）")
    }
}

private struct CleanMenuBarPill: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? DesignTokens.GlassText.primary : DesignTokens.GlassText.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(isSelected ? Color.accentColor : Color.white.opacity(0.10))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct MoreActionsMenuButton: View {
    let statusController: StatusItemController

    var body: some View {
        Button {
            let menu = statusController.buildQuickActionsMenu(includeOpenPanel: false)
            if let event = NSApp.currentEvent,
               let contentView = statusController.contentViewForContextMenu {
                NSMenu.popUpContextMenu(menu, with: event, for: contentView)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(DesignTokens.GlassText.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("更多选项（定制菜单栏显示内容、隐藏菜单栏、退出 almost）")
    }
}
