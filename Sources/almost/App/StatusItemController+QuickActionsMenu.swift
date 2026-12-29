import AppKit

extension StatusItemController {
    private static let screenshotMenuEntries: [(title: String, mode: ScreenshotCaptureMode)] = [
        ("区域 / 窗口截图", .interactive),
        ("全屏截图", .fullScreen),
        ("3 秒延时截图", .delayed3s),
        ("从剪贴板打开标注编辑器", .clipboard)
    ]

    private static let metricMenuEntries: [(title: String, keyPath: ReferenceWritableKeyPath<FeatureToggles, Bool>)] = [
        ("CPU 占用 (%)", \.showCPUInMenuBar),
        ("芯片温度 (°C)", \.showTemperatureInMenuBar),
        ("内存占用 (M:%)", \.showMemoryInMenuBar),
        ("内存压力 (正常/警告/危急)", \.showMemoryPressureInMenuBar),
        ("GPU 占用 (G:%)", \.showGPUInMenuBar)
    ]

    private func makeMenuItem(
        title: String,
        action: Selector,
        keyEquivalent: String = "",
        state: NSControl.StateValue? = nil,
        representedObject: Any? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        if let state { item.state = state }
        item.representedObject = representedObject
        return item
    }

    public func presentContextMenu(from button: NSStatusBarButton) {
        closePopover(force: true)
        let menu = buildQuickActionsMenu(includeOpenPanel: true)
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    public func buildQuickActionsMenu(includeOpenPanel: Bool = false) -> NSMenu {
        let menu = NSMenu(title: "almost")

        if includeOpenPanel {
            let openPanelItem = makeMenuItem(
                title: "打开 almost 控制面板",
                action: #selector(contextMenuOpenPanel),
                keyEquivalent: "a"
            )
            openPanelItem.keyEquivalentModifierMask = [.option, .command]
            menu.addItem(openPanelItem)
            menu.addItem(.separator())
        }

        for entry in Self.screenshotMenuEntries {
            let shortcut = featureToggles.shortcut(for: entry.mode)
            let suffix = shortcut.isEnabled ? " (\(shortcut.displayString))" : ""
            menu.addItem(
                makeMenuItem(
                    title: "\(entry.title)\(suffix)",
                    action: #selector(contextMenuTriggerScreenshot(_:)),
                    representedObject: entry.mode
                )
            )
        }

        menu.addItem(.separator())

        let displayHeader = NSMenuItem(title: "菜单栏显示内容", action: nil, keyEquivalent: "")
        displayHeader.isEnabled = false
        menu.addItem(displayHeader)

        menu.addItem(
            makeMenuItem(
                title: "显示菜单栏图标",
                action: #selector(contextMenuToggleIcon),
                state: featureToggles.showIconInMenuBar ? .on : .off
            )
        )

        let showMetrics = featureToggles.menuBarDisplayStyle != .iconOnly
        for entry in Self.metricMenuEntries {
            menu.addItem(
                makeMenuItem(
                    title: entry.title,
                    action: #selector(contextMenuToggleMetric(_:)),
                    state: (showMetrics && featureToggles[keyPath: entry.keyPath]) ? .on : .off,
                    representedObject: entry.keyPath
                )
            )
        }

        menu.addItem(.separator())

        menu.addItem(
            makeMenuItem(
                title: "仅显示图标（隐藏右侧数值）",
                action: #selector(contextMenuToggleIconOnlyMode),
                state: featureToggles.menuBarDisplayStyle == .iconOnly ? .on : .off
            )
        )
        menu.addItem(
            makeMenuItem(
                title: "隐藏菜单栏图标 (按 ⌥⌘A 恢复)",
                action: #selector(contextMenuHideMenuBar)
            )
        )

        menu.addItem(.separator())

        menu.addItem(makeMenuItem(title: "设置…", action: #selector(contextMenuOpenSettings), keyEquivalent: ","))
        menu.addItem(makeMenuItem(title: "退出 almost", action: #selector(contextMenuQuit), keyEquivalent: "q"))

        return menu
    }

    @objc private func contextMenuOpenPanel() {
        showPopover()
    }

    @objc private func contextMenuTriggerScreenshot(_ sender: NSMenuItem) {
        guard let mode = sender.representedObject as? ScreenshotCaptureMode else { return }
        closePopover()
        if !featureToggles.isScreenshotEnabled {
            switchboard.setScreenshotEnabled(true)
        }
        ScreenshotController.shared.triggerCapture(mode: mode)
    }

    @objc private func contextMenuToggleIcon() {
        featureToggles.showIconInMenuBar.toggle()
    }

    @objc private func contextMenuToggleMetric(_ sender: NSMenuItem) {
        guard let keyPath = sender.representedObject as? ReferenceWritableKeyPath<FeatureToggles, Bool> else { return }
        if featureToggles.menuBarDisplayStyle == .iconOnly {
            featureToggles.menuBarDisplayStyle = .compact
            featureToggles[keyPath: keyPath] = true
        } else {
            featureToggles[keyPath: keyPath].toggle()
        }
    }

    @objc private func contextMenuToggleIconOnlyMode() {
        if featureToggles.menuBarDisplayStyle == .iconOnly {
            featureToggles.menuBarDisplayStyle = .compact
        } else {
            featureToggles.menuBarDisplayStyle = .iconOnly
            featureToggles.showIconInMenuBar = true
        }
    }

    @objc private func contextMenuHideMenuBar() {
        closePopover()
        featureToggles.isMenuBarHidden = true
    }

    @objc private func contextMenuOpenSettings() {
        closePopover()
        onOpenSettings?()
    }

    @objc private func contextMenuQuit() {
        closePopover()
        onQuit?()
    }
}
