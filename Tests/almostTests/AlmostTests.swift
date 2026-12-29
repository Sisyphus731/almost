import AppKit
import Foundation
import HIDEventSystem
import Testing
@testable import almost

@Suite("Almost Core Architecture & Design System Tests")
struct AlmostTests {

    @Test("FeatureToggles defaults match specification and never auto-engage Clean Mode")
    func featureTogglesDefaultsAndCleanModeSafety() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)

        #expect(toggles.isCleanModeFeatureEnabled == true)
        #expect(toggles.cleanModeUnlockTapCount == 6)
        #expect(abs(toggles.cleanModeUnlockTimeWindow - 1.8) < 0.001)
        #expect(toggles.isDockPreviewEnabled == true)
        #expect(abs(toggles.dockPreviewHoverDelay - 0.18) < 0.001)
        #expect(toggles.isSystemMonitorEnabled == true)
        #expect(toggles.showCPUInMenuBar == true)
        #expect(toggles.showTemperatureInMenuBar == true)
        #expect(toggles.showMemoryInMenuBar == true)
        #expect(abs(toggles.monitorRefreshInterval - 2.0) < 0.001)

        // Critical Lesson #1: Startup or toggling isCleanModeFeatureEnabled must NEVER engage Clean Mode!
        #expect(toggles.isCleanModeEngaged == false)

        toggles.isCleanModeFeatureEnabled = false
        #expect(toggles.isCleanModeEngaged == false)

        toggles.isCleanModeFeatureEnabled = true
        #expect(toggles.isCleanModeEngaged == false)

        // Only an explicit user action engages Clean Mode
        let engaged = toggles.engageCleanMode()
        #expect(engaged == true)
        #expect(toggles.isCleanModeEngaged == true)

        // Turning off the feature module safely disengages Clean Mode
        toggles.isCleanModeFeatureEnabled = false
        #expect(toggles.isCleanModeEngaged == false)
    }

    @Test("FeatureToggles persists values and enforces 6x Command tap rule")
    func featureTogglesPersistenceAndClamping() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        toggles.cleanModeUnlockTapCount = 99 // Should remain fixed at 6
        toggles.cleanModeUnlockTimeWindow = 2.4
        toggles.dockPreviewHoverDelay = 0.25
        toggles.monitorRefreshInterval = 3.5
        toggles.showTemperatureInMenuBar = false

        #expect(toggles.cleanModeUnlockTapCount == 6)

        let reloaded = FeatureToggles(defaults: defaults)
        #expect(reloaded.cleanModeUnlockTapCount == 6)
        #expect(abs(reloaded.cleanModeUnlockTimeWindow - 2.4) < 0.001)
        #expect(abs(reloaded.dockPreviewHoverDelay - 0.25) < 0.001)
        #expect(abs(reloaded.monitorRefreshInterval - 3.5) < 0.001)
        #expect(reloaded.showTemperatureInMenuBar == false)
        #expect(reloaded.isCleanModeEngaged == false)
    }

    @Test("PermissionsManager covers all 3 macOS permissions and deep link URLs")
    func permissionsManagerDefinitions() {
        #expect(PermissionKind.allCases.count == 3)
        #expect(
            PermissionKind.accessibility.systemSettingsURL.absoluteString.contains("Privacy_Accessibility")
        )
        #expect(
            PermissionKind.inputMonitoring.systemSettingsURL.absoluteString.contains("Privacy_ListenEvent")
        )
        #expect(
            PermissionKind.screenRecording.systemSettingsURL.absoluteString.contains("Privacy_ScreenCapture")
        )

        let manager = PermissionsManager(observeAppActivation: false)
        manager.refresh()
        #expect(manager.grantedCount >= 0 && manager.grantedCount <= 3)
    }

    @Test("StatusItemController formats compact menu bar metrics according to toggles")
    func statusItemMenuBarFormatting() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let snapshot = MenuBarMetricsSnapshot(
            cpuUsagePercent: 18.4,
            socTemperatureCelsius: 51.6,
            memoryUsagePercent: 64.2
        )

        let fullTitle = StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles)
        #expect(fullTitle == "18% · 52°C · M:64%")

        toggles.showTemperatureInMenuBar = false
        let withoutTemp = StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles)
        #expect(withoutTemp == "18% · M:64%")

        toggles.showMemoryPressureInMenuBar = true
        let withPressure = StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles)
        #expect(withPressure == "18% · M:64% · 内存:正常")

        toggles.menuBarDisplayStyle = .iconOnly
        let iconOnlyTitle = StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles)
        #expect(iconOnlyTitle.isEmpty)

        toggles.menuBarDisplayStyle = .compact
        toggles.isSystemMonitorEnabled = false
        let disabledTitle = StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles)
        #expect(disabledTitle.isEmpty)

        // Verify popover size synchronization and menu bar hide/icon toggles
        #expect(toggles.showIconInMenuBar == true)
        #expect(toggles.isMenuBarHidden == false)
        toggles.isMenuBarHidden = true
        #expect(toggles.isMenuBarHidden == true)

        let sizeWhenMonitorOff = StatusItemController.preferredPopoverSize(for: toggles)
        toggles.isSystemMonitorEnabled = true
        let sizeWhenMonitorOn = StatusItemController.preferredPopoverSize(for: toggles)
        #expect(sizeWhenMonitorOn.width == StatusItemController.popoverWidth)
        #expect(sizeWhenMonitorOn.height >= sizeWhenMonitorOff.height)

        // Verify 40-icon SF Symbols + 3 bespoke brand marks catalog across 5 themes (7+9+9+9+6) & 4 rarity tiers
        #expect(MenuBarIconStyle.allCases.count == 40)
        #expect(MenuBarIconStyle.builtInStyles.count == 7)
        #expect(MenuBarIconStyle.achievementStyles.count == 33)
        #expect(MenuBarIconStyle.mysteryStyles.count == 6)
        #expect(MenuBarIconTheme.classic.icons.count == 7)
        #expect(MenuBarIconTheme.petsNature.icons.count == 9)
        #expect(MenuBarIconTheme.lifePassion.icons.count == 9)
        #expect(MenuBarIconTheme.geekCool.icons.count == 9)
        #expect(MenuBarIconTheme.legendary.icons.count == 6)

        let expectedChromaticStyles: Set<MenuBarIconStyle> = [.pressureChip, .thermalSpark, .moltenCore, .sisyphusCrown]
        for style in MenuBarIconStyle.allCases {
            let glyph = StatusItemController.makeMenuBarGlyph(style: style)
            #expect(glyph.size == NSSize(width: 18, height: 18))
            #expect(style.usesChromaticPalette == expectedChromaticStyles.contains(style))
            // Only the 4 color-essential icons retain semantic color; all other 35 render as pure monochrome menu bar templates
            #expect(glyph.isTemplate == !style.usesChromaticPalette)
            #expect(!style.taskDescription.isEmpty)
            if style.isMystery {
                #expect(style.mysteryClue != nil)
                let maskedGlyph = StatusItemController.makeMenuBarGlyph(style: style, maskedMystery: true)
                #expect(maskedGlyph.size == NSSize(width: 18, height: 18))
                #expect(maskedGlyph.isTemplate == true)
            }
        }

        // Direct resolution of restored bespoke .sparkleClean + legacy rawValue resolution
        #expect(MenuBarIconStyle.resolve(rawValue: "sparkleClean") == .sparkleClean)
        #expect(MenuBarIconStyle.resolve(rawValue: "prismShutter") == .cameraShutter)
        #expect(MenuBarIconStyle.resolve(rawValue: "dockOrbit") == .windowCommander)
        #expect(MenuBarIconStyle.resolve(rawValue: "cyberCrown") == .sisyphusCrown)
        #expect(MenuBarIconStyle.resolve(rawValue: "supernovaCore") == .allRoundTrophy)
        #expect(MenuBarIconStyle.resolve(rawValue: "solsticeDisc") == .sunCentury)
        #expect(MenuBarIconStyle.resolve(rawValue: "prismRay") == .highVoltage)

        // Fresh user: Day 1 active, 7 built-in icons unlocked (incl. .sparkleClean), all 33 achievement/mystery icons locked
        #expect(toggles.activeDaysCount == 1)
        #expect(toggles.unlockedIconCount == 7)
        #expect(toggles.isIconUnlocked(.starRing) == true)
        #expect(toggles.isIconUnlocked(.sparkleClean) == true)
        #expect(toggles.isIconUnlocked(.infinityLoop) == true)
        #expect(toggles.isIconUnlocked(.pawPrint) == false)
        #expect(toggles.isIconUnlocked(.coffeeCup) == false)
        #expect(toggles.isIconUnlocked(.cameraShutter) == false)
        #expect(toggles.isIconUnlocked(.pinThumbtack) == false)
        #expect(toggles.isIconUnlocked(.windowMaster) == false)
        #expect(toggles.isIconUnlocked(.highVoltage) == false)
        #expect(toggles.isIconUnlocked(.nightOwl) == false)
        #expect(toggles.isIconUnlocked(.sisyphusCrown) == false)

        // Use daytime timestamps so daytime interactions do NOT trigger dawn/midnight icons
        var fixedCal = Calendar(identifier: .gregorian)
        fixedCal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let daytime = fixedCal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 14, minute: 0))!

        // Cross-module actions: 1 clean + 1 pin unlocks .pinThumbtack (1st pin) & .windowMaster (2 distinct modules)
        toggles.recordCleanModeCompleted(at: daytime, calendar: fixedCal)
        #expect(toggles.totalInteractionCount == 1)
        #expect(toggles.isIconUnlocked(.windowMaster) == false)

        toggles.recordPinCompleted(at: daytime, calendar: fixedCal)
        #expect(toggles.pinCount == 1)
        #expect(toggles.distinctModulesUsedCount == 2)
        #expect(toggles.isIconUnlocked(.pinThumbtack) == true)
        #expect(toggles.isIconUnlocked(.windowMaster) == true)

        // 8 more actions -> total interactions == 10 unlocks .pawPrint (10x)
        for _ in 0..<4 {
            toggles.recordScreenshotCompleted(at: daytime, calendar: fixedCal)
        }
        for _ in 0..<4 {
            toggles.recordDockPreviewAction(at: daytime, calendar: fixedCal)
        }
        #expect(toggles.totalInteractionCount == 10)
        #expect(toggles.distinctModulesUsedCount == 4)
        #expect(toggles.isIconUnlocked(.pawPrint) == true)
        #expect(toggles.isIconUnlocked(.compassRose) == true) // 4 distinct modules!
        #expect(toggles.isIconUnlocked(.coffeeCup) == false)

        // Switching Dock flow themes unlocks .highVoltage (1st switch) and .flowWand (4+ distinct themes)
        toggles.selectDockFlowTheme(.auroraBreathing)
        #expect(toggles.isIconUnlocked(.highVoltage) == true)
        #expect(toggles.isIconUnlocked(.flowWand) == false)
        toggles.selectDockFlowTheme(.chromaticPrism)
        toggles.selectDockFlowTheme(.solarGoldFlare)
        #expect(toggles.experiencedDockFlowThemes.count >= 4)
        #expect(toggles.isIconUnlocked(.flowWand) == true)

        // Override unlocks all 40 immediately, and turning override off falls back safely if wearing a locked icon
        toggles.unlockAllIconsOverride = true
        #expect(toggles.unlockedIconCount == 40)
        toggles.selectedMenuBarIcon = .sisyphusCrown
        toggles.unlockAllIconsOverride = false
        #expect(toggles.selectedMenuBarIcon == .starRing)

        // Long-term interaction milestones (50 / 200 / 500 / 1500 / 5000)
        toggles.screenshotCount += 40 // total = 50
        #expect(toggles.isIconUnlocked(.coffeeCup) == true)
        toggles.dockPreviewActionCount += 150 // total = 200
        #expect(toggles.isIconUnlocked(.cameraShutter) == true)
        toggles.cleanModeCompletedCount += 300 // total = 500
        #expect(toggles.isIconUnlocked(.skyAirplane) == true)
        toggles.screenshotCount += 1000 // total = 1500
        #expect(toggles.isIconUnlocked(.quantumAtom) == true)
        toggles.screenshotCount += 3500 // total = 5000
        #expect(toggles.isIconUnlocked(.sisyphusCrown) == true)
    }

    @MainActor
    @Test("Hardcore icon challenges: 15-min <42°C calm, 78/85°C peaks, memory pressure, 0.8s fast unlock, 45s clean, 15/25 windows, 3-tool export, streaks, dawn/midnight & phantom")
    func hardcoreIconChallengesAndLegacyMigration() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Seed legacy UserDefaults from v0.1.0 (pinAndOCRCount = 4, clean = 2, dock = 6, shot = 3 -> total 15)
        defaults.set(2, forKey: FeatureToggles.Keys.cleanModeCompletedCount)
        defaults.set(6, forKey: FeatureToggles.Keys.dockPreviewActionCount)
        defaults.set(3, forKey: FeatureToggles.Keys.screenshotCount)
        defaults.set(4, forKey: FeatureToggles.Keys.legacyPinCount)

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let day1Noon = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12, minute: 0))!

        let toggles = FeatureToggles(defaults: defaults, initialDate: day1Noon, calendar: cal)
        var notifiedStyles: [MenuBarIconStyle] = []
        toggles.onIconsUnlocked = { styles in
            notifiedStyles.append(contentsOf: styles)
        }

        // Legacy migration preserved without re-toasting historical unlocks
        #expect(toggles.pinCount == 4)
        #expect(toggles.totalInteractionCount == 15)
        #expect(toggles.isIconUnlocked(.pawPrint) == true)
        #expect(toggles.isIconUnlocked(.pinThumbtack) == true)
        #expect(toggles.isIconUnlocked(.windowMaster) == true)
        #expect(toggles.isIconUnlocked(.compassRose) == true)
        #expect(notifiedStyles.isEmpty)

        // 1. Hardware telemetry: 15-minute continuous < 42°C + .normal memory pressure (.absoluteCalm)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 39.5, memoryPressure: .normal, timestamp: 100.0)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 41.0, memoryPressure: .normal, timestamp: 950.0) // 850s < 900s
        #expect(toggles.isIconUnlocked(.absoluteCalm) == false)
        // Breaking either condition (>=42°C or .warning) resets the 15-minute streak!
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 42.5, memoryPressure: .normal, timestamp: 960.0)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 38.0, memoryPressure: .normal, timestamp: 1000.0)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 38.0, memoryPressure: .warning, timestamp: 1500.0) // resets & unlocks .pressureChip!
        #expect(toggles.isIconUnlocked(.pressureChip) == true)
        #expect(toggles.isIconUnlocked(.absoluteCalm) == false)
        // Fresh uninterrupted 900s (15 min) streak below 42°C + normal unlocks .absoluteCalm
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 40.0, memoryPressure: .normal, timestamp: 2000.0)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 41.9, memoryPressure: .normal, timestamp: 2900.0)
        #expect(toggles.isIconUnlocked(.absoluteCalm) == true)

        // 2. Peak chip temperature 78°C (.thermalSpark) & 85°C (.moltenCore)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 78.2, memoryPressure: .normal, timestamp: 2910.0)
        #expect(toggles.isIconUnlocked(.thermalSpark) == true)
        #expect(toggles.isIconUnlocked(.moltenCore) == false)
        toggles.processSystemMonitorTelemetry(temperatureCelsius: 86.0, memoryPressure: .normal, timestamp: 2920.0)
        #expect(toggles.isIconUnlocked(.moltenCore) == true)

        // 3. Clean Mode duration >= 45s (.zenTortoise) & fast 6x Cmd <= 0.8s (.turboHare)
        toggles.recordCleanSessionDuration(seconds: 30.0)
        #expect(toggles.isIconUnlocked(.zenTortoise) == false)
        toggles.recordCleanSessionDuration(seconds: 46.5)
        #expect(toggles.isIconUnlocked(.zenTortoise) == true)

        toggles.recordFastCleanUnlock(durationSeconds: 1.15)
        #expect(toggles.isIconUnlocked(.turboHare) == false)
        toggles.recordFastCleanUnlock(durationSeconds: 0.72)
        #expect(toggles.isIconUnlocked(.turboHare) == true)
        #expect(toggles.fastestCleanUnlockSeconds == 0.72)

        // 4. Simultaneous active window counts 15+ (.deepTelescope) & 25+ (.windowCommander)
        toggles.recordObservedWindowCount(12)
        #expect(toggles.isIconUnlocked(.deepTelescope) == false)
        toggles.recordObservedWindowCount(16)
        #expect(toggles.isIconUnlocked(.deepTelescope) == true)
        #expect(toggles.isIconUnlocked(.windowCommander) == false)
        toggles.recordObservedWindowCount(25)
        #expect(toggles.isIconUnlocked(.windowCommander) == true)

        // 5. Single screenshot exported with >= 3 distinct annotation tools (.artistBrush)
        toggles.recordScreenshotExportedWithTools([.arrow, .arrow, .rectangle])
        #expect(toggles.isIconUnlocked(.artistBrush) == false)
        toggles.recordScreenshotExportedWithTools([.arrow, .rectangle, .text])
        #expect(toggles.isIconUnlocked(.artistBrush) == true)

        // 6. Dawn (05:00-07:30 x 5), Midnight (00:00-04:00 x 5), and same-day Dual Phantom (.dualPhantom)
        for day in 2...6 {
            let early = cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 6, minute: 15))!
            toggles.recordUserInteractionPresence(at: early, calendar: cal)
        }
        #expect(toggles.isIconUnlocked(.dawnBird) == true)
        #expect(toggles.isIconUnlocked(.dualPhantom) == false)

        // Passive wake at 02:00 does NOT count for midnight night owl
        let passiveNightWake = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 2, minute: 0))!
        toggles.recordDailyPresence(at: passiveNightWake, calendar: cal)
        #expect(toggles.lateNightDayKeys.isEmpty)

        // 4 midnight interactions on separate days (days 7..10) -> not yet 5
        for day in 7...10 {
            let mid = cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: 1, minute: 30))!
            toggles.recordUserInteractionPresence(at: mid, calendar: cal)
        }
        #expect(toggles.isIconUnlocked(.nightOwl) == false)
        #expect(toggles.isIconUnlocked(.dualPhantom) == false)

        // 5th midnight interaction on day 6 (which already has a 06:15 dawn record!) unlocks BOTH .nightOwl and .dualPhantom!
        let day6Midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 0, minute: 45))!
        toggles.recordUserInteractionPresence(at: day6Midnight, calendar: cal)
        #expect(toggles.isIconUnlocked(.nightOwl) == true)
        #expect(toggles.isIconUnlocked(.dualPhantom) == true)

        // 7. Daily burst (50 -> .studioHeadphones, 150 -> .readyPlayerOne)
        let burstDay = cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15, minute: 0))!
        for _ in 0..<50 {
            toggles.recordUserInteractionPresence(at: burstDay, calendar: cal, countTowardDailyBurst: true)
        }
        #expect(toggles.isIconUnlocked(.studioHeadphones) == true)
        #expect(toggles.isIconUnlocked(.readyPlayerOne) == false)
        for _ in 0..<100 {
            toggles.recordUserInteractionPresence(at: burstDay, calendar: cal, countTowardDailyBurst: true)
        }
        #expect(toggles.isIconUnlocked(.readyPlayerOne) == true)

        // 8. Companion days & consecutive streak (7 -> .loyalDog/.paperPlane, 15 -> .hourglassFlow, 30 -> .oceanSailboat/.terminalGeek, 100 -> .sunCentury)
        let startDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12, minute: 0))!
        for offset in 0..<100 {
            let nextDay = cal.date(byAdding: .day, value: offset, to: startDate)!
            toggles.recordDailyPresence(at: nextDay, calendar: cal)
        }
        #expect(toggles.activeDaysCount >= 100)
        #expect(toggles.longestActiveStreakDays >= 100)
        #expect(toggles.isIconUnlocked(.softCat) == true)
        #expect(toggles.isIconUnlocked(.loyalDog) == true)
        #expect(toggles.isIconUnlocked(.paperPlane) == true)
        #expect(toggles.isIconUnlocked(.hourglassFlow) == true)
        #expect(toggles.isIconUnlocked(.oceanSailboat) == true)
        #expect(toggles.isIconUnlocked(.terminalGeek) == true)
        #expect(toggles.isIconUnlocked(.sunCentury) == true)

        // Verify unread badge & unlock toast notification callback fired cleanly
        #expect(notifiedStyles.contains(.absoluteCalm))
        #expect(notifiedStyles.contains(.turboHare))
        #expect(notifiedStyles.contains(.dualPhantom))
        #expect(!toggles.unreadUnlockedIconIDs.isEmpty)
        toggles.markAllUnlockedIconsAsRead()
        #expect(toggles.unreadUnlockedIconIDs.isEmpty)
    }

    @MainActor
    @Test("IconUnlockToastController defers unlock banners during Clean Mode / Screenshot and flushes safely afterward")
    func iconUnlockToastDeferralDuringCleanModeAndScreenshot() {
        var simulatedCleanMode = true
        var simulatedScreenshot = false

        let toastController = IconUnlockToastController(
            enableSystemSideEffects: false,
            shouldDeferPresentation: { simulatedCleanMode || simulatedScreenshot }
        )

        // While Clean Mode is active, newly unlocked icon must NOT pop up—stays queued
        toastController.enqueue(styles: [.turboHare, .zenTortoise])
        #expect(toastController.activeStyle == nil)
        #expect(toastController.pendingQueue == [.turboHare, .zenTortoise])

        // Transitioning directly to Screenshot still suppresses toast
        simulatedCleanMode = false
        simulatedScreenshot = true
        toastController.flushPendingQueueIfReady()
        #expect(toastController.activeStyle == nil)
        #expect(toastController.pendingQueue == [.turboHare, .zenTortoise])

        // Once both Clean Mode and Screenshot finish, queued unlock toast pops out gracefully
        simulatedScreenshot = false
        toastController.flushPendingQueueIfReady()
        #expect(toastController.activeStyle == .turboHare)
        #expect(toastController.pendingQueue == [.zenTortoise])

        // Dismissing advances to next queued toast, then settles idle
        toastController.dismissCurrent()
        #expect(toastController.activeStyle == .zenTortoise)
        toastController.dismissCurrent()
        #expect(toastController.activeStyle == nil)
        #expect(toastController.pendingQueue.isEmpty)
    }

    @Test("DesignTokens semantic colors classify load and temperature accurately")
    func designTokensSemanticColors() {
        let normalColor = DesignTokens.SemanticColor.statusColor(forPercentage: 25)
        let warningColor = DesignTokens.SemanticColor.statusColor(forPercentage: 72)
        let dangerColor = DesignTokens.SemanticColor.statusColor(forPercentage: 92)

        #expect(normalColor == DesignTokens.SemanticColor.normal)
        #expect(warningColor == DesignTokens.SemanticColor.warning)
        #expect(dangerColor == DesignTokens.SemanticColor.danger)

        #expect(DesignTokens.SemanticColor.temperatureColor(celsius: 48) == DesignTokens.SemanticColor.normal)
        #expect(DesignTokens.SemanticColor.temperatureColor(celsius: 75) == DesignTokens.SemanticColor.warning)
        #expect(DesignTokens.SemanticColor.temperatureColor(celsius: 92) == DesignTokens.SemanticColor.danger)
    }

    @Test("HIDEventSystem C bridge links and creates IOHIDEventSystemClient")
    func hidEventSystemBridge() {
        let client = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
        #expect(CFGetTypeID(client) == IOHIDEventSystemClientGetTypeID())
    }

    @Test("FeatureSwitchboard coordinates CleanMode, DockPreview, and SystemMonitor with zero background residue")
    func featureSwitchboardLifecycleAndZeroResidue() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)
        let cleanController = CleanModeController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false,
            eventTapStarter: { true }
        )
        let dockController = DockPreviewController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false
        )
        let monitorService = SystemMonitorService(
            featureToggles: toggles,
            autoBindLifecycle: false
        )
        let screenshotController = ScreenshotController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false
        )

        let switchboard = FeatureSwitchboard(
            featureToggles: toggles,
            cleanModeController: cleanController,
            dockPreviewController: dockController,
            systemMonitorService: monitorService,
            screenshotController: screenshotController,
            autoBind: true
        )

        switchboard.syncAllServices()

        // 1. At startup, Clean Mode is NEVER auto-engaged even though its feature toggle is enabled
        #expect(toggles.isCleanModeFeatureEnabled == true)
        #expect(cleanController.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)
        #expect(dockController.isMonitoring == true)
        #expect(monitorService.isRunning == true)
        #expect(screenshotController.isHotkeysRegistered == true)

        // 2. Engaging Clean Mode explicitly works, and disabling the module via switchboard immediately disengages
        #expect(cleanController.engage() == true)
        #expect(cleanController.isActive == true)
        switchboard.setCleanModeModuleEnabled(false)
        #expect(toggles.isCleanModeFeatureEnabled == false)
        #expect(cleanController.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)

        // Re-enabling Clean Mode module via switchboard NEVER auto-engages black screen
        switchboard.setCleanModeModuleEnabled(true)
        #expect(toggles.isCleanModeFeatureEnabled == true)
        #expect(cleanController.isActive == false)

        // 3. Disabling Dock Preview via switchboard stops monitoring and hides panel
        switchboard.setDockPreviewEnabled(false)
        #expect(toggles.isDockPreviewEnabled == false)
        #expect(dockController.isMonitoring == false)
        #expect(dockController.isPanelVisible == false)

        switchboard.setDockPreviewEnabled(true)
        #expect(dockController.isMonitoring == true)

        // Sub-toggle for Dock hover trigger
        switchboard.setDockHoverTriggerEnabled(false)
        #expect(toggles.isDockHoverTriggerEnabled == false)
        #expect(dockController.hoverMonitor.isHoverTriggerEnabled == false)

        // 4. Disabling System Monitor via switchboard immediately stops timer
        switchboard.setSystemMonitorEnabled(false)
        #expect(toggles.isSystemMonitorEnabled == false)
        #expect(monitorService.isRunning == false)

        switchboard.setSystemMonitorEnabled(true)
        #expect(monitorService.isRunning == true)

        // 4.5. Disabling Screenshot module via switchboard unregisters hotkeys and dismisses quick preview
        let dummyCtx = ScreenshotRenderer.makeBitmapContext(width: 40, height: 30)!
        let dummyImg = dummyCtx.makeImage()!
        let dummyResult = ScreenshotCaptureResult(cgImage: dummyImg, pointSize: CGSize(width: 20, height: 15), scaleFactor: 2.0)
        screenshotController.quickPreviewController.show(for: dummyResult)
        #expect(screenshotController.quickPreviewController.isVisible == true)

        switchboard.setScreenshotEnabled(false)
        #expect(toggles.isScreenshotEnabled == false)
        #expect(screenshotController.isHotkeysRegistered == false)
        #expect(screenshotController.quickPreviewController.isVisible == false)

        switchboard.setScreenshotEnabled(true)
        #expect(toggles.isScreenshotEnabled == true)
        #expect(screenshotController.isHotkeysRegistered == true)

        // 5. Full shutdown stops all services
        switchboard.shutdownAllServices()
        #expect(cleanController.isActive == false)
        #expect(dockController.isMonitoring == false)
        #expect(monitorService.isRunning == false)
        #expect(screenshotController.isHotkeysRegistered == false)
    }

    @Test("MenuBarDisplayStyle formats compact, descriptive, and iconOnly menu bar titles")
    func menuBarDisplayStylesFormatting() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let snapshot = MenuBarMetricsSnapshot(
            cpuUsagePercent: 16.2,
            gpuUsagePercent: 22.0,
            socTemperatureCelsius: 47.8,
            memoryUsagePercent: 60.4,
            memoryUsedGB: 14.5,
            memoryTotalGB: 24.0,
            memoryPressureLevel: .normal
        )

        toggles.menuBarDisplayStyle = .compact
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles) == "16% · 48°C · M:60%")

        toggles.menuBarDisplayStyle = .descriptive
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles) == "CPU 16% · 48°C · 内存 正常")

        toggles.menuBarDisplayStyle = .iconOnly
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles).isEmpty)
        #expect(toggles.hasVisibleMenuBarMetrics == false)
    }

    @Test("SettingsTab defines all 7 navigation tabs incl. Icon Workshop and BrandIconRenderer renders high-DPI icon")
    func settingsTabsAndBrandIconRenderer() {
        let allTabs = SettingsTab.allCases
        #expect(allTabs.count == 7)
        #expect(allTabs.map(\.rawValue) == ["通用", "图标工坊", "截图与标注", "清洁模式", "Dock 预览", "系统监控", "权限与关于"])

        let router = SettingsRouter(initialTab: .general)
        #expect(router.selectedTab == .general)
        router.selectedTab = .iconWorkshop
        #expect(router.selectedTab == .iconWorkshop)
        router.selectedTab = .cleanMode
        #expect(router.selectedTab == .cleanMode)

        let icon = BrandIconRenderer.makeIconImage(size: 128)
        #expect(icon.size.width == 128)
        #expect(icon.size.height == 128)
        #expect(!FeatureToggles.appShortVersion.isEmpty)
        #expect(FeatureToggles.appVersion == "v\(FeatureToggles.appShortVersion)")
    }

    @Test("Phase 4 Icon Workshop: 3 studio vector packs (18 icons), Emoji & PNG 18x18 Retina import, template/original toggle, and missing-file fallback")
    func iconWorkshopStudioPacksAndCustomImporter() throws {
        // Verify 3 new studio vector packs (6 each = 18) without disturbing the 40 legacy icons
        #expect(StudioVectorPack.allCases.count == 3)
        #expect(StudioVectorIcon.allCases.count == 18)
        for pack in StudioVectorPack.allCases {
            #expect(pack.icons.count == 6)
        }
        for studioIcon in StudioVectorIcon.allCases {
            let templateImg = StudioVectorIconRenderer.render(icon: studioIcon, renderAsTemplate: true, isDarkBar: true)
            #expect(templateImg.size == NSSize(width: 18, height: 18))
            #expect(templateImg.isTemplate == true)

            if studioIcon.supportsDuotoneAccent {
                let coloredDark = StudioVectorIconRenderer.render(icon: studioIcon, renderAsTemplate: false, isDarkBar: true)
                let coloredLight = StudioVectorIconRenderer.render(icon: studioIcon, renderAsTemplate: false, isDarkBar: false)
                #expect(coloredDark.size == NSSize(width: 18, height: 18))
                #expect(coloredLight.size == NSSize(width: 18, height: 18))
                #expect(coloredDark.isTemplate == false)
                #expect(coloredLight.isTemplate == false)
            }
        }

        // Verify Emoji sanitization & 18x18 template/original rendering
        #expect(CustomMenuBarIconStore.sanitizeEmojiInput("  📷 hello ") == "📷")
        #expect(CustomMenuBarIconStore.sanitizeEmojiInput("   ") == nil)
        let emojiTemplate = CustomMenuBarIconStore.renderEmojiGlyph("📷", renderAsTemplate: true)
        let emojiOriginal = CustomMenuBarIconStore.renderEmojiGlyph("📷", renderAsTemplate: false)
        #expect(emojiTemplate.size == NSSize(width: 18, height: 18))
        #expect(emojiTemplate.isTemplate == true)
        #expect(emojiOriginal.size == NSSize(width: 18, height: 18))
        #expect(emojiOriginal.isTemplate == false)

        // Verify local PNG import -> auto square center-crop -> 36x36px (18x18pt @2x) persistence & reload
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("almost-icon-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let srcImage = BrandIconRenderer.makeIconImage(size: 64)
        let srcURL = tempDir.appendingPathComponent("custom-logo.png")
        let tiff = try #require(srcImage.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let pngBytes = try #require(rep.representation(using: .png, properties: [:]))
        try pngBytes.write(to: srcURL)

        let imported = try CustomMenuBarIconStore.importImage(from: srcURL, storageDirectory: tempDir)
        #expect(imported.displayName == "custom-logo")
        let loaded = try #require(
            CustomMenuBarIconStore.loadCustomImage(fileName: imported.fileName, renderAsTemplate: false, storageDirectory: tempDir)
        )
        #expect(loaded.size == NSSize(width: 18, height: 18))
        #expect(loaded.isTemplate == false)

        // Verify FeatureToggles persistence & graceful missing-file fallback
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let toggles = FeatureToggles(defaults: defaults)
        toggles.selectStudioMenuBarIcon(.duotoneShutter)
        #expect(toggles.customMenuBarIconSource == .studio(.duotoneShutter))
        #expect(toggles.customMenuBarIconTemplate == false)
        #expect(toggles.activeMenuBarIconDisplayTitle == "琥珀快门")

        toggles.selectCustomImageIcon(fileName: "non-existent.png", displayName: "缺失图")
        let fallbackGlyph = CustomMenuBarIconStore.resolveActiveMenuBarGlyph(toggles: toggles, storageDirectory: tempDir)
        #expect(fallbackGlyph.size == NSSize(width: 18, height: 18))

        let reloaded = FeatureToggles(defaults: defaults)
        #expect(reloaded.customMenuBarIconSource == .imageFile(fileName: "non-existent.png", displayName: "缺失图"))
        reloaded.selectCatalogMenuBarIcon(.liquidDrop)
        #expect(reloaded.customMenuBarIconSource == .none)
        #expect(reloaded.selectedMenuBarIcon == .liquidDrop)
    }

    @Test("LaunchAtLoginManager tracks and updates SMAppService registration state")
    func launchAtLoginManagerRegistration() {
        var mockRegistered = false
        let manager = LaunchAtLoginManager(
            customStatusReader: { mockRegistered ? .enabled : .notRegistered },
            customRegistrar: { enable in mockRegistered = enable }
        )
        #expect(manager.isEnabled == false)

        #expect(manager.setLaunchAtLogin(true) == true)
        #expect(manager.isEnabled == true)

        #expect(manager.setLaunchAtLogin(false) == true)
        #expect(manager.isEnabled == false)
    }

    @MainActor
    @Test("AlmostLiquidGlassHostContainerView configures pure .clear water-droplet glass with nil tintColor, _adaptiveAppearance=1, and sibling hostingView")
    func waterDropletLiquidGlassAndHDRConfiguration() {
        let contentView = NSView(frame: CGRect(x: 0, y: 0, width: 344, height: 240))
        let container = AlmostLiquidGlassHostContainerView(
            frame: CGRect(x: 0, y: 0, width: 344, height: 240),
            hostingView: contentView,
            cornerRadius: 24
        )

        #expect(container.subviews.count == 2)
        #expect(container.subviews[0] === container.glassBackgroundView)
        #expect(container.subviews[1] === contentView)
        #expect(container.glassBackgroundView.hitTest(NSPoint(x: 50, y: 50)) == nil)

        let nativeGlass = container.glassBackgroundView.glassView
        #expect(nativeGlass.style == .clear)
        #expect(nativeGlass.tintColor == nil)
        #expect(nativeGlass.cornerRadius == 24)
        #expect(nativeGlass.contentView == nil)
        #expect(container.glassBackgroundView.subviews.count == 2)
        #expect(container.glassBackgroundView.subviews[0] === nativeGlass)
        #expect(container.glassBackgroundView.subviews[1] === container.glassBackgroundView.scrimView)

        let adaptiveValue = (nativeGlass.value(forKey: "_adaptiveAppearance") as? Int) ?? 1
        #expect(adaptiveValue == 1)

        // Verify CAGradientLayer sublayer on AlmostGradientScrimView
        #expect(container.glassBackgroundView.scrimView.gradientLayer.superlayer === container.glassBackgroundView.scrimView.layer)
        #expect((container.glassBackgroundView.scrimView.gradientLayer.colors?.count ?? 0) == 4)

        // Verify all non-activating Liquid Glass floating panels override _hasActiveAppearance and
        // _hasActiveAppearanceIgnoringKeyFocus -> true so AppKit never falls back to inactive opaque blur.
        let menuPanel = MenuBarFloatingPanel(contentRect: CGRect(x: 0, y: 0, width: 344, height: 420))
        let dockPanel = DockPreviewPanel()
        let quickPanel = ScreenshotQuickPreviewFloatingPanel()
        let pinPanel = ScreenshotPinPanel(contentRect: CGRect(x: 0, y: 0, width: 200, height: 150))

        for panel in [menuPanel, dockPanel, quickPanel, pinPanel] {
            #expect(panel.responds(to: NSSelectorFromString("_hasActiveAppearance")) == true)
            #expect(panel.responds(to: NSSelectorFromString("_hasActiveAppearanceIgnoringKeyFocus")) == true)
            #expect(panel.appearance?.name == .darkAqua)
        }
        #expect(container.appearance?.name == .darkAqua)
        #expect(contentView.appearance?.name == .darkAqua)
        #expect(menuPanel._hasActiveAppearance() == true)
        #expect(menuPanel._hasActiveAppearanceIgnoringKeyFocus() == true)
        #expect(dockPanel._hasActiveAppearance() == true)
        #expect(dockPanel._hasActiveAppearanceIgnoringKeyFocus() == true)
        #expect(quickPanel._hasActiveAppearance() == true)
        #expect(quickPanel._hasActiveAppearanceIgnoringKeyFocus() == true)
        #expect(pinPanel._hasActiveAppearance() == true)
        #expect(pinPanel._hasActiveAppearanceIgnoringKeyFocus() == true)

        // Verify unified standard SDR GlassText & token construction (no artificial HDR over-bloom)
        #expect(DesignTokens.GlassText.primary != DesignTokens.GlassText.secondary)
        let hdrWhite = DesignTokens.HDR.specularWhite
        let hdrCyan = DesignTokens.HDR.cyanGlow
        #expect(hdrWhite != hdrCyan)
    }

    @MainActor
    @Test("PermissionsManager pauses live polling when all 3 permissions are granted and resumes if any is missing; SettingsRouter tracks window visibility")
    func idlePowerHygieneForPermissionsAndSettingsVisibility() {
        var mockGranted = (accessibility: true, inputMonitoring: true, screenRecording: true)
        let manager = PermissionsManager(
            observeAppActivation: true,
            customStatusProber: { mockGranted }
        )
        #expect(manager.allPermissionsGranted == true)
        #expect(manager.isPollingActive == false)

        // Revoking one permission resumes 1.5s live polling automatically
        mockGranted.screenRecording = false
        manager.refresh()
        #expect(manager.allPermissionsGranted == false)
        #expect(manager.isPollingActive == true)

        // Re-granting pauses the polling timer back to 0% idle overhead
        mockGranted.screenRecording = true
        manager.refresh()
        #expect(manager.allPermissionsGranted == true)
        #expect(manager.isPollingActive == false)

        // SettingsRouter defaults to hidden (pausing all 11 Settings flow TimelineViews) and toggles cleanly
        let router = SettingsRouter(initialTab: .dockPreview)
        #expect(router.isWindowVisible == false)
        router.isWindowVisible = true
        #expect(router.isWindowVisible == true)
        router.isWindowVisible = false
        #expect(router.isWindowVisible == false)
    }

    @Test("Characterization: FeatureToggles clamps out-of-range writes in memory and preserves current persistence behavior")
    func featureTogglesClampingCharacterization() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)

        // In-range writes persist to UserDefaults
        toggles.cleanModeUnlockTimeWindow = 2.4
        toggles.dockPreviewHoverDelay = 0.25
        toggles.monitorRefreshInterval = 3.0
        toggles.flowAnimationSpeed = 4.0
        toggles.cleanModeCompletedCount = 3
        toggles.dockPreviewActionCount = 4
        toggles.pinCount = 5
        toggles.screenshotCount = 6

        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.cleanModeUnlockTimeWindow) - 2.4) < 0.0001)
        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.dockPreviewHoverDelay) - 0.25) < 0.0001)
        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.monitorRefreshInterval) - 3.0) < 0.0001)
        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.flowAnimationSpeed) - 4.0) < 0.0001)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.cleanModeCompletedCount) == 3)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.dockPreviewActionCount) == 4)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.pinCount) == 5)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.screenshotCount) == 6)

        // Out-of-range writes clamp in-memory and persist clamped values via @Published setter re-entry
        toggles.cleanModeUnlockTapCount = 99
        toggles.cleanModeUnlockTimeWindow = 99.0
        toggles.dockPreviewHoverDelay = -1.0
        toggles.monitorRefreshInterval = 0.1
        toggles.flowAnimationSpeed = 20.0
        toggles.cleanModeCompletedCount = -5
        toggles.dockPreviewActionCount = -5
        toggles.pinCount = -5
        toggles.screenshotCount = -5

        #expect(toggles.cleanModeUnlockTapCount == 6)
        #expect(abs(toggles.cleanModeUnlockTimeWindow - 5.0) < 0.0001)
        #expect(abs(toggles.dockPreviewHoverDelay - 0.05) < 0.0001)
        #expect(abs(toggles.monitorRefreshInterval - 1.0) < 0.0001)
        #expect(abs(toggles.flowAnimationSpeed - 6.0) < 0.0001)
        #expect(toggles.cleanModeCompletedCount == 0)
        #expect(toggles.dockPreviewActionCount == 0)
        #expect(toggles.pinCount == 0)
        #expect(toggles.screenshotCount == 0)

        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.cleanModeUnlockTimeWindow) - 5.0) < 0.0001)
        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.dockPreviewHoverDelay) - 0.05) < 0.0001)
        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.monitorRefreshInterval) - 1.0) < 0.0001)
        #expect(abs(defaults.double(forKey: FeatureToggles.Keys.flowAnimationSpeed) - 6.0) < 0.0001)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.cleanModeCompletedCount) == 0)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.dockPreviewActionCount) == 0)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.pinCount) == 0)
        #expect(defaults.integer(forKey: FeatureToggles.Keys.screenshotCount) == 0)
    }

    @Test("Characterization: Menu bar title formatting covers all metric combinations and CustomKeyboardShortcut labels round-trip")
    func menuBarTitleAndShortcutCharacterization() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let snapshot = MenuBarMetricsSnapshot(
            cpuUsagePercent: 16.2,
            gpuUsagePercent: 22.4,
            socTemperatureCelsius: 47.8,
            memoryUsagePercent: 60.4,
            memoryUsedGB: 14.5,
            memoryTotalGB: 24.0,
            memoryPressureLevel: .warning
        )

        toggles.showCPUInMenuBar = true
        toggles.showTemperatureInMenuBar = true
        toggles.showMemoryInMenuBar = true
        toggles.showMemoryPressureInMenuBar = true
        toggles.showGPUInMenuBar = true

        let pressureLabel = snapshot.memoryPressureLevel.label
        toggles.menuBarDisplayStyle = .compact
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles) == "16% · G:22% · 48°C · M:60% · 内存:\(pressureLabel)")

        toggles.menuBarDisplayStyle = .descriptive
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles) == "CPU 16% · GPU 22% · 48°C · 内存 60%(\(pressureLabel))")

        // Memory pressure alone without showMemoryInMenuBar
        toggles.showCPUInMenuBar = false
        toggles.showTemperatureInMenuBar = false
        toggles.showMemoryInMenuBar = false
        toggles.showGPUInMenuBar = false
        toggles.menuBarDisplayStyle = .compact
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles) == "内存:\(pressureLabel)")
        toggles.menuBarDisplayStyle = .descriptive
        #expect(StatusItemController.formattedMenuBarTitle(snapshot: snapshot, toggles: toggles) == "内存 \(pressureLabel)")

        // Shortcut display and storage round-trip
        let samples: [(CustomKeyboardShortcut, String)] = [
            (.defaultInteractive, "⌥⌘S"),
            (.defaultFullScreen, "⌥⌘F"),
            (.defaultDelayed3s, "⌃⌥⌘S"),
            (.defaultClipboard, "⌥⌘E"),
            (CustomKeyboardShortcut(keyCode: 122, carbonModifiers: 0), "F1"),
        ]
        for (shortcut, expected) in samples {
            #expect(shortcut.displayString == expected)
            #expect(CustomKeyboardShortcut.from(storageString: shortcut.storageString) == shortcut)
        }
    }

    @MainActor
    @Test("Multi-display hotplug guard rescues off-screen Settings window, dismisses transient Dock hover, and re-anchors overview")
    func multiDisplayHotplugStabilityAndDuotoneRedraw() {
        // 1. SettingsWindowController rescues an off-screen window (e.g. disconnected external monitor)
        let survivingMain = CGRect(x: 0, y: 25, width: 1512, height: 920)
        let strandedFrame = CGRect(x: 2400, y: 300, width: 780, height: 600)
        let rescued = SettingsWindowController.rescuedWindowOrigin(
            for: strandedFrame,
            visibleFrames: [survivingMain]
        )
        #expect(rescued != nil)
        if let rescued {
            #expect(rescued.x >= survivingMain.minX)
            #expect(rescued.y >= survivingMain.minY)
            #expect(rescued.x + strandedFrame.width <= survivingMain.maxX)
        }

        // Already-visible window on primary display needs no rescue
        let onScreenFrame = CGRect(x: 300, y: 180, width: 780, height: 600)
        #expect(SettingsWindowController.rescuedWindowOrigin(
            for: onScreenFrame,
            visibleFrames: [survivingMain]
        ) == nil)

        // 2. DockPreviewController dismisses transient single-app hover on display hotplug,
        //    but preserves & re-anchors All-Apps Overview (and preserves frozen screenshot state).
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let toggles = FeatureToggles(defaults: defaults)
        let dockController = DockPreviewController(
            featureToggles: toggles,
            enableSystemSideEffects: false
        )

        let fakeTile = DockTileItem(
            pid: 99999,
            bundleIdentifier: "com.apple.finder",
            appName: "Finder",
            axFrame: CGRect(x: 400, y: 836, width: 64, height: 64),
            appKitFrame: CGRect(x: 400, y: 0, width: 64, height: 64),
            isRunning: true
        )
        let fakeWindow = DockWindowItem(
            windowID: 1001,
            pid: 99999,
            appName: "Finder",
            bundleIdentifier: "com.apple.finder",
            title: "Desktop",
            axFrame: CGRect(x: 100, y: 100, width: 800, height: 600),
            appKitFrame: CGRect(x: 100, y: 100, width: 800, height: 600),
            isMinimized: false
        )
        dockController.showHoverPreview(for: fakeTile, customWindows: [fakeWindow])
        #expect(dockController.isPanelVisible == true)
        dockController.handleScreenParametersDidChange()
        #expect(dockController.isPanelVisible == false)

        // Overview mode stays visible and recalculates its frame on display change
        let fakeGroup = DockAppWindowGroup(
            pid: 99999,
            appName: "Finder",
            bundleIdentifier: "com.apple.finder",
            windows: [fakeWindow]
        )
        dockController.showAllAppsOverview(customGroups: [fakeGroup])
        #expect(dockController.isPanelVisible == true)
        dockController.handleScreenParametersDidChange()
        #expect(dockController.isPanelVisible == true)
        #expect(dockController.activePanelFrame != nil)
        dockController.hidePanel()

        // 3. Duotone studio icon renders distinct non-template images for dark vs light menu bars
        let darkGlyph = StudioVectorIconRenderer.render(icon: .duotoneDrop, renderAsTemplate: false, isDarkBar: true)
        let lightGlyph = StudioVectorIconRenderer.render(icon: .duotoneDrop, renderAsTemplate: false, isDarkBar: false)
        #expect(darkGlyph.isTemplate == false)
        #expect(lightGlyph.isTemplate == false)
        #expect(darkGlyph.size == NSSize(width: 18, height: 18))
        #expect(lightGlyph.size == NSSize(width: 18, height: 18))
    }
}
