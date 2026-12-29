import Foundation

extension FeatureToggles {
    public enum Keys {
        public static let isCleanModeFeatureEnabled = "almost.feature.cleanMode.enabled"
        public static let cleanModeUnlockTapCount = "almost.feature.cleanMode.unlockTapCount"
        public static let cleanModeUnlockTimeWindow = "almost.feature.cleanMode.unlockTimeWindow"
        public static let isDockPreviewEnabled = "almost.feature.dockPreview.enabled"
        public static let isDockHoverTriggerEnabled = "almost.feature.dockPreview.hoverTriggerEnabled"
        public static let dockPreviewHoverDelay = "almost.feature.dockPreview.hoverDelay"
        public static let isSystemMonitorEnabled = "almost.feature.systemMonitor.enabled"
        public static let showCPUInMenuBar = "almost.feature.systemMonitor.showCPUInMenuBar"
        public static let showGPUInMenuBar = "almost.feature.systemMonitor.showGPUInMenuBar"
        public static let showTemperatureInMenuBar = "almost.feature.systemMonitor.showTemperatureInMenuBar"
        public static let showMemoryInMenuBar = "almost.feature.systemMonitor.showMemoryInMenuBar"
        public static let showMemoryPressureInMenuBar = "almost.feature.systemMonitor.showMemoryPressureInMenuBar"
        public static let monitorRefreshInterval = "almost.feature.systemMonitor.refreshInterval"
        public static let menuBarDisplayStyle = "almost.general.menuBarDisplayStyle"
        public static let showIconInMenuBar = "almost.general.showIconInMenuBar"
        public static let isMenuBarHidden = "almost.general.isMenuBarHidden"
        public static let selectedMenuBarIcon = "almost.general.selectedMenuBarIcon"
        public static let customMenuBarIconSource = "almost.general.customMenuBarIconSource"
        public static let customMenuBarIconTemplate = "almost.general.customMenuBarIconTemplate"
        public static let cleanModeCompletedCount = "almost.achievement.cleanModeCompletedCount"
        public static let dockPreviewActionCount = "almost.achievement.dockPreviewActionCount"
        public static let pinCount = "almost.achievement.pinCount"
        public static let legacyPinCount = "almost.achievement.pinAndOCRCount"
        public static let activeDayKeys = "almost.achievement.activeDayKeys"
        public static let todayInteractionDayKey = "almost.achievement.todayInteractionDayKey"
        public static let todayInteractionCount = "almost.achievement.todayInteractionCount"
        public static let maxDailyInteractionCount = "almost.achievement.maxDailyInteractionCount"
        public static let lateNightDayKeys = "almost.achievement.lateNightDayKeys"
        public static let earlyMorningDayKeys = "almost.achievement.earlyMorningDayKeys"
        public static let fastestCleanUnlockSeconds = "almost.achievement.fastestCleanUnlockSeconds"
        public static let longestCleanSessionSeconds = "almost.achievement.longestCleanSessionSeconds"
        public static let maxObservedWindowCount = "almost.achievement.maxObservedWindowCount"
        public static let peakChipTemperatureCelsius = "almost.achievement.peakChipTemperatureCelsius"
        public static let hasUnlockedCoolCalm = "almost.achievement.hasUnlockedCoolCalm"
        public static let hasExperiencedMemoryPressure = "almost.achievement.hasExperiencedMemoryPressure"
        public static let hasExportedMultiToolAnnotation = "almost.achievement.hasExportedMultiToolAnnotation"
        public static let experiencedDockFlowThemes = "almost.achievement.experiencedDockFlowThemes"
        public static let hasCustomizedShortcut = "almost.achievement.hasCustomizedShortcut"
        public static let hasSwitchedDockFlowStyle = "almost.achievement.hasSwitchedDockFlowStyle"
        public static let hasUnlockedNightOwl = "almost.achievement.hasUnlockedNightOwl"
        public static let announcedUnlockedIconIDs = "almost.achievement.announcedUnlockedIconIDs"
        public static let unlockAllIconsOverride = "almost.achievement.unlockAllIconsOverride"
        public static let isScreenshotEnabled = "almost.feature.screenshot.enabled"
        public static let screenshotAfterCaptureAction = "almost.feature.screenshot.afterCaptureAction"
        public static let screenshotAutoCopyToClipboard = "almost.feature.screenshot.autoCopyToClipboard"
        public static let screenshotIncludeBackdropByDefault = "almost.feature.screenshot.includeBackdropByDefault"
        public static let screenshotDefaultBackdrop = "almost.feature.screenshot.defaultBackdrop"
        public static let screenshotPlayShutterSound = "almost.feature.screenshot.playShutterSound"
        public static let screenshotSoundEffect = "almost.feature.screenshot.soundEffect"
        public static let customShutterSoundFileName = "almost.feature.screenshot.customShutterSoundFileName"
        public static let customShutterSoundDisplayName = "almost.feature.screenshot.customShutterSoundDisplayName"
        public static let screenshotShowMagnifierLoupe = "almost.feature.screenshot.showMagnifierLoupe"
        public static let screenshotCount = "almost.achievement.screenshotCount"
        public static let screenshotCaptureCount = "almost.achievement.screenshotCaptureCount"
        public static let screenshotInteractiveShortcut = "almost.feature.screenshot.shortcut.interactive"
        public static let screenshotFullScreenShortcut = "almost.feature.screenshot.shortcut.fullScreen"
        public static let screenshotDelayedShortcut = "almost.feature.screenshot.shortcut.delayed3s"
        public static let screenshotClipboardShortcut = "almost.feature.screenshot.shortcut.clipboard"
        public static let liquidGlassFlowTheme = "almost.general.liquidGlassFlowTheme"
        public static let flowAnimationSpeed = "almost.general.flowAnimationSpeed"
        public static let isDockFlowEffectEnabled = "almost.feature.dockPreview.flowEffectEnabled"
    }

    public enum Defaults {
        public static let isCleanModeFeatureEnabled: Bool = true
        public static let cleanModeUnlockTapCount: Int = 6
        public static let cleanModeUnlockTimeWindow: Double = 1.8
        public static let isDockPreviewEnabled: Bool = true
        public static let isDockHoverTriggerEnabled: Bool = true
        public static let dockPreviewHoverDelay: Double = 0.18
        public static let isSystemMonitorEnabled: Bool = true
        public static let showCPUInMenuBar: Bool = true
        public static let showGPUInMenuBar: Bool = false
        public static let showTemperatureInMenuBar: Bool = true
        public static let showMemoryInMenuBar: Bool = true
        public static let showMemoryPressureInMenuBar: Bool = false
        public static let monitorRefreshInterval: Double = 2.0
        public static let menuBarDisplayStyle: MenuBarDisplayStyle = .compact
        public static let showIconInMenuBar: Bool = true
        public static let isMenuBarHidden: Bool = false
        public static let selectedMenuBarIcon: MenuBarIconStyle = .starRing
        public static let customMenuBarIconSource: MenuBarCustomIconSource = .none
        public static let customMenuBarIconTemplate: Bool = true
        public static let cleanModeCompletedCount: Int = 0
        public static let dockPreviewActionCount: Int = 0
        public static let pinCount: Int = 0
        public static let hasSwitchedDockFlowStyle: Bool = false
        public static let hasUnlockedNightOwl: Bool = false
        public static let unlockAllIconsOverride: Bool = false
        public static let isScreenshotEnabled: Bool = true
        public static let screenshotAfterCaptureAction: ScreenshotAfterCaptureAction = .quickPreviewAndCopy
        public static let screenshotAutoCopyToClipboard: Bool = true
        public static let screenshotIncludeBackdropByDefault: Bool = false
        public static let screenshotDefaultBackdrop: ScreenshotBackdropStyle = .none
        public static let screenshotPlayShutterSound: Bool = true
        public static let screenshotSoundEffect: ScreenshotSoundEffect = .screenCapture
        public static let screenshotShowMagnifierLoupe: Bool = true
        public static let screenshotCount: Int = 0
        public static let screenshotCaptureCount: Int = 0
        public static let screenshotInteractiveShortcut: CustomKeyboardShortcut = .defaultInteractive
        public static let screenshotFullScreenShortcut: CustomKeyboardShortcut = .defaultFullScreen
        public static let screenshotDelayedShortcut: CustomKeyboardShortcut = .defaultDelayed3s
        public static let screenshotClipboardShortcut: CustomKeyboardShortcut = .defaultClipboard
        public static let liquidGlassFlowTheme: LiquidGlassFlowTheme = .geminiPrism
        public static let flowAnimationSpeed: Double = 3.0
        public static let isDockFlowEffectEnabled: Bool = true
    }


    public static func registerDefaults(in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            Keys.isCleanModeFeatureEnabled: Defaults.isCleanModeFeatureEnabled,
            Keys.cleanModeUnlockTapCount: Defaults.cleanModeUnlockTapCount,
            Keys.cleanModeUnlockTimeWindow: Defaults.cleanModeUnlockTimeWindow,
            Keys.isDockPreviewEnabled: Defaults.isDockPreviewEnabled,
            Keys.isDockHoverTriggerEnabled: Defaults.isDockHoverTriggerEnabled,
            Keys.dockPreviewHoverDelay: Defaults.dockPreviewHoverDelay,
            Keys.isSystemMonitorEnabled: Defaults.isSystemMonitorEnabled,
            Keys.menuBarDisplayStyle: Defaults.menuBarDisplayStyle.rawValue,
            Keys.showCPUInMenuBar: Defaults.showCPUInMenuBar,
            Keys.showGPUInMenuBar: Defaults.showGPUInMenuBar,
            Keys.showTemperatureInMenuBar: Defaults.showTemperatureInMenuBar,
            Keys.showMemoryInMenuBar: Defaults.showMemoryInMenuBar,
            Keys.showMemoryPressureInMenuBar: Defaults.showMemoryPressureInMenuBar,
            Keys.showIconInMenuBar: Defaults.showIconInMenuBar,
            Keys.isMenuBarHidden: Defaults.isMenuBarHidden,
            Keys.selectedMenuBarIcon: Defaults.selectedMenuBarIcon.rawValue,
            Keys.customMenuBarIconTemplate: Defaults.customMenuBarIconTemplate,
            Keys.cleanModeCompletedCount: Defaults.cleanModeCompletedCount,
            Keys.dockPreviewActionCount: Defaults.dockPreviewActionCount,
            Keys.pinCount: Defaults.pinCount,
            Keys.hasSwitchedDockFlowStyle: Defaults.hasSwitchedDockFlowStyle,
            Keys.hasUnlockedNightOwl: Defaults.hasUnlockedNightOwl,
            Keys.unlockAllIconsOverride: Defaults.unlockAllIconsOverride,
            Keys.monitorRefreshInterval: Defaults.monitorRefreshInterval,
            Keys.isScreenshotEnabled: Defaults.isScreenshotEnabled,
            Keys.screenshotAfterCaptureAction: Defaults.screenshotAfterCaptureAction.rawValue,
            Keys.screenshotAutoCopyToClipboard: Defaults.screenshotAutoCopyToClipboard,
            Keys.screenshotIncludeBackdropByDefault: Defaults.screenshotIncludeBackdropByDefault,
            Keys.screenshotDefaultBackdrop: Defaults.screenshotDefaultBackdrop.rawValue,
            Keys.screenshotPlayShutterSound: Defaults.screenshotPlayShutterSound,
            Keys.screenshotSoundEffect: Defaults.screenshotSoundEffect.rawValue,
            Keys.screenshotShowMagnifierLoupe: Defaults.screenshotShowMagnifierLoupe,
            Keys.screenshotCount: Defaults.screenshotCount,
            Keys.screenshotCaptureCount: Defaults.screenshotCaptureCount,
            Keys.screenshotInteractiveShortcut: Defaults.screenshotInteractiveShortcut.storageString,
            Keys.screenshotFullScreenShortcut: Defaults.screenshotFullScreenShortcut.storageString,
            Keys.screenshotDelayedShortcut: Defaults.screenshotDelayedShortcut.storageString,
            Keys.screenshotClipboardShortcut: Defaults.screenshotClipboardShortcut.storageString,
            Keys.liquidGlassFlowTheme: Defaults.liquidGlassFlowTheme.rawValue,
            Keys.flowAnimationSpeed: Defaults.flowAnimationSpeed,
            Keys.isDockFlowEffectEnabled: Defaults.isDockFlowEffectEnabled
        ])
    }

}
