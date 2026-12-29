import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: - Tab 3: 截图与标注 (Screenshot & Annotation Tab)

    var screenshotSettingsTab: some View {
        let toolGridColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

        return VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SettingsSectionTitle("模块开关")
                    Spacer()
                    Text("已累计截图 \(featureToggles.screenshotCount) 次")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                SettingsGroupCard {
                    SettingsControlRow(
                        symbolName: "camera.viewfinder",
                        title: "启用截图与标注模块",
                        subtitle: "开启全局快捷键与菜单栏捕获入口；关闭时立即注销热键"
                    ) {
                        SettingsSwitch(
                            isOn: Binding(
                                get: { featureToggles.isScreenshotEnabled },
                                set: { switchboard.setScreenshotEnabled($0) }
                            )
                        )
                    }
                }
            }

            screenshotShortcutsCard

            VStack(alignment: .leading, spacing: 8) {
                SettingsSectionTitle("捕获后处理与交互偏好")

                SettingsGroupCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SettingsRowHeader(
                            title: "截图完成后的默认动作",
                            subtitle: featureToggles.screenshotAfterCaptureAction.subtitle
                        )

                        let postCaptureOptions: [(action: ScreenshotAfterCaptureAction, title: String, symbol: String, gTitle: String, gDesc: String)] = [
                            (.quickPreviewAndCopy, "快览浮窗 + 自动复制", "pip.enter", "右下角快览卡", "编辑 / 贴图 / 保存"),
                            (.openEditorDirectly, "直接打开标注编辑器", "pencil.and.outline", "直达标注工作台", "画框 / 箭头 / 马赛克"),
                            (.copyOnly, "仅复制到剪贴板", "doc.on.doc", "静默极速复制", "无弹窗直写剪贴板")
                        ]

                        HStack(spacing: 10) {
                            ForEach(postCaptureOptions, id: \.action.id) { opt in
                                let selected = featureToggles.screenshotAfterCaptureAction == opt.action
                                VisualPreviewChoiceCard(
                                    title: opt.title,
                                    isSelected: selected,
                                    usesAdaptiveTileSurface: true
                                ) {
                                    featureToggles.screenshotAfterCaptureAction = opt.action
                                } preview: {
                                    miniPostActionGraphic(symbol: opt.symbol, title: opt.gTitle, desc: opt.gDesc, isSelected: selected)
                                }
                            }
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "doc.on.clipboard",
                            title: "自动写入剪贴板",
                            subtitle: "框选完成或标注确认后直接按 ⌘V 粘贴"
                        ) {
                            SettingsSwitch(isOn: $featureToggles.screenshotAutoCopyToClipboard)
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "loupe",
                            title: "框选时显示十字像素放大镜",
                            subtitle: "在光标旁实时显示像素网格与选区坐标"
                        ) {
                            SettingsSwitch(isOn: $featureToggles.screenshotShowMagnifierLoupe)
                        }

                        SettingsDivider()

                        SettingsControlRow(
                            symbolName: "photo.artframe",
                            title: "标注默认开启美化渐变衬底",
                            subtitle: "自动为截图添加渐变边距、连续圆角与柔和阴影"
                        ) {
                            SettingsSwitch(isOn: $featureToggles.screenshotIncludeBackdropByDefault)
                        }

                        if featureToggles.screenshotIncludeBackdropByDefault {
                            HStack(spacing: 8) {
                                ForEach(ScreenshotBackdropStyle.allCases) { style in
                                    let isSelected = (featureToggles.screenshotDefaultBackdrop == style)
                                    VisualPreviewChoiceCard(
                                        title: style.title,
                                        isSelected: isSelected
                                    ) {
                                        featureToggles.screenshotDefaultBackdrop = style
                                    } preview: {
                                        ZStack {
                                            if style != .none {
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(style.swiftUIGradient)
                                                    .padding(5)
                                            }
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .fill(Color.white.opacity(0.24))
                                                .frame(width: 44, height: 26)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                        .strokeBorder(Color.white.opacity(0.55), lineWidth: 0.8)
                                                )
                                        }
                                    }
                                }
                            }
                        }

                        SettingsDivider()

                        ShutterSoundSectionView(featureToggles: featureToggles)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 4) {
                    SettingsSectionTitle("标注工作台数字快捷键（1~9 / 0）")
                    SettingsInfoPopoverButton(
                        title: "工作台常用快捷键",
                        message: "同时支持桌面置顶贴图 (Pin)、⌘Z 撤销、⌘S 保存及 Return 一键复制关闭。"
                    )
                    Spacer()
                }

                SettingsGroupCard {
                    LazyVGrid(columns: toolGridColumns, spacing: 6) {
                        ForEach(ScreenshotAnnotationTool.allCases) { tool in
                            let displaySymbol = (tool == .text) ? "text.cursor" : tool.symbolName
                            HStack(spacing: 4) {
                                Image(systemName: displaySymbol)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 13)

                                Text(tool.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)

                                Spacer(minLength: 2)

                                Text(tool.shortcutKey)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Color.primary.opacity(0.07))
                                    )
                            }
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 6)
                            .settingsTile(scheme: colorScheme, cornerRadius: 8)
                        }
                    }
                }
            }
        }
    }

    private func miniPostActionGraphic(
        symbol: String,
        title: String,
        desc: String,
        isSelected: Bool
    ) -> some View {
        VStack(spacing: 2.5) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            Text(desc)
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
    }

    private var screenshotShortcutsCard: some View {
        let presets = CustomKeyboardShortcut.popularInteractivePresets
        let captureModes = ScreenshotCaptureMode.allCases

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 4) {
                    SettingsSectionTitle("全局快捷键录制")
                    SettingsInfoPopoverButton(
                        title: "快捷键录制说明",
                        message: "点击任意键帽后直接按下组合键完成录制；录制中按 ESC 取消，按 Delete 禁用该项快捷键。"
                    )
                }
                Spacer()
                Button {
                    featureToggles.resetScreenshotShortcutsToDefaults()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10, weight: .semibold))
                        Text("恢复默认")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 7) {
                        Text("区域截图预设")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        ForEach(presets) { preset in
                            let current = featureToggles.screenshotInteractiveShortcut
                            let isCurrentPreset = (
                                current.keyCode == preset.shortcut.keyCode &&
                                current.carbonModifiers == preset.shortcut.carbonModifiers &&
                                current.isEnabled
                            )
                            Button {
                                featureToggles.screenshotInteractiveShortcut = preset.shortcut
                            } label: {
                                Text(preset.title)
                                    .font(.system(size: 11, weight: isCurrentPreset ? .semibold : .medium, design: .monospaced))
                                    .foregroundStyle(isCurrentPreset ? Color.white : Color.primary)
                                    .padding(.horizontal, 8.5)
                                    .padding(.vertical, 4)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .fill(isCurrentPreset ? Color.accentColor : SettingsPalette.tileFill(for: colorScheme))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                            .strokeBorder(
                                                isCurrentPreset ? Color.accentColor : SettingsPalette.tileBorder(for: colorScheme),
                                                lineWidth: isCurrentPreset ? 1.2 : 0.75
                                            )
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer(minLength: 0)
                    }

                    SettingsDivider()

                    ForEach(captureModes) { mode in
                        ScreenshotShortcutRecorderRow(
                            mode: mode,
                            shortcut: Binding(
                                get: { featureToggles.shortcut(for: mode) },
                                set: { featureToggles.setShortcut($0, for: mode) }
                            ),
                            defaultShortcut: FeatureToggles.defaultShortcut(for: mode)
                        )

                        if mode != .clipboard {
                            SettingsDivider()
                        }
                    }
                }
            }
        }
    }
}

struct ScreenshotShortcutRecorderRow: View {
    let mode: ScreenshotCaptureMode
    @Binding var shortcut: CustomKeyboardShortcut
    let defaultShortcut: CustomKeyboardShortcut

    @Environment(\.colorScheme) private var colorScheme
    @State private var isRecording: Bool = false
    @State private var invalidKeyAttemptWarning: Bool = false
    @State private var eventMonitor: Any?

    private var modeSubtitle: String {
        switch mode {
        case .interactive:
            return "框选任意区域，或单击高亮窗口一键截取"
        case .fullScreen:
            return "瞬时截取鼠标所在屏幕全屏画面"
        case .delayed3s:
            return "倒计时 3 秒冻结画面，适合抓拍悬停菜单"
        case .clipboard:
            return "读取剪贴板图片并直接打开标注工作台"
        }
    }

    var body: some View {
        let isModified = (shortcut != defaultShortcut)

        HStack(spacing: 10) {
            SettingsRowGlyph(symbolName: mode.symbolName)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(mode.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(shortcut.isEnabled ? .primary : .secondary)
                        .lineLimit(1)

                    if !shortcut.isEnabled {
                        Text("已禁用")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }
                }

                Text(
                    invalidKeyAttemptWarning
                        ? "请按含 ⌘/⌥/⌃/⇧ 的组合键或 F1~F19（ESC 取消）"
                        : modeSubtitle
                )
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(
                    invalidKeyAttemptWarning
                        ? DesignTokens.SemanticColor.warning
                        : .secondary
                )
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            // Fixed-width reset slot ensures all 4 keycap boxes lock into a ruler-straight column
            Button {
                stopRecording()
                shortcut = defaultShortcut
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(SettingsPalette.tileFill(for: colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(SettingsPalette.tileBorder(for: colorScheme), lineWidth: 0.7)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isModified ? 1.0 : 0.0)
            .allowsHitTesting(isModified)
            .help("恢复此项默认快捷键 (\(defaultShortcut.displayString))")

            Button {
                if isRecording {
                    stopRecording()
                } else {
                    startRecording()
                }
            } label: {
                HStack(spacing: 5) {
                    if isRecording {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                    }

                    Text(
                        isRecording
                            ? "按下快捷键… (ESC)"
                            : (shortcut.isEnabled ? shortcut.displayString : "未启用")
                    )
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(
                        isRecording
                            ? Color.accentColor
                            : (shortcut.isEnabled ? Color.primary : Color.secondary)
                    )
                    .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .frame(width: 132, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(SettingsPalette.keycapFill(for: colorScheme, isActive: isRecording))
                        .shadow(
                            color: colorScheme == .light ? Color.black.opacity(0.07) : Color.black.opacity(0.28),
                            radius: 0.6,
                            x: 0,
                            y: 1
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            SettingsPalette.keycapBorder(for: colorScheme, isActive: isRecording),
                            lineWidth: isRecording ? 1.5 : 0.75
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle(pressedScale: 0.965))
            .help(isRecording ? "按下新快捷键完成录制，或按 ESC 取消" : "点击录制新的自定义快捷键")

            Toggle(
                "",
                isOn: Binding(
                    get: { shortcut.isEnabled },
                    set: { newValue in
                        stopRecording()
                        var updated = shortcut
                        updated.isEnabled = newValue
                        shortcut = updated
                    }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(.accentColor)
            .controlSize(.small)
            .help(shortcut.isEnabled ? "启用该全局快捷键" : "禁用该全局快捷键")
        }
        .onDisappear {
            stopRecording()
        }
    }

    private func startRecording() {
        stopRecording()
        invalidKeyAttemptWarning = false
        isRecording = true
        ScreenshotController.shared.isRecordingShortcut = true

        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if Int(event.keyCode) == 53 {
                stopRecording()
                return nil
            }

            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if flags.isEmpty && (Int(event.keyCode) == 51 || Int(event.keyCode) == 117) {
                var disabled = shortcut
                disabled.isEnabled = false
                shortcut = disabled
                stopRecording()
                return nil
            }

            if let recorded = CustomKeyboardShortcut.from(recordingEvent: event) {
                shortcut = recorded
                stopRecording()
                return nil
            } else {
                invalidKeyAttemptWarning = true
                NSSound.beep()
                return nil
            }
        }
    }

    private func stopRecording() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
        if isRecording {
            isRecording = false
            invalidKeyAttemptWarning = false
            ScreenshotController.shared.isRecordingShortcut = false
        }
    }
}

// MARK: - Restrained Authentic Camera Shutter Sound Picker (2-Line Cards, Hover/Selected Audition Only)

private struct ShutterSoundSectionView: View {
    @ObservedObject var featureToggles: FeatureToggles
    @State private var importError: String? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsControlRow(
                symbolName: featureToggles.screenshotPlayShutterSound ? "speaker.wave.2" : "speaker.slash",
                title: "经典名机快门音",
                subtitle: featureToggles.screenshotPlayShutterSound
                    ? "当前音色：\(featureToggles.activeShutterSoundDisplayTitle) · 真实名机实录，悬停或选中即可试听"
                    : "已静音关闭，截图完成时不播放快门声"
            ) {
                SettingsSwitch(isOn: $featureToggles.screenshotPlayShutterSound)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(ScreenshotSoundEffect.builtInGridEffects) { sound in
                    shutterCard(for: sound)
                }
            }

            shutterCard(for: .custom)

            if let importError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DesignTokens.SemanticColor.warning)
                    Text(importError)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(DesignTokens.SemanticColor.warning)
                }
            }
        }
    }

    private func shutterCard(for sound: ScreenshotSoundEffect) -> some View {
        let isSelected = featureToggles.screenshotPlayShutterSound
            && featureToggles.screenshotSoundEffect == sound
        let hasCustomImported = (sound == .custom) && CustomShutterSoundStore.urlForCustomSound(
            fileName: featureToggles.customShutterSoundFileName
        ) != nil

        let cardTitle: String = {
            if sound == .custom, hasCustomImported, let name = featureToggles.customShutterSoundDisplayName, !name.isEmpty {
                return name
            }
            return sound.title
        }()

        let cardSubtitle: String = {
            if sound == .custom, hasCustomImported {
                return "已导入自定义快门音效（.wav / .m4a）"
            }
            return sound.subtitle
        }()

        return ShutterSoundChoiceCard(
            title: cardTitle,
            subtitle: cardSubtitle,
            isSelected: isSelected,
            isCustomImportCard: sound == .custom,
            hasCustomImported: hasCustomImported,
            onSelect: {
                if sound == .custom && !hasCustomImported {
                    presentCustomSoundOpenPanel()
                } else {
                    importError = nil
                    featureToggles.screenshotSoundEffect = sound
                    featureToggles.screenshotPlayShutterSound = true
                    ShutterSoundEngine.shared.play(toggles: featureToggles)
                }
            },
            onAudition: {
                if sound == .custom && !hasCustomImported {
                    presentCustomSoundOpenPanel()
                } else {
                    ShutterSoundEngine.shared.play(
                        effect: sound,
                        customFileName: featureToggles.customShutterSoundFileName
                    )
                }
            },
            onImportCustom: sound == .custom ? {
                presentCustomSoundOpenPanel()
            } : nil
        )
    }

    private func presentCustomSoundOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "导入自定义快门音效（.wav / .m4a）"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.wav, .mpeg4Audio]

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let imported = try CustomShutterSoundStore.importSound(from: url)
                importError = nil
                featureToggles.selectCustomShutterSound(
                    fileName: imported.fileName,
                    displayName: imported.displayName
                )
                ShutterSoundEngine.shared.play(
                    effect: .custom,
                    customFileName: imported.fileName
                )
            } catch {
                importError = error.localizedDescription
            }
        }
    }
}

private struct ShutterSoundChoiceCard: View {
    let title: String
    let subtitle: String
    let isSelected: Bool
    let isCustomImportCard: Bool
    let hasCustomImported: Bool
    let onSelect: () -> Void
    let onAudition: () -> Void
    let onImportCustom: (() -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered: Bool = false

    var body: some View {
        let showTrailingAction = isSelected || isHovered

        Button(action: onSelect) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showTrailingAction {
                    HStack(spacing: 4) {
                        if let onImportCustom, isCustomImportCard && hasCustomImported {
                            Button(action: onImportCustom) {
                                Image(systemName: "folder")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                                    .background(
                                        Circle().fill(Color.primary.opacity(0.07))
                                    )
                                    .contentShape(Circle())
                            }
                            .buttonStyle(TactilePressButtonStyle(pressedScale: 0.92))
                            .help("更换本地 .wav / .m4a 快门文件")
                        }

                        Button(action: onAudition) {
                            Image(
                                systemName: (isCustomImportCard && !hasCustomImported)
                                    ? "square.and.arrow.down"
                                    : (isSelected ? "speaker.wave.2.fill" : "play.fill")
                            )
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                            .frame(width: 24, height: 24)
                            .background(
                                Circle().fill(
                                    isSelected
                                        ? Color.accentColor.opacity(colorScheme == .dark ? 0.20 : 0.12)
                                        : Color.primary.opacity(0.07)
                                )
                            )
                            .contentShape(Circle())
                        }
                        .buttonStyle(TactilePressButtonStyle(pressedScale: 0.92))
                        .help(isCustomImportCard && !hasCustomImported ? "导入本地 .wav / .m4a 音效" : "试听「\(title)」")
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isSelected))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        SettingsPalette.tileBorder(for: colorScheme, isSelected: isSelected),
                        lineWidth: isSelected ? 1.5 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(TactilePressButtonStyle(pressedScale: 0.975))
        .onHover { hovering in
            if reduceMotion {
                isHovered = hovering
            } else {
                withAnimation(.easeOut(duration: 0.14)) {
                    isHovered = hovering
                }
            }
        }
    }
}
