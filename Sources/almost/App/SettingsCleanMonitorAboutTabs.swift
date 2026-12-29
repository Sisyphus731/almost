import AppKit
import SwiftUI

extension SettingsView {
    // MARK: - Tab 4: 清洁模式 (Clean Mode Tab)

    var cleanModeSettingsTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("黑屏锁定与解锁灵敏度")

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsControlRow(
                            symbolName: "lock.display",
                            title: "启用清洁模式模块",
                            subtitle: "控制菜单栏入口展示；启动或切换此开关绝不会自动黑屏"
                        ) {
                            SettingsSwitch(
                                isOn: Binding(
                                    get: { featureToggles.isCleanModeFeatureEnabled },
                                    set: { switchboard.setCleanModeModuleEnabled($0) }
                                )
                            )
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "sparkles.rectangle.stack",
                            title: "立即进入清洁模式",
                            subtitle: "全屏置黑拦截键鼠与触控板，擦拭后连按 6 次 ⌘ 解除"
                        ) {
                            SettingsActionButton(
                                title: "开启清洁模式",
                                symbolName: "lock.display",
                                isProminent: true
                            ) {
                                if let onEngageCleanMode {
                                    onEngageCleanMode()
                                } else {
                                    CleanModeController.shared.engage()
                                }
                            }
                            .disabled(!featureToggles.isCleanModeFeatureEnabled)
                        }

                        SettingsDivider()

                        SettingsSliderRow(
                            symbolName: "command",
                            title: "连按 6 次 ⌘ 时间窗口",
                            subtitle: "相邻两次 ⌘ 按键的最大允许间隔（1.0–3.0 秒，默认 1.8 秒）",
                            value: $featureToggles.cleanModeUnlockTimeWindow,
                            range: 1.0...3.0,
                            step: 0.1,
                            formattedValue: String(format: "%.1f s", featureToggles.cleanModeUnlockTimeWindow),
                            isDisabled: !featureToggles.isCleanModeFeatureEnabled
                        )
                    }
                }
            }

            // Compact 1-line trust bar (replaces verbose 40%-page safety manual)
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(DesignTokens.SemanticColor.normal)

                Text("防锁死三重保障：权限预检保险丝 · 异常断连自动退出 · OLED 防烧屏呼吸")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                SettingsInfoPopoverButton(
                    title: "防锁死安全保障说明",
                    message: "1. 权限预检保险丝：未授权辅助功能或输入监控时绝不进入黑屏。\n2. 异常断连自动退出：内置看门狗实时巡检事件通道，异常立即解除。\n3. OLED 防烧屏呼吸：静止 4 秒自动降亮保护屏幕，敲任意键即刻唤醒。"
                )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                    .fill(SettingsPalette.cardFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                    .strokeBorder(SettingsPalette.cardBorder(for: colorScheme), lineWidth: 0.75)
            )
        }
    }

    // MARK: - Tab 5: 系统监控 (System Monitor Tab — Precision 2×2 Instrument Dashboard)

    var systemMonitorSettingsTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("采样引擎与刷新频率")

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsControlRow(
                            symbolName: "gauge.with.dots.needle.33percent",
                            title: "启用实时系统监控",
                            subtitle: "采集 Apple Silicon CPU、GPU、芯片温度与内存压力；关闭零后台开销"
                        ) {
                            SettingsSwitch(
                                isOn: Binding(
                                    get: { featureToggles.isSystemMonitorEnabled },
                                    set: { switchboard.setSystemMonitorEnabled($0) }
                                )
                            )
                        }

                        SettingsDivider()

                        SettingsSliderRow(
                            symbolName: "waveform.path.ecg",
                            title: "后台采样刷新间隔",
                            subtitle: "传感器轮询周期（1.0–10.0 秒，默认 2.0 秒）",
                            value: $featureToggles.monitorRefreshInterval,
                            range: 1.0...10.0,
                            step: 0.5,
                            formattedValue: String(format: "%.1f s", featureToggles.monitorRefreshInterval),
                            isDisabled: !featureToggles.isSystemMonitorEnabled
                        )
                    }
                }
            }

            if featureToggles.isSystemMonitorEnabled {
                VStack(alignment: .leading, spacing: 8) {
                    SettingsSectionTitle("实时硬件仪表")

                    SystemMonitorDashboardView(
                        monitorService: .shared,
                        featureToggles: featureToggles,
                        compactLayout: false
                    )
                }
            } else {
                SettingsGroupCard {
                    HStack(spacing: 10) {
                        SettingsRowGlyph(symbolName: "pause.circle")
                        Text("实时系统监控已停用，后台传感器轮询已休眠。开启上方开关即可恢复。")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
            }
        }
    }

    // MARK: - Tab 6: 权限与关于 (Permissions & About Tab — Zero Duplicate Truncated Shortcut Cards)

    var permissionsAndAboutTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            permissionsCardsSection

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("关于 almost")

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            BrandAppIconView(size: 52)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text("almost")
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                    Text(FeatureToggles.appVersion)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6.5)
                                        .padding(.vertical, 2)
                                        .background(
                                            Capsule().fill(Color.primary.opacity(0.07))
                                        )
                                }

                                Text("专为 Apple Silicon 打造的 macOS 原生液态玻璃效率工具箱")
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(.secondary)

                                Text("屏幕清洁防误触 · Dock 窗口预览 · 十合一截图标注 · 精密硬件监控")
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(.tertiary)
                            }

                            Spacer()
                        }

                        SettingsDivider()

                        HStack {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("重置偏好设置")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text("恢复默认菜单栏布局、Dock 主题与快捷键（保留已解锁成就）")
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            SettingsActionButton(
                                title: "恢复默认设置",
                                symbolName: "arrow.counterclockwise",
                                isDestructive: true
                            ) {
                                showResetConfirmation = true
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - 3-Permission Management Card

    private var permissionsCardsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SettingsSectionTitle("macOS 系统隐私权限 (\(permissionsManager.grantedCount)/3 已授权)")
                Spacer()
                Button {
                    permissionsManager.refresh()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("刷新状态")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(PermissionKind.allCases.enumerated()), id: \.element.id) { index, kind in
                        let isGranted = permissionsManager.isGranted(kind)

                        if index > 0 {
                            SettingsDivider()
                        }

                        HStack(spacing: 10) {
                            SettingsRowGlyph(symbolName: kind.symbolName)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 7) {
                                    Text(kind.title)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(.primary)

                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(isGranted ? DesignTokens.SemanticColor.normal : DesignTokens.SemanticColor.warning)
                                            .frame(width: 6, height: 6)
                                        Text(isGranted ? "已授权" : "待授权")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(isGranted ? DesignTokens.SemanticColor.normal : DesignTokens.SemanticColor.warning)
                                    }
                                }

                                Text(kind.usageDescription)
                                    .font(.system(size: 11.5, weight: .regular))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            Spacer(minLength: 10)

                            HStack(spacing: 7) {
                                if !isGranted {
                                    SettingsActionButton(title: "重置并授权", isProminent: true) {
                                        permissionsManager.resetAndRequest(kind)
                                    }
                                    .help("清除旧签名权限缓存并重新弹出系统授权提示")
                                }

                                SettingsActionButton(title: "打开设置", symbolName: "macwindow") {
                                    permissionsManager.openSystemSettings(for: kind)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
