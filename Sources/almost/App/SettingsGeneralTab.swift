import AppKit
import SwiftUI

extension SettingsView {
    // MARK: - Tab 1: 通用 (General & Menu Bar Appearance)

    var generalSettingsTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            liveMenuBarPreviewHeader

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    SettingsSectionTitle("菜单栏显示模式")
                    SettingsInfoPopoverButton(
                        title: "隐藏菜单栏如何唤回",
                        message: "隐藏菜单栏后，随时按全局快捷键 ⌥⌘A 或重新打开 almost.app 即可唤回面板并恢复显示。"
                    )
                    Spacer()
                }

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            VisualPreviewChoiceCard(
                                title: "紧凑数值",
                                isSelected: !featureToggles.isMenuBarHidden && featureToggles.menuBarDisplayStyle == .compact
                            ) {
                                featureToggles.isMenuBarHidden = false
                                featureToggles.menuBarDisplayStyle = .compact
                            } preview: {
                                MiniMenuBarGraphic(mode: .compact)
                            }

                            VisualPreviewChoiceCard(
                                title: "完整标签",
                                isSelected: !featureToggles.isMenuBarHidden && featureToggles.menuBarDisplayStyle == .descriptive
                            ) {
                                featureToggles.isMenuBarHidden = false
                                featureToggles.menuBarDisplayStyle = .descriptive
                            } preview: {
                                MiniMenuBarGraphic(mode: .descriptive)
                            }

                            VisualPreviewChoiceCard(
                                title: "仅显示图标",
                                isSelected: !featureToggles.isMenuBarHidden && featureToggles.menuBarDisplayStyle == .iconOnly
                            ) {
                                featureToggles.isMenuBarHidden = false
                                featureToggles.menuBarDisplayStyle = .iconOnly
                                featureToggles.showIconInMenuBar = true
                            } preview: {
                                MiniMenuBarGraphic(mode: .iconOnly)
                            }

                            VisualPreviewChoiceCard(
                                title: "隐藏菜单栏",
                                isSelected: featureToggles.isMenuBarHidden
                            ) {
                                featureToggles.isMenuBarHidden = true
                            } preview: {
                                MiniMenuBarGraphic(mode: .hidden)
                            }
                        }

                        if !featureToggles.isMenuBarHidden
                            && featureToggles.menuBarDisplayStyle != .iconOnly
                            && !featureToggles.hasVisibleMenuBarMetrics {
                            SettingsFootnoteRow(
                                text: "当前尚未勾选任何常驻指标，顶部仅展示图标；在下方勾选任意硬件项即可实时显示数值。"
                            )
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("菜单栏常驻指标组合")

                SettingsGroupCard {
                    let metricTiles: [(title: String, sample: String, symbol: String, keyPath: ReferenceWritableKeyPath<FeatureToggles, Bool>)] = [
                        ("CPU 占用", "14%", "cpu", \.showCPUInMenuBar),
                        ("芯片温度", "46°C", "thermometer.medium", \.showTemperatureInMenuBar),
                        ("内存占用", "M:58%", "memorychip", \.showMemoryInMenuBar),
                        ("内存压力", "正常", "gauge.with.dots.needle.33percent", \.showMemoryPressureInMenuBar),
                        ("GPU 占用", "G:24%", "cube.transparent", \.showGPUInMenuBar)
                    ]

                    HStack(spacing: 8) {
                        activeMenuBarIconToggleTile

                        ForEach(metricTiles, id: \.title) { tile in
                            StatusTrioContentChoiceTile(
                                title: tile.title,
                                sample: tile.sample,
                                symbolName: tile.symbol,
                                isOn: metricBinding(tile.keyPath)
                            )
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("系统启动与快捷跳转")

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsControlRow(
                            symbolName: "power",
                            title: "开机自动启动",
                            subtitle: "登录 macOS 后在后台静默运行，随时待命"
                        ) {
                            SettingsSwitch(
                                isOn: Binding(
                                    get: { launchAtLoginManager.isEnabled },
                                    set: { launchAtLoginManager.setLaunchAtLogin($0) }
                                )
                            )
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "sparkles",
                            title: "菜单栏图标工坊",
                            subtitle: "当前佩戴：\(featureToggles.activeMenuBarIconDisplayTitle) · 支持 40 款图鉴、3 套自绘包与自定义导入"
                        ) {
                            SettingsActionButton(title: "进入工坊", symbolName: "chevron.right") {
                                router.selectedTab = .iconWorkshop
                            }
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "drop.halffull",
                            title: "Dock 预览视觉风格",
                            subtitle: "当前：\(featureToggles.dockPreviewStyleDisplayTitle)"
                        ) {
                            SettingsActionButton(title: "前往配置", symbolName: "chevron.right") {
                                router.selectedTab = .dockPreview
                            }
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: permissionsManager.allPermissionsGranted
                                ? "checkmark.shield"
                                : "exclamationmark.shield",
                            iconColor: permissionsManager.allPermissionsGranted
                                ? .secondary
                                : DesignTokens.SemanticColor.warning,
                            title: "系统隐私权限 (\(permissionsManager.grantedCount)/3)",
                            subtitle: permissionsManager.allPermissionsGranted
                                ? "辅助功能、输入监控与屏幕录制均已就绪"
                                : "部分功能需要系统授权以完整运行"
                        ) {
                            SettingsActionButton(
                                title: permissionsManager.allPermissionsGranted ? "查看详情" : "前往授权",
                                symbolName: "chevron.right",
                                isProminent: !permissionsManager.allPermissionsGranted
                            ) {
                                router.selectedTab = .permissionsAndAbout
                            }
                        }
                    }
                }
            }
        }
    }

    private var activeMenuBarIconToggleTile: some View {
        let isOn = featureToggles.showIconInMenuBar || !featureToggles.hasVisibleMenuBarMetrics
        let glyph = StatusItemController.makeActiveMenuBarGlyph(
            toggles: featureToggles,
            isDarkBar: colorScheme == .dark
        )

        return Button {
            let nextValue = !isOn
            if !nextValue && !featureToggles.hasVisibleMenuBarMetrics {
                featureToggles.showIconInMenuBar = true
            } else {
                featureToggles.showIconInMenuBar = nextValue
            }
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isOn))
                        .frame(height: 46)

                    VStack(spacing: 3) {
                        if glyph.isTemplate {
                            Image(nsImage: glyph)
                                .resizable()
                                .renderingMode(.template)
                                .interpolation(.high)
                                .frame(width: 15, height: 15)
                                .foregroundStyle(isOn ? Color.accentColor : .secondary)
                        } else {
                            Image(nsImage: glyph)
                                .resizable()
                                .renderingMode(.original)
                                .interpolation(.high)
                                .frame(width: 15, height: 15)
                                .opacity(isOn ? 1.0 : 0.45)
                        }

                        Text(featureToggles.activeMenuBarIconDisplayTitle)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(isOn ? .primary : .tertiary)
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(
                            SettingsPalette.tileBorder(for: colorScheme, isSelected: isOn),
                            lineWidth: isOn ? 1.6 : 0.75
                        )
                )

                Text("菜单栏图标")
                    .font(.system(size: 11, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func metricBinding(_ keyPath: ReferenceWritableKeyPath<FeatureToggles, Bool>) -> Binding<Bool> {
        Binding(
            get: {
                featureToggles.menuBarDisplayStyle != .iconOnly && featureToggles[keyPath: keyPath]
            },
            set: { newValue in
                if featureToggles.menuBarDisplayStyle == .iconOnly {
                    featureToggles.menuBarDisplayStyle = .compact
                }
                featureToggles[keyPath: keyPath] = newValue
            }
        )
    }

    // MARK: - Live Menu Bar Readout Preview

    private var liveMenuBarPreviewHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "apple.logo")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("Finder")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                Spacer()

                HStack(spacing: 12) {
                    liveAlmostMenuBarReadoutPreview

                    Image(systemName: "switch.2")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text("9:41")
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(SettingsPalette.cardFill(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(SettingsPalette.cardBorder(for: colorScheme), lineWidth: 0.75)
            )

            Text("顶部菜单栏实时预览 · 当前图标：\(featureToggles.activeMenuBarIconDisplayTitle)")
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)
        }
    }

    @ViewBuilder
    private var liveAlmostMenuBarReadoutPreview: some View {
        let sample = SystemMonitorService.shared.snapshot.toMenuBarSnapshot()
        let formatted = StatusItemController.formattedMenuBarTitle(snapshot: sample, toggles: featureToggles)

        if featureToggles.isMenuBarHidden {
            HStack(spacing: 5) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 10.5, weight: .medium))
                Text("已隐藏 (⌥⌘A 唤回)")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(DesignTokens.SemanticColor.warning)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(DesignTokens.SemanticColor.warning.opacity(0.14))
            )
        } else {
            HStack(spacing: 5) {
                if featureToggles.showIconInMenuBar || formatted.isEmpty {
                    let glyphImage = StatusItemController.makeActiveMenuBarGlyph(
                        toggles: featureToggles,
                        isDarkBar: colorScheme == .dark
                    )
                    if glyphImage.isTemplate {
                        Image(nsImage: glyphImage)
                            .resizable()
                            .renderingMode(.template)
                            .frame(width: 15, height: 15)
                            .foregroundStyle(.primary)
                    } else {
                        Image(nsImage: glyphImage)
                            .resizable()
                            .renderingMode(.original)
                            .frame(width: 15, height: 15)
                    }
                }

                if !formatted.isEmpty {
                    Text(formatted)
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.45), lineWidth: 0.85)
            )
        }
    }
}
