import AppKit

@main
public struct AlmostApp {
    public static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

public final class AppDelegate: NSObject, NSApplicationDelegate {
    public private(set) var statusItemController: StatusItemController?
    public let settingsWindowController = SettingsWindowController.shared
    public let switchboard = FeatureSwitchboard.shared
    private var workspaceWakeObserver: NSObjectProtocol?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        FeatureToggles.registerDefaults()
        FeatureToggles.shared.recordDailyPresence()
        FeatureToggles.shared.onIconsUnlocked = { styles in
            IconUnlockToastController.shared.enqueue(styles: styles)
        }
        // Never auto-engage Clean Mode at startup!
        CleanModeController.shared.disengage()
        FeatureToggles.shared.disengageCleanMode()

        // Track new calendar days automatically when a long-running menu bar session wakes from Mac sleep.
        workspaceWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { _ in
            FeatureToggles.shared.recordDailyPresence()
        }

        NSApp.setActivationPolicy(.accessory)
        installMainMenu()

        PermissionsManager.shared.refresh()
        LaunchAtLoginManager.shared.refreshStatus()

        let controller = StatusItemController(
            featureToggles: .shared,
            permissionsManager: .shared,
            systemMonitor: .shared,
            switchboard: switchboard
        )
        controller.onOpenSettings = { [weak self] in
            self?.openSettings()
        }
        controller.onOpenPermissions = { [weak self] in
            self?.statusItemController?.closePopover()
            self?.settingsWindowController.showSettings(selecting: .permissionsAndAbout)
        }
        controller.onEngageCleanMode = {
            CleanModeController.shared.engage()
        }
        controller.onOpenDockOverview = {
            DockPreviewController.shared.showAllAppsOverview()
        }
        controller.onQuit = {
            NSApp.terminate(nil)
        }
        self.statusItemController = controller

        settingsWindowController.onEngageCleanMode = {
            CleanModeController.shared.engage()
        }

        switchboard.syncAllServices()
        ShutterSoundEngine.shared.prewarm(toggles: .shared)
    }

    public func applicationWillTerminate(_ notification: Notification) {
        if let workspaceWakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceWakeObserver)
            self.workspaceWakeObserver = nil
        }
        ShutterSoundEngine.shared.clearCache()
        CleanModeController.shared.disengage()
        switchboard.shutdownAllServices()
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if FeatureToggles.shared.isMenuBarHidden {
            FeatureToggles.shared.isMenuBarHidden = false
            statusItemController?.refreshMenuBarAppearance()
        }
        if !flag {
            openSettings()
        }
        return true
    }

    @objc public func openSettings() {
        guard !CleanModeController.shared.isActive else { return }
        statusItemController?.closePopover()
        settingsWindowController.showSettings()
    }

    // MARK: - Main Menu (Required for ⌘, / ⌘W / ⌘Q / Edit shortcuts in LSUIElement apps)

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "almost")
        appMenuItem.submenu = appMenu

        let settingsItem = NSMenuItem(
            title: "设置…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(
                title: "隐藏 almost",
                action: #selector(NSApplication.hide(_:)),
                keyEquivalent: "h"
            )
        )
        appMenu.addItem(.separator())
        appMenu.addItem(
            NSMenuItem(
                title: "退出 almost",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenuItem.submenu = editMenu
        editMenu.addItem(NSMenuItem(title: "撤销", action: Selector(("undo:")), keyEquivalent: "z"))
        editMenu.addItem(NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z"))
        editMenu.addItem(.separator())
        editMenu.addItem(NSMenuItem(title: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        editMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        editMenu.addItem(NSMenuItem(title: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        editMenu.addItem(NSMenuItem(title: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenuItem.submenu = windowMenu
        windowMenu.addItem(
            NSMenuItem(
                title: "最小化",
                action: #selector(NSWindow.performMiniaturize(_:)),
                keyEquivalent: "m"
            )
        )
        windowMenu.addItem(
            NSMenuItem(
                title: "关闭窗口",
                action: #selector(NSWindow.performClose(_:)),
                keyEquivalent: "w"
            )
        )

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }
}
