import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension SettingsView {
    // MARK: - Dedicated Tab: 图标工坊 (Studio Vector Packs + Custom Emoji/PNG/SVG + 40-Icon Achievement Catalog)

    var iconWorkshopSettingsTab: some View {
        VStack(alignment: .leading, spacing: 18) {
            activeIconDualBarPreviewCard
            customIconImporterSection
            studioVectorPacksSection
            classicAchievementGallerySection
        }
        .onAppear {
            featureToggles.markAllUnlockedIconsAsRead()
        }
    }

    // MARK: - 1. Active Icon & Dual Dark/Light 18×18 Menu Bar Live Preview Strip

    private var activeIconDualBarPreviewCard: some View {
        let darkGlyph = StatusItemController.makeActiveMenuBarGlyph(toggles: featureToggles, isDarkBar: true)
        let lightGlyph = StatusItemController.makeActiveMenuBarGlyph(toggles: featureToggles, isDarkBar: false)
        let heroGlyph = StatusItemController.makeActiveMenuBarGlyph(
            toggles: featureToggles,
            isDarkBar: colorScheme == .dark
        )

        return SettingsGroupCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: true))
                            .frame(width: 42, height: 42)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 0.9)
                            )

                        renderedIconImage(heroGlyph, size: 22, tint: .primary)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(featureToggles.activeMenuBarIconDisplayTitle)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)

                            Text(featureToggles.activeMenuBarIconSourceTag)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule().fill(Color.primary.opacity(0.07))
                                )
                        }

                        Text("深浅双色顶栏 18×18 实时预览，点击下方即可切换")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    if featureToggles.customMenuBarIconSource.isCustomActive {
                        SettingsActionButton(title: "切回经典图鉴", symbolName: "arrow.uturn.backward") {
                            featureToggles.clearCustomMenuBarIcon()
                        }
                    }
                }

                // Dual Dark Bar / Light Bar 18×18 Live Preview Strip
                HStack(spacing: 10) {
                    dualMenuBarPreviewTile(
                        label: "深色顶栏",
                        glyph: darkGlyph,
                        isDarkBar: true
                    )

                    dualMenuBarPreviewTile(
                        label: "浅色顶栏",
                        glyph: lightGlyph,
                        isDarkBar: false
                    )
                }
            }
        }
    }

    private func dualMenuBarPreviewTile(
        label: String,
        glyph: NSImage,
        isDarkBar: Bool
    ) -> some View {
        let barBg = isDarkBar
            ? Color(red: 0.11, green: 0.12, blue: 0.15)
            : Color(red: 0.93, green: 0.94, blue: 0.96)
        let inkColor: Color = isDarkBar ? .white.opacity(0.92) : .black.opacity(0.86)
        let subColor: Color = isDarkBar ? .white.opacity(0.55) : .black.opacity(0.50)

        return HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(subColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                renderedIconImage(glyph, size: 16, tint: inkColor)

                Text("14% 58°C")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(isDarkBar ? Color.white.opacity(0.08) : Color.black.opacity(0.06))
            )

            Text("9:41")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(inkColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(barBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    isDarkBar ? Color.white.opacity(0.14) : Color.black.opacity(0.12),
                    lineWidth: 0.7
                )
        )
    }

    @ViewBuilder
    private func renderedIconImage(_ image: NSImage, size: CGFloat, tint: Color) -> some View {
        if image.isTemplate {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.template)
                .interpolation(.high)
                .frame(width: size, height: size)
                .foregroundStyle(tint)
        } else {
            Image(nsImage: image)
                .resizable()
                .renderingMode(.original)
                .interpolation(.high)
                .frame(width: size, height: size)
        }
    }

    // MARK: - 2. Custom Icon Importer (Emoji + Drag/Select PNG/SVG + Adaptive/Original Toggle)

    private var customIconImporterSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SettingsSectionTitle("自定义图标导入")
                Spacer()
                Picker("", selection: $featureToggles.customMenuBarIconTemplate) {
                    Text("黑白自适应").tag(true)
                    Text("保留原色").tag(false)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
            }

            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 12) {
                        // Left: Local PNG / SVG Drag-and-Drop + File Picker
                        VStack(spacing: 8) {
                            Image(systemName: isCustomDropTargeted ? "arrow.down.circle.fill" : "photo.badge.plus")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(isCustomDropTargeted ? Color.accentColor : .secondary)

                            Text("拖入 PNG / SVG 小图")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)

                            Text("自动居中裁为 18×18 高清顶栏图标")
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)

                            SettingsActionButton(title: "选择本地图片…", symbolName: "folder") {
                                presentCustomImageOpenPanel()
                            }
                            .padding(.top, 2)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isCustomDropTargeted))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(
                                    isCustomDropTargeted
                                        ? Color.accentColor
                                        : SettingsPalette.tileBorder(for: colorScheme),
                                    style: StrokeStyle(lineWidth: isCustomDropTargeted ? 1.5 : 0.9, dash: [4, 3])
                                )
                        )
                        .onDrop(of: [.fileURL], isTargeted: $isCustomDropTargeted) { providers in
                            handleDroppedCustomImage(providers: providers)
                        }

                        // Right: Arbitrary Emoji Quick Picker + Custom Text Input
                        VStack(alignment: .leading, spacing: 8) {
                            Text("任选 Emoji 设为菜单栏图标")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)

                            let emojiColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 6)
                            LazyVGrid(columns: emojiColumns, spacing: 5) {
                                ForEach(CustomMenuBarIconStore.curatedEmojis, id: \.self) { emoji in
                                    let isSelected: Bool = {
                                        if case .emoji(let active) = featureToggles.customMenuBarIconSource {
                                            return active == emoji
                                        }
                                        return false
                                    }()
                                    Button {
                                        customImportError = nil
                                        featureToggles.selectCustomEmojiIcon(emoji)
                                    } label: {
                                        Text(emoji)
                                            .font(.system(size: 14))
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 28)
                                            .background(
                                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                    .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isSelected))
                                            )
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                    .strokeBorder(
                                                        SettingsPalette.tileBorder(for: colorScheme, isSelected: isSelected),
                                                        lineWidth: isSelected ? 1.5 : 0.7
                                                    )
                                            )
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            HStack(spacing: 6) {
                                TextField("输入或粘贴任意 Emoji…", text: $customEmojiDraft)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))
                                    .onSubmit {
                                        applyDraftEmoji()
                                    }

                                SettingsActionButton(title: "应用", isProminent: !customEmojiDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                                        applyDraftEmoji()
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    if let customImportError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(DesignTokens.SemanticColor.warning)
                            Text(customImportError)
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(DesignTokens.SemanticColor.warning)
                        }
                    }
                }
            }
        }
    }

    private func applyDraftEmoji() {
        guard let emoji = CustomMenuBarIconStore.sanitizeEmojiInput(customEmojiDraft) else {
            customImportError = "请先输入或粘贴一个 Emoji 字符。"
            return
        }
        customImportError = nil
        featureToggles.selectCustomEmojiIcon(emoji)
        customEmojiDraft = ""
    }

    private func presentCustomImageOpenPanel() {
        let panel = NSOpenPanel()
        panel.title = "选择菜单栏图标（PNG / SVG）"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.png, .svg, .jpeg, .tiff, .pdf]

        if panel.runModal() == .OK, let url = panel.url {
            importCustomImageURL(url)
        }
    }

    private func handleDroppedCustomImage(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL? = {
                if let data = item as? Data {
                    return URL(dataRepresentation: data, relativeTo: nil)
                }
                return item as? URL
            }()
            guard let url else { return }
            DispatchQueue.main.async {
                importCustomImageURL(url)
            }
        }
        return true
    }

    private func importCustomImageURL(_ url: URL) {
        do {
            let result = try CustomMenuBarIconStore.importImage(from: url)
            customImportError = nil
            featureToggles.selectCustomImageIcon(fileName: result.fileName, displayName: result.displayName)
        } catch {
            customImportError = error.localizedDescription
        }
    }

    // MARK: - 3. Three Bespoke Self-Drawn Vector Theme Packs (18 Studio Icons, Free & Always Ready)

    private var studioVectorPacksSection: some View {
        let displayedIcons: [StudioVectorIcon] = {
            if let pack = selectedStudioPackFilter {
                return pack.icons
            }
            return StudioVectorIcon.allCases
        }()
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SettingsSectionTitle("自绘矢量主题包（3 套 · 共 \(StudioVectorIcon.allCases.count) 款）")
                Spacer()
                Text("默认全开 · 点击即戴")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.secondary)
            }

            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        iconFilterPill(
                            title: "全部 \(StudioVectorIcon.allCases.count)",
                            symbolName: "square.grid.3x3",
                            isSelected: selectedStudioPackFilter == nil
                        ) {
                            selectedStudioPackFilter = nil
                        }

                        ForEach(StudioVectorPack.allCases) { pack in
                            iconFilterPill(
                                title: "\(pack.title) \(pack.icons.count)",
                                symbolName: pack.symbolName,
                                isSelected: selectedStudioPackFilter == pack
                            ) {
                                selectedStudioPackFilter = (selectedStudioPackFilter == pack) ? nil : pack
                            }
                        }

                        Spacer(minLength: 0)
                    }

                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(displayedIcons) { studioIcon in
                            let isSelected: Bool = {
                                if case .studio(let current) = featureToggles.customMenuBarIconSource {
                                    return current == studioIcon
                                }
                                return false
                            }()
                            let previewTemplate = studioIcon.supportsDuotoneAccent
                                ? featureToggles.customMenuBarIconTemplate
                                : true
                            let glyph = StudioVectorIconRenderer.render(
                                icon: studioIcon,
                                renderAsTemplate: previewTemplate,
                                isDarkBar: colorScheme == .dark
                            )

                            Button {
                                featureToggles.selectStudioMenuBarIcon(studioIcon)
                            } label: {
                                VStack(spacing: 6) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isSelected))
                                            .frame(height: 40)

                                        renderedIconImage(
                                            glyph,
                                            size: 19,
                                            tint: isSelected ? Color.accentColor : Color.primary
                                        )
                                    }
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(
                                                SettingsPalette.tileBorder(for: colorScheme, isSelected: isSelected),
                                                lineWidth: isSelected ? 1.6 : 0.75
                                            )
                                    )

                                    Text(studioIcon.title)
                                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? .primary : .secondary)
                                        .lineLimit(1)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("\(studioIcon.pack.title) · \(studioIcon.title)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - 4. Legacy 40-Icon SF Symbols & Hardcore Achievement Gallery (100% Compatible)

    private var classicAchievementGallerySection: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 9), count: 3)
        let totalCount = MenuBarIconStyle.allCases.count
        let unlockedCount = featureToggles.unlockedIconCount
        let progressRatio = Double(unlockedCount) / Double(max(1, totalCount))

        let fastestUnlockText: String = {
            if let best = featureToggles.fastestCleanUnlockSeconds {
                return String(format: "%.2fs", best)
            }
            return "待挑战"
        }()

        let statsItems: [(symbol: String, label: String, valueText: String)] = [
            ("sparkles", "总互动", "\(featureToggles.totalInteractionCount) 次"),
            ("flame", "陪伴 / 连签", "\(featureToggles.activeDaysCount)天 · 连\(featureToggles.longestActiveStreakDays)"),
            ("questionmark.circle.dashed", "神秘彩蛋", "\(featureToggles.mysteryUnlockedCount) / \(MenuBarIconStyle.mysteryStyles.count)"),
            ("hare", "极速 6×⌘", fastestUnlockText)
        ]

        let isFiltering = (selectedIconThemeFilter != nil || selectedIconRarityFilter != nil)
        let filteredIcons: [MenuBarIconStyle] = MenuBarIconStyle.allCases.filter { style in
            let matchesTheme = selectedIconThemeFilter == nil || style.theme == selectedIconThemeFilter
            let matchesRarity = selectedIconRarityFilter == nil || style.rarity == selectedIconRarityFilter
            return matchesTheme && matchesRarity
        }

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                SettingsSectionTitle("40 款经典与成就图鉴")
                Spacer()
                Text("\(unlockedCount) / \(totalCount) 已解锁")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color.accentColor)
            }

            SettingsGroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    // Clean achievement progress bar (Scheme B skeleton, zero noisy badges)
                    VStack(alignment: .leading, spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(Color.accentColor)
                                    .frame(width: max(6, geo.size.width * min(1.0, progressRatio)))
                            }
                        }
                        .frame(height: 5)

                        HStack(spacing: 8) {
                            ForEach(statsItems, id: \.label) { stat in
                                HStack(spacing: 6) {
                                    Image(systemName: stat.symbol)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(stat.label)
                                            .font(.system(size: 10, weight: .regular))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Text(stat.valueText)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 8.5)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity)
                                .settingsTile(scheme: colorScheme, cornerRadius: 8)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 7) {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                            spacing: 6
                        ) {
                            iconFilterPill(
                                title: "全部 \(totalCount)",
                                symbolName: "square.grid.2x2",
                                isSelected: selectedIconThemeFilter == nil,
                                fillWidth: true
                            ) {
                                selectedIconThemeFilter = nil
                            }

                            ForEach(MenuBarIconTheme.allCases) { theme in
                                iconFilterPill(
                                    title: "\(theme.title) \(theme.icons.count)",
                                    symbolName: theme.symbolName,
                                    isSelected: selectedIconThemeFilter == theme,
                                    fillWidth: true
                                ) {
                                    selectedIconThemeFilter = (selectedIconThemeFilter == theme) ? nil : theme
                                }
                            }
                        }

                        HStack(spacing: 6) {
                            Text("稀有度")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.tertiary)

                            iconRarityFilterPill(title: "全部", tint: .secondary, isSelected: selectedIconRarityFilter == nil) {
                                selectedIconRarityFilter = nil
                            }

                            ForEach(MenuBarIconRarity.allCases) { rarity in
                                iconRarityFilterPill(
                                    title: rarity.title,
                                    tint: rarity.badgeColor,
                                    isSelected: selectedIconRarityFilter == rarity
                                ) {
                                    selectedIconRarityFilter = (selectedIconRarityFilter == rarity) ? nil : rarity
                                }
                            }

                            Spacer()

                            Text("悬停卡片查看解锁条件")
                                .font(.system(size: 10.5, weight: .regular))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    SettingsDivider()

                    if isFiltering {
                        if filteredIcons.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .foregroundStyle(.secondary)
                                Text("当前筛选条件下暂无图标，可重置查看全部 \(totalCount) 款图鉴。")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                SettingsActionButton(title: "重置筛选") {
                                    selectedIconThemeFilter = nil
                                    selectedIconRarityFilter = nil
                                }
                            }
                            .padding(.vertical, 6)
                        } else {
                            LazyVGrid(columns: columns, spacing: 9) {
                                ForEach(filteredIcons) { style in
                                    iconChoiceCell(for: style)
                                }
                            }
                        }
                    } else {
                        ForEach(Array(MenuBarIconTheme.allCases.enumerated()), id: \.element.id) { index, theme in
                            if index > 0 {
                                SettingsDivider()
                            }

                            let icons = theme.icons
                            let unlockedInTheme = icons.filter { featureToggles.isIconUnlocked($0) }.count

                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: theme.symbolName)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.secondary)

                                    Text("\(theme.title)（\(icons.count) 款）")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.secondary)

                                    Spacer()

                                    Text("\(unlockedInTheme)/\(icons.count)")
                                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(.tertiary)
                                }

                                LazyVGrid(columns: columns, spacing: 9) {
                                    ForEach(icons) { style in
                                        iconChoiceCell(for: style)
                                    }
                                }
                            }
                        }
                    }

                    SettingsDivider()

                    HStack(spacing: 8) {
                        Text("所有成就均复用本地已有交互数据，零额外后台开销；可临时开启右侧开关试戴全部 \(totalCount) 款。")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(.secondary)

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            Text("体验试戴全部")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            SettingsSwitch(isOn: $featureToggles.unlockAllIconsOverride)
                                .controlSize(.small)
                        }
                    }
                }
            }
        }
    }

    private func iconFilterPill(
        title: String,
        symbolName: String,
        isSelected: Bool,
        fillWidth: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbolName)
                    .font(.system(size: 10, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .frame(maxWidth: fillWidth ? .infinity : nil)
            .background(
                Capsule()
                    .fill(isSelected ? Color.accentColor : SettingsPalette.tileFill(for: colorScheme))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? Color.accentColor : SettingsPalette.tileBorder(for: colorScheme),
                        lineWidth: 0.75
                    )
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func iconRarityFilterPill(
        title: String,
        tint: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Circle()
                    .fill(tint)
                    .frame(width: 5.5, height: 5.5)
                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? tint : .secondary)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(isSelected ? tint.opacity(0.14) : SettingsPalette.tileFill(for: colorScheme))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? tint.opacity(0.55) : SettingsPalette.tileBorder(for: colorScheme), lineWidth: 0.75)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func iconChoiceCell(for style: MenuBarIconStyle) -> some View {
        let unlocked = featureToggles.isIconUnlocked(style)
        let isSelected = !featureToggles.customMenuBarIconSource.isCustomActive
            && (featureToggles.selectedMenuBarIcon == style)
        let isMaskedMystery = style.isMystery && !unlocked
        let helpText: String = {
            if isMaskedMystery {
                return "???（\(style.rarity.title)隐藏彩蛋）— 线索：\(style.mysteryClue ?? "继续探索 almost 的更多使用场景")"
            }
            return "\(style.title)（\(style.rarity.title)）— \(style.taskDescription)"
        }()

        return MenuBarIconChoiceTile(
            style: style,
            isSelected: isSelected,
            isUnlocked: unlocked,
            statusText: featureToggles.achievementStatusText(for: style),
            progressRatio: featureToggles.achievementProgressRatio(for: style)
        ) {
            if unlocked {
                featureToggles.selectCatalogMenuBarIcon(style)
            }
        }
        .help(helpText)
    }
}

enum MiniMenuBarGraphicMode {
    case compact
    case descriptive
    case iconOnly
    case hidden
}

struct MiniMenuBarGraphic: View {
    let mode: MiniMenuBarGraphicMode

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 3) {
                Spacer()
                switch mode {
                case .compact:
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5, height: 5)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor)
                        .frame(width: 24, height: 4)
                case .descriptive:
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 5, height: 5)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor)
                        .frame(width: 38, height: 4)
                case .iconOnly:
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                case .hidden:
                    Image(systemName: "eye.slash")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 7)

            Spacer()

            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color.white.opacity(0.18))
                .frame(width: 28, height: 3)
                .padding(.bottom, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Uniform interactive tile in the 40-Icon SF Symbols & 4-Rarity Achievement Workshop.
struct MenuBarIconChoiceTile: View {
    let style: MenuBarIconStyle
    let isSelected: Bool
    let isUnlocked: Bool
    let statusText: String
    let progressRatio: Double
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isMaskedMystery = style.isMystery && !isUnlocked
        let rarityColor = style.rarity.badgeColor
        let renderChromatic = isUnlocked && style.usesChromaticPalette
        let glyph = StatusItemController.makeMenuBarGlyph(style: style, maskedMystery: isMaskedMystery)

        return Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(
                                isSelected
                                    ? Color.accentColor.opacity(0.16)
                                    : (colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
                            )
                            .frame(width: 34, height: 34)

                        if renderChromatic {
                            Image(nsImage: glyph)
                                .resizable()
                                .renderingMode(.original)
                                .frame(width: 18, height: 18)
                        } else {
                            Image(nsImage: glyph)
                                .resizable()
                                .renderingMode(.template)
                                .frame(width: 18, height: 18)
                                .foregroundStyle(
                                    isMaskedMystery
                                        ? rarityColor.opacity(0.75)
                                        : (isUnlocked
                                            ? (isSelected ? Color.accentColor : Color.primary)
                                            : Color.secondary.opacity(0.50))
                                )
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(isMaskedMystery ? "???" : style.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isUnlocked ? .primary : .secondary)
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Color.accentColor)
                            } else if !isUnlocked {
                                Image(systemName: isMaskedMystery ? "sparkles" : "lock.fill")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(isMaskedMystery ? AnyShapeStyle(rarityColor) : AnyShapeStyle(.tertiary))
                            }
                        }

                        HStack(spacing: 4) {
                            Text(style.rarity.title)
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(rarityColor)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(
                                    Capsule()
                                        .fill(rarityColor.opacity(colorScheme == .dark ? 0.16 : 0.10))
                                )

                            Text(isMaskedMystery ? "隐藏彩蛋" : (isSelected ? "当前佩戴" : statusText))
                                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                .lineLimit(1)
                        }
                    }
                }

                if !style.isBuiltIn && !isMaskedMystery {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.09))
                            Capsule()
                                .fill(isUnlocked ? Color.accentColor : rarityColor.opacity(0.75))
                                .frame(width: max(4, geo.size.width * min(1.0, max(0.04, progressRatio))))
                        }
                    }
                    .frame(height: 3)
                }
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isSelected))
                    .opacity(isUnlocked ? 1.0 : 0.82)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        SettingsPalette.tileBorder(for: colorScheme, isSelected: isSelected),
                        lineWidth: isSelected ? 1.6 : 0.75
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
