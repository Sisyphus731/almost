import Combine
import Foundation
import SwiftUI

public enum MenuBarDisplayStyle: String, CaseIterable, Identifiable, Sendable {
    case compact = "compact"
    case descriptive = "descriptive"
    case iconOnly = "iconOnly"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .compact:
            return "紧凑数值"
        case .descriptive:
            return "完整标签"
        case .iconOnly:
            return "仅星环图标"
        }
    }
}

/// Centralized persistent configuration and feature toggle store for "almost".
///
/// Architectural invariant:
/// `isCleanModeFeatureEnabled` is strictly a **module availability toggle** (whether the Clean Mode
/// quick action & shortcut module is enabled). It NEVER engages the black-screen lock state!
/// Engaging Clean Mode requires an explicit user trigger (`engageCleanMode()`), and app startup
/// always begins with `isCleanModeEngaged == false`.
public final class FeatureToggles: ObservableObject {
    public static let shared = FeatureToggles()

    public static let appVersion = "v1.0.0"
    public static let appShortVersion = "1.0.0"
    public static let bundleIdentifier = "com.sisyphus731.almost"

    let defaults: UserDefaults

    // MARK: - Persistent Feature Toggles & Preferences

    /// Toggling this property NEVER turns the screen black.
    @Published public var isCleanModeFeatureEnabled: Bool {
        didSet {
            defaults.set(isCleanModeFeatureEnabled, forKey: Keys.isCleanModeFeatureEnabled)
            // If the user disables the Clean Mode feature module while engaged, safely disengage.
            if !isCleanModeFeatureEnabled && isCleanModeEngaged {
                isCleanModeEngaged = false
            }
        }
    }

    @Published public var cleanModeUnlockTapCount: Int {
        didSet {
            let fixed = Self.sanitizeUnlockTapCount(cleanModeUnlockTapCount)
            if cleanModeUnlockTapCount != fixed {
                cleanModeUnlockTapCount = fixed
                return
            }
            defaults.set(fixed, forKey: Keys.cleanModeUnlockTapCount)
        }
    }

    @Published public var cleanModeUnlockTimeWindow: Double {
        didSet {
            let clamped = Self.sanitizeUnlockTimeWindow(cleanModeUnlockTimeWindow)
            if abs(cleanModeUnlockTimeWindow - clamped) > 0.0001 {
                cleanModeUnlockTimeWindow = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.cleanModeUnlockTimeWindow)
        }
    }

    @Published public var isDockPreviewEnabled: Bool {
        didSet {
            defaults.set(isDockPreviewEnabled, forKey: Keys.isDockPreviewEnabled)
        }
    }

    @Published public var isDockHoverTriggerEnabled: Bool {
        didSet {
            defaults.set(isDockHoverTriggerEnabled, forKey: Keys.isDockHoverTriggerEnabled)
        }
    }

    @Published public var dockPreviewHoverDelay: Double {
        didSet {
            let clamped = Self.sanitizeHoverDelay(dockPreviewHoverDelay)
            if abs(dockPreviewHoverDelay - clamped) > 0.0001 {
                dockPreviewHoverDelay = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.dockPreviewHoverDelay)
        }
    }

    @Published public var isSystemMonitorEnabled: Bool {
        didSet {
            defaults.set(isSystemMonitorEnabled, forKey: Keys.isSystemMonitorEnabled)
        }
    }

    @Published public var menuBarDisplayStyle: MenuBarDisplayStyle {
        didSet {
            defaults.set(menuBarDisplayStyle.rawValue, forKey: Keys.menuBarDisplayStyle)
        }
    }

    @Published public var showCPUInMenuBar: Bool {
        didSet {
            defaults.set(showCPUInMenuBar, forKey: Keys.showCPUInMenuBar)
        }
    }

    @Published public var showGPUInMenuBar: Bool {
        didSet {
            defaults.set(showGPUInMenuBar, forKey: Keys.showGPUInMenuBar)
        }
    }

    @Published public var showTemperatureInMenuBar: Bool {
        didSet {
            defaults.set(showTemperatureInMenuBar, forKey: Keys.showTemperatureInMenuBar)
        }
    }

    @Published public var showMemoryInMenuBar: Bool {
        didSet {
            defaults.set(showMemoryInMenuBar, forKey: Keys.showMemoryInMenuBar)
        }
    }

    @Published public var showMemoryPressureInMenuBar: Bool {
        didSet {
            defaults.set(showMemoryPressureInMenuBar, forKey: Keys.showMemoryPressureInMenuBar)
        }
    }

    @Published public var showIconInMenuBar: Bool {
        didSet {
            defaults.set(showIconInMenuBar, forKey: Keys.showIconInMenuBar)
        }
    }

    @Published public var isMenuBarHidden: Bool {
        didSet {
            defaults.set(isMenuBarHidden, forKey: Keys.isMenuBarHidden)
        }
    }

    @Published public var selectedMenuBarIcon: MenuBarIconStyle {
        didSet {
            defaults.set(selectedMenuBarIcon.rawValue, forKey: Keys.selectedMenuBarIcon)
        }
    }

    @Published public var customMenuBarIconSource: MenuBarCustomIconSource {
        didSet {
            if let encoded = customMenuBarIconSource.encodeToStorageString() {
                defaults.set(encoded, forKey: Keys.customMenuBarIconSource)
            } else {
                defaults.removeObject(forKey: Keys.customMenuBarIconSource)
            }
        }
    }

    /// `true` = 跟随系统黑白自适应 (template), `false` = 保留原色.
    @Published public var customMenuBarIconTemplate: Bool {
        didSet {
            defaults.set(customMenuBarIconTemplate, forKey: Keys.customMenuBarIconTemplate)
        }
    }

    public var activeMenuBarIconDisplayTitle: String {
        customMenuBarIconSource.displayTitle ?? selectedMenuBarIcon.title
    }

    public var activeMenuBarIconSourceTag: String {
        customMenuBarIconSource.sourceTag ?? selectedMenuBarIcon.rarity.title
    }

    public func selectCatalogMenuBarIcon(_ style: MenuBarIconStyle) {
        selectedMenuBarIcon = style
        customMenuBarIconSource = .none
        showIconInMenuBar = true
        isMenuBarHidden = false
    }

    public func selectStudioMenuBarIcon(_ icon: StudioVectorIcon) {
        customMenuBarIconSource = .studio(icon)
        if icon.supportsDuotoneAccent {
            customMenuBarIconTemplate = false
        }
        showIconInMenuBar = true
        isMenuBarHidden = false
    }

    public func selectCustomEmojiIcon(_ emoji: String) {
        guard let sanitized = CustomMenuBarIconStore.sanitizeEmojiInput(emoji) else { return }
        customMenuBarIconSource = .emoji(sanitized)
        showIconInMenuBar = true
        isMenuBarHidden = false
    }

    public func selectCustomImageIcon(fileName: String, displayName: String) {
        customMenuBarIconSource = .imageFile(fileName: fileName, displayName: displayName)
        showIconInMenuBar = true
        isMenuBarHidden = false
    }

    public func clearCustomMenuBarIcon() {
        customMenuBarIconSource = .none
    }

    @Published public var cleanModeCompletedCount: Int {
        didSet {
            let safe = max(0, cleanModeCompletedCount)
            if cleanModeCompletedCount != safe {
                cleanModeCompletedCount = safe
                return
            }
            defaults.set(safe, forKey: Keys.cleanModeCompletedCount)
        }
    }

    @Published public var dockPreviewActionCount: Int {
        didSet {
            let safe = max(0, dockPreviewActionCount)
            if dockPreviewActionCount != safe {
                dockPreviewActionCount = safe
                return
            }
            defaults.set(safe, forKey: Keys.dockPreviewActionCount)
        }
    }

    @Published public var pinCount: Int {
        didSet {
            let safe = max(0, pinCount)
            if pinCount != safe {
                pinCount = safe
                return
            }
            defaults.set(safe, forKey: Keys.pinCount)
        }
    }

    @Published public internal(set) var activeDayKeys: [String] {
        didSet {
            defaults.set(activeDayKeys, forKey: Keys.activeDayKeys)
        }
    }

    @Published public var hasSwitchedDockFlowStyle: Bool {
        didSet {
            defaults.set(hasSwitchedDockFlowStyle, forKey: Keys.hasSwitchedDockFlowStyle)
        }
    }

    @Published public var hasCustomizedShortcut: Bool {
        didSet {
            defaults.set(hasCustomizedShortcut, forKey: Keys.hasCustomizedShortcut)
        }
    }

    @Published public internal(set) var lateNightDayKeys: [String] {
        didSet {
            defaults.set(lateNightDayKeys, forKey: Keys.lateNightDayKeys)
        }
    }

    @Published public internal(set) var earlyMorningDayKeys: [String] {
        didSet {
            defaults.set(earlyMorningDayKeys, forKey: Keys.earlyMorningDayKeys)
        }
    }

    @Published public internal(set) var todayInteractionDayKey: String {
        didSet {
            defaults.set(todayInteractionDayKey, forKey: Keys.todayInteractionDayKey)
        }
    }

    @Published public internal(set) var todayInteractionCount: Int {
        didSet {
            defaults.set(max(0, todayInteractionCount), forKey: Keys.todayInteractionCount)
        }
    }

    @Published public internal(set) var maxDailyInteractionCount: Int {
        didSet {
            defaults.set(max(0, maxDailyInteractionCount), forKey: Keys.maxDailyInteractionCount)
        }
    }

    @Published public internal(set) var fastestCleanUnlockSeconds: Double? {
        didSet {
            if let value = fastestCleanUnlockSeconds {
                defaults.set(value, forKey: Keys.fastestCleanUnlockSeconds)
            } else {
                defaults.removeObject(forKey: Keys.fastestCleanUnlockSeconds)
            }
        }
    }

    @Published public internal(set) var longestCleanSessionSeconds: Double {
        didSet {
            defaults.set(max(0, longestCleanSessionSeconds), forKey: Keys.longestCleanSessionSeconds)
        }
    }

    @Published public internal(set) var maxObservedWindowCount: Int {
        didSet {
            defaults.set(max(0, maxObservedWindowCount), forKey: Keys.maxObservedWindowCount)
        }
    }

    @Published public internal(set) var peakChipTemperatureCelsius: Double {
        didSet {
            defaults.set(max(0, peakChipTemperatureCelsius), forKey: Keys.peakChipTemperatureCelsius)
        }
    }

    @Published public var hasUnlockedCoolCalm: Bool {
        didSet {
            defaults.set(hasUnlockedCoolCalm, forKey: Keys.hasUnlockedCoolCalm)
        }
    }

    @Published public var hasExperiencedMemoryPressure: Bool {
        didSet {
            defaults.set(hasExperiencedMemoryPressure, forKey: Keys.hasExperiencedMemoryPressure)
        }
    }

    @Published public var hasExportedMultiToolAnnotation: Bool {
        didSet {
            defaults.set(hasExportedMultiToolAnnotation, forKey: Keys.hasExportedMultiToolAnnotation)
        }
    }

    @Published public internal(set) var experiencedDockFlowThemes: [String] {
        didSet {
            defaults.set(experiencedDockFlowThemes, forKey: Keys.experiencedDockFlowThemes)
        }
    }

    @Published public internal(set) var unreadUnlockedIconIDs: Set<String> = []

    public var onIconsUnlocked: (([MenuBarIconStyle]) -> Void)?

    var announcedUnlockedIconIDs: Set<String> = []
    var coolCalmStreakStartTimestamp: TimeInterval?
    var isFinishingInit: Bool = true

    @Published public var unlockAllIconsOverride: Bool {
        didSet {
            defaults.set(unlockAllIconsOverride, forKey: Keys.unlockAllIconsOverride)
            if !unlockAllIconsOverride && !isIconUnlocked(selectedMenuBarIcon) {
                selectedMenuBarIcon = .starRing
            }
        }
    }

    @Published public var monitorRefreshInterval: Double {
        didSet {
            let clamped = Self.sanitizeMonitorRefreshInterval(monitorRefreshInterval)
            if abs(monitorRefreshInterval - clamped) > 0.0001 {
                monitorRefreshInterval = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.monitorRefreshInterval)
        }
    }

    @Published public var isScreenshotEnabled: Bool {
        didSet {
            defaults.set(isScreenshotEnabled, forKey: Keys.isScreenshotEnabled)
        }
    }

    @Published public var screenshotAfterCaptureAction: ScreenshotAfterCaptureAction {
        didSet {
            defaults.set(screenshotAfterCaptureAction.rawValue, forKey: Keys.screenshotAfterCaptureAction)
        }
    }

    @Published public var screenshotAutoCopyToClipboard: Bool {
        didSet {
            defaults.set(screenshotAutoCopyToClipboard, forKey: Keys.screenshotAutoCopyToClipboard)
        }
    }

    @Published public var screenshotIncludeBackdropByDefault: Bool {
        didSet {
            defaults.set(screenshotIncludeBackdropByDefault, forKey: Keys.screenshotIncludeBackdropByDefault)
            if screenshotIncludeBackdropByDefault && screenshotDefaultBackdrop == .none {
                screenshotDefaultBackdrop = .oceanGlass
            } else if !screenshotIncludeBackdropByDefault && screenshotDefaultBackdrop != .none {
                screenshotDefaultBackdrop = .none
            }
        }
    }

    @Published public var screenshotDefaultBackdrop: ScreenshotBackdropStyle {
        didSet {
            defaults.set(screenshotDefaultBackdrop.rawValue, forKey: Keys.screenshotDefaultBackdrop)
            let hasBackdrop = (screenshotDefaultBackdrop != .none)
            if screenshotIncludeBackdropByDefault != hasBackdrop {
                screenshotIncludeBackdropByDefault = hasBackdrop
            }
        }
    }

    @Published public var screenshotPlayShutterSound: Bool {
        didSet {
            defaults.set(screenshotPlayShutterSound, forKey: Keys.screenshotPlayShutterSound)
        }
    }

    @Published public var screenshotSoundEffect: ScreenshotSoundEffect {
        didSet {
            defaults.set(screenshotSoundEffect.rawValue, forKey: Keys.screenshotSoundEffect)
            if !isFinishingInit {
                ShutterSoundEngine.shared.prewarm(
                    effect: screenshotSoundEffect,
                    customFileName: customShutterSoundFileName
                )
            }
        }
    }

    @Published public var customShutterSoundFileName: String? {
        didSet {
            if let customShutterSoundFileName, !customShutterSoundFileName.isEmpty {
                defaults.set(customShutterSoundFileName, forKey: Keys.customShutterSoundFileName)
            } else {
                defaults.removeObject(forKey: Keys.customShutterSoundFileName)
            }
        }
    }

    @Published public var customShutterSoundDisplayName: String? {
        didSet {
            if let customShutterSoundDisplayName, !customShutterSoundDisplayName.isEmpty {
                defaults.set(customShutterSoundDisplayName, forKey: Keys.customShutterSoundDisplayName)
            } else {
                defaults.removeObject(forKey: Keys.customShutterSoundDisplayName)
            }
        }
    }

    public var activeShutterSoundDisplayTitle: String {
        if screenshotSoundEffect == .custom,
           let customName = customShutterSoundDisplayName,
           !customName.isEmpty {
            return customName
        }
        return screenshotSoundEffect.title
    }

    public func selectCustomShutterSound(fileName: String, displayName: String) {
        ShutterSoundEngine.shared.invalidateCustomSoundCache()
        customShutterSoundFileName = fileName
        customShutterSoundDisplayName = displayName
        screenshotSoundEffect = .custom
        screenshotPlayShutterSound = true
        ShutterSoundEngine.shared.prewarm(effect: .custom, customFileName: fileName)
    }

    @Published public var screenshotShowMagnifierLoupe: Bool {
        didSet {
            defaults.set(screenshotShowMagnifierLoupe, forKey: Keys.screenshotShowMagnifierLoupe)
        }
    }

    @Published public var screenshotCount: Int {
        didSet {
            let safe = max(0, screenshotCount)
            if screenshotCount != safe {
                screenshotCount = safe
                return
            }
            defaults.set(safe, forKey: Keys.screenshotCount)
            defaults.set(safe, forKey: Keys.screenshotCaptureCount)
        }
    }

    public var screenshotCaptureCount: Int {
        get { screenshotCount }
        set { screenshotCount = newValue }
    }

    @Published public var screenshotInteractiveShortcut: CustomKeyboardShortcut {
        didSet {
            defaults.set(screenshotInteractiveShortcut.storageString, forKey: Keys.screenshotInteractiveShortcut)
        }
    }

    @Published public var screenshotFullScreenShortcut: CustomKeyboardShortcut {
        didSet {
            defaults.set(screenshotFullScreenShortcut.storageString, forKey: Keys.screenshotFullScreenShortcut)
        }
    }

    @Published public var screenshotDelayedShortcut: CustomKeyboardShortcut {
        didSet {
            defaults.set(screenshotDelayedShortcut.storageString, forKey: Keys.screenshotDelayedShortcut)
        }
    }

    @Published public var screenshotClipboardShortcut: CustomKeyboardShortcut {
        didSet {
            defaults.set(screenshotClipboardShortcut.storageString, forKey: Keys.screenshotClipboardShortcut)
        }
    }

    @Published public var liquidGlassFlowTheme: LiquidGlassFlowTheme {
        didSet {
            defaults.set(liquidGlassFlowTheme.rawValue, forKey: Keys.liquidGlassFlowTheme)
        }
    }

    @Published public var flowAnimationSpeed: Double {
        didSet {
            let clamped = min(max(flowAnimationSpeed, 1.2), 6.0)
            if abs(flowAnimationSpeed - clamped) > 0.0001 {
                flowAnimationSpeed = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.flowAnimationSpeed)
        }
    }

    @Published public var isDockFlowEffectEnabled: Bool {
        didSet {
            defaults.set(isDockFlowEffectEnabled, forKey: Keys.isDockFlowEffectEnabled)
        }
    }

    public var dockPreviewStyleDisplayTitle: String {
        isDockFlowEffectEnabled ? liquidGlassFlowTheme.title : "纯正 Liquid Glass（无流光）"
    }

    public func selectDockFlowTheme(_ theme: LiquidGlassFlowTheme) {
        liquidGlassFlowTheme = theme
        if !isDockFlowEffectEnabled {
            isDockFlowEffectEnabled = true
        }
        recordDockFlowStyleSwitched(theme: theme)
    }

    public func selectPureDockLiquidGlass() {
        if isDockFlowEffectEnabled {
            isDockFlowEffectEnabled = false
        }
        recordDockFlowStyleSwitched(theme: nil)
    }

    // MARK: - Transient Runtime State (Never Persisted, Never Auto-Engaged on Launch)

    /// Runtime-only state indicating whether Clean Mode (black screen lock) is currently engaged.
    /// Always `false` at launch and unaffected by enabling `isCleanModeFeatureEnabled`.
    @Published public private(set) var isCleanModeEngaged: Bool = false

    // MARK: - Initialization

    private static func read<T>(_ key: String, from defaults: UserDefaults, default fallback: T) -> T {
        defaults.object(forKey: key) as? T ?? fallback
    }

    private static func readEnum<E: RawRepresentable>(
        _ key: String,
        from defaults: UserDefaults,
        default fallback: E
    ) -> E where E.RawValue == String {
        defaults.string(forKey: key).flatMap(E.init(rawValue:)) ?? fallback
    }

    private static func readSortedUnique(_ key: String, from defaults: UserDefaults) -> [String] {
        Array(Set((defaults.stringArray(forKey: key) ?? []).filter { !$0.isEmpty })).sorted()
    }

    private static func readShortcut(
        _ key: String,
        from defaults: UserDefaults,
        default fallback: CustomKeyboardShortcut
    ) -> CustomKeyboardShortcut {
        CustomKeyboardShortcut.from(storageString: defaults.string(forKey: key)) ?? fallback
    }

    public init(
        defaults: UserDefaults = .standard,
        initialDate: Date? = Date(),
        calendar: Calendar = .current
    ) {
        self.defaults = defaults
        Self.registerDefaults(in: defaults)

        self.isCleanModeFeatureEnabled = Self.read(Keys.isCleanModeFeatureEnabled, from: defaults, default: Defaults.isCleanModeFeatureEnabled)
        self.cleanModeUnlockTapCount = Self.sanitizeUnlockTapCount(
            Self.read(Keys.cleanModeUnlockTapCount, from: defaults, default: Defaults.cleanModeUnlockTapCount)
        )
        self.cleanModeUnlockTimeWindow = Self.sanitizeUnlockTimeWindow(
            Self.read(Keys.cleanModeUnlockTimeWindow, from: defaults, default: Defaults.cleanModeUnlockTimeWindow)
        )
        self.isDockPreviewEnabled = Self.read(Keys.isDockPreviewEnabled, from: defaults, default: Defaults.isDockPreviewEnabled)
        self.isDockHoverTriggerEnabled = Self.read(Keys.isDockHoverTriggerEnabled, from: defaults, default: Defaults.isDockHoverTriggerEnabled)
        self.dockPreviewHoverDelay = Self.sanitizeHoverDelay(
            Self.read(Keys.dockPreviewHoverDelay, from: defaults, default: Defaults.dockPreviewHoverDelay)
        )
        self.isSystemMonitorEnabled = Self.read(Keys.isSystemMonitorEnabled, from: defaults, default: Defaults.isSystemMonitorEnabled)
        self.menuBarDisplayStyle = Self.readEnum(Keys.menuBarDisplayStyle, from: defaults, default: Defaults.menuBarDisplayStyle)
        self.showCPUInMenuBar = Self.read(Keys.showCPUInMenuBar, from: defaults, default: Defaults.showCPUInMenuBar)
        self.showGPUInMenuBar = Self.read(Keys.showGPUInMenuBar, from: defaults, default: Defaults.showGPUInMenuBar)
        self.showTemperatureInMenuBar = Self.read(Keys.showTemperatureInMenuBar, from: defaults, default: Defaults.showTemperatureInMenuBar)
        self.showMemoryInMenuBar = Self.read(Keys.showMemoryInMenuBar, from: defaults, default: Defaults.showMemoryInMenuBar)
        self.showMemoryPressureInMenuBar = Self.read(Keys.showMemoryPressureInMenuBar, from: defaults, default: Defaults.showMemoryPressureInMenuBar)
        self.showIconInMenuBar = Self.read(Keys.showIconInMenuBar, from: defaults, default: Defaults.showIconInMenuBar)
        self.isMenuBarHidden = Self.read(Keys.isMenuBarHidden, from: defaults, default: Defaults.isMenuBarHidden)
        self.selectedMenuBarIcon = defaults.string(forKey: Keys.selectedMenuBarIcon)
            .flatMap(MenuBarIconStyle.resolve(rawValue:)) ?? Defaults.selectedMenuBarIcon
        self.customMenuBarIconSource = MenuBarCustomIconSource.decode(
            fromStorageString: defaults.string(forKey: Keys.customMenuBarIconSource)
        )
        self.customMenuBarIconTemplate = Self.read(
            Keys.customMenuBarIconTemplate,
            from: defaults,
            default: Defaults.customMenuBarIconTemplate
        )
        self.cleanModeCompletedCount = max(0, Self.read(Keys.cleanModeCompletedCount, from: defaults, default: Defaults.cleanModeCompletedCount))
        self.dockPreviewActionCount = max(0, Self.read(Keys.dockPreviewActionCount, from: defaults, default: Defaults.dockPreviewActionCount))

        let storedPinCount = max(0, Self.read(Keys.pinCount, from: defaults, default: Defaults.pinCount))
        let storedLegacyPinCount = max(0, Self.read(Keys.legacyPinCount, from: defaults, default: 0))
        let migratedPinCount = max(storedPinCount, storedLegacyPinCount)
        self.pinCount = migratedPinCount
        if storedPinCount < migratedPinCount {
            defaults.set(migratedPinCount, forKey: Keys.pinCount)
        }

        self.activeDayKeys = Self.readSortedUnique(Keys.activeDayKeys, from: defaults)
        self.hasSwitchedDockFlowStyle = Self.read(Keys.hasSwitchedDockFlowStyle, from: defaults, default: Defaults.hasSwitchedDockFlowStyle)
        self.hasCustomizedShortcut = Self.read(Keys.hasCustomizedShortcut, from: defaults, default: false)
        self.lateNightDayKeys = Self.readSortedUnique(Keys.lateNightDayKeys, from: defaults)
        self.earlyMorningDayKeys = Self.readSortedUnique(Keys.earlyMorningDayKeys, from: defaults)
        self.todayInteractionDayKey = defaults.string(forKey: Keys.todayInteractionDayKey) ?? ""
        let storedTodayCount = max(0, Self.read(Keys.todayInteractionCount, from: defaults, default: 0))
        self.todayInteractionCount = storedTodayCount
        self.maxDailyInteractionCount = max(storedTodayCount, max(0, Self.read(Keys.maxDailyInteractionCount, from: defaults, default: 0)))
        if let storedFastest = defaults.object(forKey: Keys.fastestCleanUnlockSeconds) as? Double, storedFastest > 0 {
            self.fastestCleanUnlockSeconds = storedFastest
        } else {
            self.fastestCleanUnlockSeconds = nil
        }
        self.longestCleanSessionSeconds = max(0, Self.read(Keys.longestCleanSessionSeconds, from: defaults, default: 0.0))
        self.maxObservedWindowCount = max(0, Self.read(Keys.maxObservedWindowCount, from: defaults, default: 0))
        self.peakChipTemperatureCelsius = max(0, Self.read(Keys.peakChipTemperatureCelsius, from: defaults, default: 0.0))
        self.hasUnlockedCoolCalm = Self.read(Keys.hasUnlockedCoolCalm, from: defaults, default: false)
        self.hasExperiencedMemoryPressure = Self.read(Keys.hasExperiencedMemoryPressure, from: defaults, default: false)
        self.hasExportedMultiToolAnnotation = Self.read(Keys.hasExportedMultiToolAnnotation, from: defaults, default: false)
        self.experiencedDockFlowThemes = Self.readSortedUnique(Keys.experiencedDockFlowThemes, from: defaults)
        self.unlockAllIconsOverride = Self.read(Keys.unlockAllIconsOverride, from: defaults, default: Defaults.unlockAllIconsOverride)
        self.monitorRefreshInterval = Self.sanitizeMonitorRefreshInterval(
            Self.read(Keys.monitorRefreshInterval, from: defaults, default: Defaults.monitorRefreshInterval)
        )
        self.isScreenshotEnabled = Self.read(Keys.isScreenshotEnabled, from: defaults, default: Defaults.isScreenshotEnabled)
        self.screenshotAfterCaptureAction = Self.readEnum(Keys.screenshotAfterCaptureAction, from: defaults, default: Defaults.screenshotAfterCaptureAction)
        self.screenshotAutoCopyToClipboard = Self.read(Keys.screenshotAutoCopyToClipboard, from: defaults, default: Defaults.screenshotAutoCopyToClipboard)

        let storedIncludeBackdrop = defaults.object(forKey: Keys.screenshotIncludeBackdropByDefault) as? Bool
        let storedBackdropStyle = defaults.string(forKey: Keys.screenshotDefaultBackdrop)
            .flatMap(ScreenshotBackdropStyle.init(rawValue:))

        if let storedBackdropStyle, storedBackdropStyle != .none {
            self.screenshotDefaultBackdrop = storedBackdropStyle
            self.screenshotIncludeBackdropByDefault = true
        } else if storedIncludeBackdrop == true {
            self.screenshotDefaultBackdrop = .oceanGlass
            self.screenshotIncludeBackdropByDefault = true
        } else {
            self.screenshotDefaultBackdrop = Defaults.screenshotDefaultBackdrop
            self.screenshotIncludeBackdropByDefault = Defaults.screenshotIncludeBackdropByDefault
        }

        self.screenshotPlayShutterSound = Self.read(Keys.screenshotPlayShutterSound, from: defaults, default: Defaults.screenshotPlayShutterSound)
        self.customShutterSoundFileName = defaults.string(forKey: Keys.customShutterSoundFileName)
        self.customShutterSoundDisplayName = defaults.string(forKey: Keys.customShutterSoundDisplayName)
        self.screenshotSoundEffect = defaults.string(forKey: Keys.screenshotSoundEffect)
            .map(ScreenshotSoundEffect.resolve(rawValue:)) ?? Defaults.screenshotSoundEffect
        self.screenshotShowMagnifierLoupe = Self.read(Keys.screenshotShowMagnifierLoupe, from: defaults, default: Defaults.screenshotShowMagnifierLoupe)
        let persistedShotCount = (defaults.object(forKey: Keys.screenshotCount) as? Int)
            ?? (defaults.object(forKey: Keys.screenshotCaptureCount) as? Int)
            ?? Defaults.screenshotCount
        self.screenshotCount = max(0, persistedShotCount)
        self.screenshotInteractiveShortcut = Self.readShortcut(Keys.screenshotInteractiveShortcut, from: defaults, default: Defaults.screenshotInteractiveShortcut)
        self.screenshotFullScreenShortcut = Self.readShortcut(Keys.screenshotFullScreenShortcut, from: defaults, default: Defaults.screenshotFullScreenShortcut)
        self.screenshotDelayedShortcut = Self.readShortcut(Keys.screenshotDelayedShortcut, from: defaults, default: Defaults.screenshotDelayedShortcut)
        self.screenshotClipboardShortcut = Self.readShortcut(Keys.screenshotClipboardShortcut, from: defaults, default: Defaults.screenshotClipboardShortcut)
        self.liquidGlassFlowTheme = Self.readEnum(Keys.liquidGlassFlowTheme, from: defaults, default: Defaults.liquidGlassFlowTheme)
        let storedSpeed = Self.read(Keys.flowAnimationSpeed, from: defaults, default: Defaults.flowAnimationSpeed)
        self.flowAnimationSpeed = min(max(storedSpeed, 1.2), 6.0)
        self.isDockFlowEffectEnabled = Self.read(Keys.isDockFlowEffectEnabled, from: defaults, default: Defaults.isDockFlowEffectEnabled)
        // Seed initial experienced Dock flow theme without prematurely firing switch easter egg.
        if self.experiencedDockFlowThemes.isEmpty {
            self.experiencedDockFlowThemes = [self.liquidGlassFlowTheme.rawValue]
            defaults.set(self.experiencedDockFlowThemes, forKey: Keys.experiencedDockFlowThemes)
        }
        // Seamless legacy migration: if an existing user already customized Dock flow theme or pure glass, honor the easter egg.
        if !self.hasSwitchedDockFlowStyle
            && (self.liquidGlassFlowTheme != Defaults.liquidGlassFlowTheme || self.isDockFlowEffectEnabled != Defaults.isDockFlowEffectEnabled) {
            self.hasSwitchedDockFlowStyle = true
            defaults.set(true, forKey: Keys.hasSwitchedDockFlowStyle)
        }
        // First use counts as Day 1 immediately.
        if let initialDate {
            let todayKey = Self.calendarDayKey(for: initialDate, calendar: calendar)
            if !self.activeDayKeys.contains(todayKey) {
                self.activeDayKeys.append(todayKey)
                self.activeDayKeys.sort()
                defaults.set(self.activeDayKeys, forKey: Keys.activeDayKeys)
            }
        }
        // Crucial: app launch must NEVER auto-engage Clean Mode.
        self.isCleanModeEngaged = false

        // Snapshot already-unlocked icons at startup so historical unlocks never spam fresh toast banners on relaunch.
        let storedAnnounced = Set(defaults.stringArray(forKey: Keys.announcedUnlockedIconIDs) ?? [])
        var baselineAnnounced = storedAnnounced
        for style in MenuBarIconStyle.allCases where self.isIconUnlockedIgnoringOverride(style) {
            baselineAnnounced.insert(style.rawValue)
        }
        self.announcedUnlockedIconIDs = baselineAnnounced
        defaults.set(Array(baselineAnnounced).sorted(), forKey: Keys.announcedUnlockedIconIDs)
        self.isFinishingInit = false

        // Ensure persisted menu bar icon is legitimately unlocked (fallback to .starRing otherwise).
        if !isIconUnlocked(selectedMenuBarIcon) {
            self.selectedMenuBarIcon = .starRing
            defaults.set(MenuBarIconStyle.starRing.rawValue, forKey: Keys.selectedMenuBarIcon)
        }
    }

    // MARK: - Explicit Clean Mode Actions

    @discardableResult
    public func engageCleanMode() -> Bool {
        guard isCleanModeFeatureEnabled else { return false }
        isCleanModeEngaged = true
        return true
    }

    public func disengageCleanMode() {
        let wasEngaged = isCleanModeEngaged
        isCleanModeEngaged = false
        if wasEngaged {
            recordCleanModeCompleted()
        }
    }

    // MARK: - Screenshot Shortcut Accessors & Reset

    public func shortcut(for mode: ScreenshotCaptureMode) -> CustomKeyboardShortcut {
        switch mode {
        case .interactive:
            return screenshotInteractiveShortcut
        case .fullScreen:
            return screenshotFullScreenShortcut
        case .delayed3s:
            return screenshotDelayedShortcut
        case .clipboard:
            return screenshotClipboardShortcut
        }
    }

    public func setShortcut(_ shortcut: CustomKeyboardShortcut, for mode: ScreenshotCaptureMode) {
        switch mode {
        case .interactive:
            screenshotInteractiveShortcut = shortcut
        case .fullScreen:
            screenshotFullScreenShortcut = shortcut
        case .delayed3s:
            screenshotDelayedShortcut = shortcut
        case .clipboard:
            screenshotClipboardShortcut = shortcut
        }
        if !hasCustomizedShortcut && shortcut != Self.defaultShortcut(for: mode) {
            hasCustomizedShortcut = true
            checkAndNotifyNewUnlocks()
        }
    }

    public static func defaultShortcut(for mode: ScreenshotCaptureMode) -> CustomKeyboardShortcut {
        switch mode {
        case .interactive:
            return Defaults.screenshotInteractiveShortcut
        case .fullScreen:
            return Defaults.screenshotFullScreenShortcut
        case .delayed3s:
            return Defaults.screenshotDelayedShortcut
        case .clipboard:
            return Defaults.screenshotClipboardShortcut
        }
    }

    public func resetScreenshotShortcutsToDefaults() {
        screenshotInteractiveShortcut = Defaults.screenshotInteractiveShortcut
        screenshotFullScreenShortcut = Defaults.screenshotFullScreenShortcut
        screenshotDelayedShortcut = Defaults.screenshotDelayedShortcut
        screenshotClipboardShortcut = Defaults.screenshotClipboardShortcut
    }

    // MARK: - Computed Helpers & Validation

    public var hasVisibleMenuBarMetrics: Bool {
        isSystemMonitorEnabled
            && menuBarDisplayStyle != .iconOnly
            && (showCPUInMenuBar || showGPUInMenuBar || showTemperatureInMenuBar || showMemoryInMenuBar || showMemoryPressureInMenuBar)
    }

    public func resetToDefaults() {
        isCleanModeEngaged = false
        isCleanModeFeatureEnabled = Defaults.isCleanModeFeatureEnabled
        cleanModeUnlockTapCount = Defaults.cleanModeUnlockTapCount
        cleanModeUnlockTimeWindow = Defaults.cleanModeUnlockTimeWindow
        isDockPreviewEnabled = Defaults.isDockPreviewEnabled
        isDockHoverTriggerEnabled = Defaults.isDockHoverTriggerEnabled
        dockPreviewHoverDelay = Defaults.dockPreviewHoverDelay
        isSystemMonitorEnabled = Defaults.isSystemMonitorEnabled
        menuBarDisplayStyle = Defaults.menuBarDisplayStyle
        showCPUInMenuBar = Defaults.showCPUInMenuBar
        showGPUInMenuBar = Defaults.showGPUInMenuBar
        showTemperatureInMenuBar = Defaults.showTemperatureInMenuBar
        showMemoryInMenuBar = Defaults.showMemoryInMenuBar
        showMemoryPressureInMenuBar = Defaults.showMemoryPressureInMenuBar
        showIconInMenuBar = Defaults.showIconInMenuBar
        isMenuBarHidden = Defaults.isMenuBarHidden
        selectedMenuBarIcon = Defaults.selectedMenuBarIcon
        customMenuBarIconSource = Defaults.customMenuBarIconSource
        customMenuBarIconTemplate = Defaults.customMenuBarIconTemplate
        monitorRefreshInterval = Defaults.monitorRefreshInterval
        isScreenshotEnabled = Defaults.isScreenshotEnabled
        screenshotAfterCaptureAction = Defaults.screenshotAfterCaptureAction
        screenshotAutoCopyToClipboard = Defaults.screenshotAutoCopyToClipboard
        screenshotDefaultBackdrop = Defaults.screenshotDefaultBackdrop
        screenshotIncludeBackdropByDefault = Defaults.screenshotIncludeBackdropByDefault
        screenshotPlayShutterSound = Defaults.screenshotPlayShutterSound
        screenshotSoundEffect = Defaults.screenshotSoundEffect
        customShutterSoundFileName = nil
        customShutterSoundDisplayName = nil
        ShutterSoundEngine.shared.invalidateCustomSoundCache()
        screenshotShowMagnifierLoupe = Defaults.screenshotShowMagnifierLoupe
        liquidGlassFlowTheme = Defaults.liquidGlassFlowTheme
        flowAnimationSpeed = Defaults.flowAnimationSpeed
        isDockFlowEffectEnabled = Defaults.isDockFlowEffectEnabled
        resetScreenshotShortcutsToDefaults()
    }

    public static func sanitizeUnlockTapCount(_ count: Int) -> Int {
        // Fixed at 6 taps per design specification.
        Defaults.cleanModeUnlockTapCount
    }

    public static func sanitizeUnlockTimeWindow(_ seconds: Double) -> Double {
        min(max(seconds, 0.8), 5.0)
    }

    public static func sanitizeHoverDelay(_ seconds: Double) -> Double {
        min(max(seconds, 0.05), 1.5)
    }

    public static func sanitizeMonitorRefreshInterval(_ seconds: Double) -> Double {
        min(max(seconds, 1.0), 10.0)
    }
}
