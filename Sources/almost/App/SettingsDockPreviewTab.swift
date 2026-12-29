import AppKit
import SwiftUI

extension SettingsView {
    // MARK: - Tab 2: Dock 预览 (Dock Window Preview & Fluid Light Style Workshop)

    var dockPreviewSettingsTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("基础开关与触发方式")

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsControlRow(
                            symbolName: "dock.rectangle",
                            title: "启用 Dock 窗口预览",
                            subtitle: "悬停 Dock 图标展示高清窗口缩略图与快捷控制"
                        ) {
                            SettingsSwitch(
                                isOn: Binding(
                                    get: { featureToggles.isDockPreviewEnabled },
                                    set: { switchboard.setDockPreviewEnabled($0) }
                                )
                            )
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "cursorarrow.motionlines",
                            title: "悬停 Dock 图标自动弹出",
                            subtitle: "关闭后仅通过全局快捷键 ⌥⌘D 或菜单栏呼出总览"
                        ) {
                            SettingsSwitch(
                                isOn: Binding(
                                    get: { featureToggles.isDockHoverTriggerEnabled },
                                    set: { switchboard.setDockHoverTriggerEnabled($0) }
                                )
                            )
                            .disabled(!featureToggles.isDockPreviewEnabled)
                        }

                        SettingsDivider()

                        SettingsSliderRow(
                            symbolName: "timer",
                            title: "悬停触发延迟",
                            subtitle: "鼠标停留在图标上的等待时长（0.10–0.60 秒）",
                            value: $featureToggles.dockPreviewHoverDelay,
                            range: 0.10...0.60,
                            step: 0.02,
                            formattedValue: String(format: "%.2f s", featureToggles.dockPreviewHoverDelay),
                            isDisabled: !featureToggles.isDockPreviewEnabled || !featureToggles.isDockHoverTriggerEnabled
                        )

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "macwindow.on.rectangle",
                            title: "全局多窗口总览",
                            subtitle: "汇总展示当前所有运行中应用的打开窗口"
                        ) {
                            HStack(spacing: 8) {
                                KeycapBadgeView(text: "⌥⌘D")
                                SettingsActionButton(
                                    title: "打开总览",
                                    symbolName: "macwindow.on.rectangle"
                                ) {
                                    DockPreviewController.shared.showAllAppsOverview()
                                }
                                .disabled(!featureToggles.isDockPreviewEnabled)
                            }
                        }
                    }
                }
            }

            dockPreviewStyleWorkshopSection
        }
    }

    private var dockPreviewStyleWorkshopSection: some View {
        let allThemes = LiquidGlassFlowTheme.allCases
        let isFlowOn = featureToggles.isDockFlowEffectEnabled
        let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SettingsSectionTitle("视觉风格与流光特效")
                Spacer()
                Text("当前：\(featureToggles.dockPreviewStyleDisplayTitle)")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    dockPreviewLiveStyleMockup

                    let isPureSelected = !isFlowOn
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                            featureToggles.selectPureDockLiquidGlass()
                        }
                    } label: {
                        HStack(spacing: 10) {
                            SettingsRowGlyph(
                                symbolName: "drop",
                                tint: isPureSelected ? Color.accentColor : .secondary
                            )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("纯正 Apple Liquid Glass（原生无色水滴折射）")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.primary)

                                Text("关闭彩色追光环，仅保留 macOS 26 原生无色透镜折射与微晶高光边缘")
                                    .font(.system(size: 11, weight: .regular))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            Image(systemName: isPureSelected ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(isPureSelected ? Color.accentColor : Color.secondary.opacity(0.45))
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isPureSelected))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    SettingsPalette.tileBorder(for: colorScheme, isSelected: isPureSelected),
                                    lineWidth: isPureSelected ? 1.6 : 0.75
                                )
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(columns: columns, spacing: 9) {
                        ForEach(allThemes) { item in
                            let isSelected = isFlowOn && (featureToggles.liquidGlassFlowTheme == item)
                            Button {
                                withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) {
                                    featureToggles.selectDockFlowTheme(item)
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [item.primaryAccent, item.secondaryAccent],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                            .frame(width: 9, height: 9)

                                        Text(item.shortTitle)
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)

                                        Spacer(minLength: 0)

                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 11.5, weight: .semibold))
                                                .foregroundStyle(Color.accentColor)
                                        }
                                    }

                                    Text(item.subtitle)
                                        .font(.system(size: 10, weight: .regular))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .frame(height: 26, alignment: .topLeading)

                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [item.primaryAccent, item.secondaryAccent],
                                                startPoint: .leading,
                                                endPoint: .trailing
                                            )
                                        )
                                        .frame(height: 3)
                                        .opacity(isSelected ? 1.0 : 0.60)
                                }
                                .padding(9.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isSelected))
                                )
                                .almostFlowCard(
                                    theme: item,
                                    speed: featureToggles.flowAnimationSpeed,
                                    cornerRadius: 9,
                                    reverseRotation: item.isSecondBatchNew,
                                    isHero: isSelected,
                                    lineWidth: isSelected ? 1.7 : 0.85,
                                    isEnabled: router.isWindowVisible
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("点击在 Dock 预览窗口启用「\(item.title)」— \(item.subtitle)")
                        }
                    }

                    SettingsDivider()

                    HStack(spacing: 12) {
                        SettingsRowGlyph(symbolName: "gauge.with.dots.needle.67percent")
                        Text("流光追光速率")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isFlowOn ? .primary : .secondary)

                        Spacer()

                        Slider(
                            value: $featureToggles.flowAnimationSpeed,
                            in: 1.2...6.0,
                            step: 0.2
                        )
                        .frame(width: 188)
                        .disabled(!isFlowOn)

                        Text(isFlowOn ? String(format: "%.1f 秒/圈", featureToggles.flowAnimationSpeed) : "纯透无流光")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 72, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var dockPreviewLiveStyleMockup: some View {
        let isFlowOn = featureToggles.isDockFlowEffectEnabled
        let isFlowAnimating = isFlowOn && router.isWindowVisible
        let theme = featureToggles.liquidGlassFlowTheme
        let speed = featureToggles.flowAnimationSpeed
        let previewPanelShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return VStack(spacing: 10) {
            // Dedicated stage header bar prevents overlap with the mini-windows below
            HStack {
                Text(isFlowOn ? "实时预览 · \(theme.shortTitle)" : "实时预览 · 纯正 Apple Liquid Glass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))

                Spacer()

                Button {
                    if !featureToggles.isDockPreviewEnabled {
                        switchboard.setDockPreviewEnabled(true)
                    }
                    DockPreviewController.shared.showAllAppsOverview()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "macwindow.on.rectangle")
                            .font(.system(size: 10, weight: .medium))
                        Text("实机弹出预览")
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("立即弹出真实 Dock 窗口总览面板查看当前风格效果 (⌥⌘D)")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    miniDockWindowCardMockup(
                        title: "almost — Workspace",
                        resolution: "1440 × 900",
                        isHighlighted: true,
                        flowTheme: isFlowOn ? theme : nil,
                        flowSpeed: speed,
                        isAnimating: isFlowAnimating
                    )

                    miniDockWindowCardMockup(
                        title: "Safari — Developer",
                        resolution: "1680 × 1050",
                        isHighlighted: false,
                        flowTheme: isFlowOn ? theme : nil,
                        flowSpeed: speed,
                        isAnimating: isFlowAnimating
                    )
                }
                .padding(9)
                .background(
                    ZStack {
                        previewPanelShape
                            .fill(Color.white.opacity(0.05))
                        LiquidGlassFlowBackdropView(
                            theme: theme,
                            speed: speed,
                            intensity: isFlowAnimating ? 0.78 : 0.0
                        )
                    }
                )
                .almostFlowCard(
                    theme: theme,
                    speed: speed,
                    cornerRadius: 14,
                    reverseRotation: theme.isSecondBatchNew,
                    isHero: true,
                    lineWidth: isFlowOn ? 1.55 : 0.75,
                    isEnabled: isFlowAnimating
                )
                .clipShape(previewPanelShape)
                .shadow(color: .black.opacity(0.32), radius: 8, y: 3)

                HStack(spacing: 10) {
                    ForEach(["finder", "safari.fill", "sparkles", "terminal.fill"], id: \.self) { sym in
                        ZStack {
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .fill(sym == "sparkles" ? Color.accentColor.opacity(0.34) : Color.white.opacity(0.10))
                                .frame(width: 22, height: 22)
                            Image(systemName: sym)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.90))
                        }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 4.5)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
                )
            }
            .padding(.bottom, 11)
        }
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.09, green: 0.10, blue: 0.14),
                            Color(red: 0.12, green: 0.12, blue: 0.17),
                            Color(red: 0.08, green: 0.10, blue: 0.14)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(SettingsPalette.tileBorder(for: colorScheme), lineWidth: 0.75)
                .allowsHitTesting(false)
        )
        .environment(\.colorScheme, .dark)
    }

    private func miniDockWindowCardMockup(
        title: String,
        resolution: String,
        isHighlighted: Bool,
        flowTheme: LiquidGlassFlowTheme?,
        flowSpeed: Double,
        isAnimating: Bool
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 3.5) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 6.5, height: 6.5)
                    Circle().fill(Color(red: 1.0, green: 0.74, blue: 0.18)).frame(width: 6.5, height: 6.5)
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 6.5, height: 6.5)
                }
            }

            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.black.opacity(0.32))
                    .frame(height: 48)
                    .overlay(
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.white.opacity(0.10))
                                .frame(width: 26, height: 34)
                            VStack(alignment: .leading, spacing: 4) {
                                Capsule().fill(Color.white.opacity(0.18)).frame(width: 66, height: 4)
                                Capsule().fill(Color.white.opacity(0.11)).frame(width: 48, height: 4)
                                Capsule().fill(Color.white.opacity(0.11)).frame(width: 56, height: 4)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                    )

                Text(resolution)
                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.78))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.black.opacity(0.50)))
                    .padding(4)
            }
        }
        .padding(7)
        .frame(width: 176)
        .background(
            shape.fill(
                flowTheme != nil
                    ? (isHighlighted ? flowTheme!.primaryAccent.opacity(0.13) : Color.white.opacity(0.03))
                    : Color.white.opacity(isHighlighted ? 0.08 : 0.03)
            )
        )
        .almostFlowCard(
            theme: flowTheme ?? .geminiPrism,
            speed: flowSpeed,
            cornerRadius: 9,
            reverseRotation: !(flowTheme?.isSecondBatchNew ?? false),
            isHero: isHighlighted,
            lineWidth: isHighlighted ? 1.3 : 0.75,
            isEnabled: flowTheme != nil && isAnimating
        )
    }
}
