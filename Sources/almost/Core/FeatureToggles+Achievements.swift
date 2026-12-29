import Foundation

extension FeatureToggles {
    // MARK: - 40-Icon Zero-Overhead Challenge & Milestone Unlock Engine

    public static let coolCalmRequiredDurationSeconds: TimeInterval = 900.0

    public var totalInteractionCount: Int {
        cleanModeCompletedCount + dockPreviewActionCount + screenshotCount + pinCount
    }

    public var distinctModulesUsedCount: Int {
        [
            cleanModeCompletedCount > 0,
            dockPreviewActionCount > 0,
            screenshotCount > 0,
            pinCount > 0
        ]
        .filter { $0 }
        .count
    }

    public var activeDaysCount: Int {
        activeDayKeys.count
    }

    public var longestActiveStreakDays: Int {
        Self.computeLongestConsecutiveStreak(fromDayKeys: activeDayKeys)
    }

    public var hasSameDayDawnAndMidnight: Bool {
        !Set(earlyMorningDayKeys).intersection(Set(lateNightDayKeys)).isEmpty
    }

    public var mysteryUnlockedCount: Int {
        MenuBarIconStyle.mysteryStyles.filter { isIconUnlocked($0) }.count
    }

    public static func calendarDayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    public static func isMidnightNightOwlHour(for date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= 0 && hour < 4
    }

    public static func isEarlyMorningDawnHour(for date: Date, calendar: Calendar = .current) -> Bool {
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let totalMinutes = hour * 60 + minute
        return totalMinutes >= 5 * 60 && totalMinutes <= 7 * 60 + 30
    }

    public static func computeLongestConsecutiveStreak(fromDayKeys keys: [String]) -> Int {
        let ordinals = sortedDayOrdinals(from: keys)
        guard !ordinals.isEmpty else { return 0 }
        var best = 1
        var run = 1
        for idx in 1..<ordinals.count {
            if ordinals[idx] == ordinals[idx - 1] + 1 {
                run += 1
                if run > best { best = run }
            } else if ordinals[idx] > ordinals[idx - 1] + 1 {
                run = 1
            }
        }
        return best
    }

    private static func sortedDayOrdinals(from keys: [String]) -> [Int] {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        var set = Set<Int>()
        for key in keys {
            let parts = key.split(separator: "-")
            guard parts.count == 3,
                  let y = Int(parts[0]),
                  let m = Int(parts[1]),
                  let d = Int(parts[2]),
                  let date = utcCal.date(from: DateComponents(year: y, month: m, day: d))
            else { continue }
            let dayIndex = Int(floor(date.timeIntervalSince1970 / 86_400.0))
            set.insert(dayIndex)
        }
        return set.sorted()
    }

    public func markAllUnlockedIconsAsRead() {
        if !unreadUnlockedIconIDs.isEmpty {
            unreadUnlockedIconIDs.removeAll()
        }
    }

    func checkAndNotifyNewUnlocks() {
        guard !isFinishingInit else { return }
        var newlyUnlocked: [MenuBarIconStyle] = []
        for style in MenuBarIconStyle.allCases where !style.isBuiltIn {
            if !announcedUnlockedIconIDs.contains(style.rawValue) && isIconUnlockedIgnoringOverride(style) {
                announcedUnlockedIconIDs.insert(style.rawValue)
                newlyUnlocked.append(style)
            }
        }
        guard !newlyUnlocked.isEmpty else { return }
        defaults.set(Array(announcedUnlockedIconIDs).sorted(), forKey: Keys.announcedUnlockedIconIDs)
        for style in newlyUnlocked {
            unreadUnlockedIconIDs.insert(style.rawValue)
        }
        let callback = onIconsUnlocked
        if Thread.isMainThread {
            callback?(newlyUnlocked)
        } else {
            DispatchQueue.main.async {
                callback?(newlyUnlocked)
            }
        }
    }

    @discardableResult
    private func insertUniqueSorted(_ key: String, into listKeyPath: ReferenceWritableKeyPath<FeatureToggles, [String]>) -> Bool {
        let current = self[keyPath: listKeyPath]
        guard !current.contains(key) else { return false }
        var updated = current
        updated.append(key)
        updated.sort()
        self[keyPath: listKeyPath] = updated
        return true
    }

    private func earnedIconCount(excluding style: MenuBarIconStyle) -> Int {
        MenuBarIconStyle.allCases.filter { $0 != style && isIconUnlockedIgnoringOverride($0) }.count
    }

    private static func clampedRatio(_ actual: Double, target: Double) -> Double {
        min(1.0, max(0.0, actual / max(1.0, target)))
    }

    /// Records daily companion presence (`YYYY-MM-DD`, deduplicated) on app launch or Mac wake from sleep.
    /// Does not trigger night-owl / dawn-bird / daily-burst challenges without explicit user interaction.
    public func recordDailyPresence(at date: Date = Date(), calendar: Calendar = .current) {
        let key = Self.calendarDayKey(for: date, calendar: calendar)
        if insertUniqueSorted(key, into: \.activeDayKeys) {
            checkAndNotifyNewUnlocks()
        }
    }

    public func recordUserInteractionPresence(
        at date: Date = Date(),
        calendar: Calendar = .current,
        countTowardDailyBurst: Bool = false
    ) {
        let dayKey = Self.calendarDayKey(for: date, calendar: calendar)
        insertUniqueSorted(dayKey, into: \.activeDayKeys)
        if Self.isMidnightNightOwlHour(for: date, calendar: calendar) {
            insertUniqueSorted(dayKey, into: \.lateNightDayKeys)
        }
        if Self.isEarlyMorningDawnHour(for: date, calendar: calendar) {
            insertUniqueSorted(dayKey, into: \.earlyMorningDayKeys)
        }
        if countTowardDailyBurst {
            if todayInteractionDayKey == dayKey {
                todayInteractionCount += 1
            } else {
                todayInteractionDayKey = dayKey
                todayInteractionCount = 1
            }
            if todayInteractionCount > maxDailyInteractionCount {
                maxDailyInteractionCount = todayInteractionCount
            }
        }
        checkAndNotifyNewUnlocks()
    }

    public func recordCleanModeCompleted(at date: Date = Date(), calendar: Calendar = .current) {
        cleanModeCompletedCount += 1
        recordUserInteractionPresence(at: date, calendar: calendar, countTowardDailyBurst: true)
    }

    public func recordFastCleanUnlock(durationSeconds: TimeInterval) {
        guard durationSeconds > 0.05 && durationSeconds < 30.0 else { return }
        if fastestCleanUnlockSeconds == nil || durationSeconds < (fastestCleanUnlockSeconds ?? .greatestFiniteMagnitude) {
            fastestCleanUnlockSeconds = durationSeconds
            checkAndNotifyNewUnlocks()
        }
    }

    public func recordCleanSessionDuration(seconds: TimeInterval) {
        guard seconds > 0 else { return }
        if seconds > longestCleanSessionSeconds {
            longestCleanSessionSeconds = seconds
            checkAndNotifyNewUnlocks()
        }
    }

    public func recordDockPreviewAction(at date: Date = Date(), calendar: Calendar = .current) {
        dockPreviewActionCount += 1
        recordUserInteractionPresence(at: date, calendar: calendar, countTowardDailyBurst: true)
    }

    public func recordObservedWindowCount(_ count: Int) {
        guard count > maxObservedWindowCount else { return }
        maxObservedWindowCount = count
        checkAndNotifyNewUnlocks()
    }

    public func recordScreenshotCompleted(at date: Date = Date(), calendar: Calendar = .current) {
        screenshotCount += 1
        recordUserInteractionPresence(at: date, calendar: calendar, countTowardDailyBurst: true)
    }

    public func recordScreenshotCapture(at date: Date = Date(), calendar: Calendar = .current) {
        recordScreenshotCompleted(at: date, calendar: calendar)
    }

    public func recordScreenshotExportedWithTools(_ tools: [ScreenshotAnnotationTool]) {
        guard !hasExportedMultiToolAnnotation else { return }
        let uniqueTools = Set(tools)
        if uniqueTools.count >= 3 {
            hasExportedMultiToolAnnotation = true
            checkAndNotifyNewUnlocks()
        }
    }

    public func recordPinCompleted(at date: Date = Date(), calendar: Calendar = .current) {
        pinCount += 1
        recordUserInteractionPresence(at: date, calendar: calendar, countTowardDailyBurst: true)
    }

    public func recordDockFlowStyleSwitched(
        theme: LiquidGlassFlowTheme? = nil,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) {
        if !hasSwitchedDockFlowStyle {
            hasSwitchedDockFlowStyle = true
        }
        if let theme {
            insertUniqueSorted(theme.rawValue, into: \.experiencedDockFlowThemes)
        }
        recordUserInteractionPresence(at: date, calendar: calendar, countTowardDailyBurst: false)
    }

    /// Zero-overhead telemetry hook piggybacking on `SystemMonitorService`'s existing 2-second sample:
    /// checks peak chip temperature (`>= 78°C` / `>= 85°C`), memory pressure (`.warning` / `.critical`),
    /// and continuous 15-minute `< 42°C` + `.normal` memory calm streak. Boolean short-circuits once unlocked.
    public func processSystemMonitorTelemetry(
        temperatureCelsius: Double?,
        memoryPressure: MemoryPressureLevel,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        var stateChanged = false

        if let temp = temperatureCelsius, temp > 0 && temp < 130 {
            if temp > peakChipTemperatureCelsius {
                // Only persist meaningful temperature peaks (especially crossing 78°C / 85°C or +2°C jumps)
                if temp >= 78.0 || (temp - peakChipTemperatureCelsius) >= 2.0 || peakChipTemperatureCelsius == 0 {
                    peakChipTemperatureCelsius = temp
                    stateChanged = true
                }
            }

            if !hasUnlockedCoolCalm {
                if temp < 42.0 && memoryPressure == .normal {
                    if let start = coolCalmStreakStartTimestamp {
                        if (timestamp - start) >= Self.coolCalmRequiredDurationSeconds {
                            hasUnlockedCoolCalm = true
                            coolCalmStreakStartTimestamp = nil
                            stateChanged = true
                        }
                    } else {
                        coolCalmStreakStartTimestamp = timestamp
                    }
                } else {
                    coolCalmStreakStartTimestamp = nil
                }
            }
        } else if !hasUnlockedCoolCalm {
            coolCalmStreakStartTimestamp = nil
        }

        if !hasExperiencedMemoryPressure && (memoryPressure == .warning || memoryPressure == .critical) {
            hasExperiencedMemoryPressure = true
            stateChanged = true
        }

        if stateChanged {
            checkAndNotifyNewUnlocks()
        }
    }

    public func resetCoolCalmStreak() {
        coolCalmStreakStartTimestamp = nil
    }


    func isIconUnlockedIgnoringOverride(_ style: MenuBarIconStyle) -> Bool {
        switch style.unlockCategory {
        case .builtIn:
            return true
        case .totalInteractions(let target):
            return totalInteractionCount >= target
        case .companionDays(let targetDays):
            return activeDaysCount >= targetDays
        case .activeStreakDays(let targetStreak):
            return longestActiveStreakDays >= targetStreak
        case .dailyBurst(let target):
            return maxDailyInteractionCount >= target
        case .cleanDurationSeconds(let seconds):
            return longestCleanSessionSeconds >= seconds
        case .fastCleanUnlockSeconds(let maxSeconds):
            if let best = fastestCleanUnlockSeconds {
                return best <= maxSeconds
            }
            return false
        case .earlyMorningCount(let target):
            return earlyMorningDayKeys.count >= target
        case .lateNightCount(let target):
            return lateNightDayKeys.count >= target
        case .chipTempBelowCalmMinutes:
            return hasUnlockedCoolCalm
        case .chipTempAtLeast(let temp):
            return peakChipTemperatureCelsius >= temp
        case .memoryPressureObserved:
            return hasExperiencedMemoryPressure
        case .multiToolAnnotationExport:
            return hasExportedMultiToolAnnotation
        case .observedWindowCount(let target):
            return maxObservedWindowCount >= target
        case .firstPin:
            return pinCount >= 1
        case .distinctModules(let target):
            return distinctModulesUsedCount >= target
        case .dockFlowOrShortcutCustomized:
            return hasSwitchedDockFlowStyle || hasCustomizedShortcut
        case .dockFlowThemesExperienced(let target):
            return experiencedDockFlowThemes.count >= target
        case .unlockedIconsCount(let target):
            return earnedIconCount(excluding: style) >= target
        case .sameDayDawnAndMidnight:
            return hasSameDayDawnAndMidnight
        }
    }

    public func isIconUnlocked(_ style: MenuBarIconStyle) -> Bool {
        if unlockAllIconsOverride {
            return true
        }
        return isIconUnlockedIgnoringOverride(style)
    }

    public var unlockedIconCount: Int {
        MenuBarIconStyle.allCases.filter { isIconUnlocked($0) }.count
    }

    public func achievementProgressRatio(for style: MenuBarIconStyle) -> Double {
        if isIconUnlocked(style) {
            return 1.0
        }
        switch style.unlockCategory {
        case .builtIn:
            return 1.0
        case .totalInteractions(let target):
            return Self.clampedRatio(Double(totalInteractionCount), target: Double(target))
        case .companionDays(let targetDays):
            return Self.clampedRatio(Double(activeDaysCount), target: Double(targetDays))
        case .activeStreakDays(let targetStreak):
            return Self.clampedRatio(Double(longestActiveStreakDays), target: Double(targetStreak))
        case .dailyBurst(let target):
            return Self.clampedRatio(Double(maxDailyInteractionCount), target: Double(target))
        case .cleanDurationSeconds(let seconds):
            return Self.clampedRatio(longestCleanSessionSeconds, target: seconds)
        case .fastCleanUnlockSeconds(let maxSeconds):
            guard let best = fastestCleanUnlockSeconds, best > 0 else { return 0.0 }
            return min(1.0, max(0.0, maxSeconds / best))
        case .earlyMorningCount(let target):
            return Self.clampedRatio(Double(earlyMorningDayKeys.count), target: Double(target))
        case .lateNightCount(let target):
            return Self.clampedRatio(Double(lateNightDayKeys.count), target: Double(target))
        case .chipTempBelowCalmMinutes:
            return hasUnlockedCoolCalm ? 1.0 : 0.0
        case .chipTempAtLeast(let temp):
            guard peakChipTemperatureCelsius > 0 else { return 0.0 }
            return Self.clampedRatio(peakChipTemperatureCelsius, target: temp)
        case .memoryPressureObserved:
            return hasExperiencedMemoryPressure ? 1.0 : 0.0
        case .multiToolAnnotationExport:
            return hasExportedMultiToolAnnotation ? 1.0 : 0.0
        case .observedWindowCount(let target):
            return Self.clampedRatio(Double(maxObservedWindowCount), target: Double(target))
        case .firstPin:
            return pinCount >= 1 ? 1.0 : 0.0
        case .distinctModules(let target):
            return Self.clampedRatio(Double(distinctModulesUsedCount), target: Double(target))
        case .dockFlowOrShortcutCustomized:
            return (hasSwitchedDockFlowStyle || hasCustomizedShortcut) ? 1.0 : 0.0
        case .dockFlowThemesExperienced(let target):
            return Self.clampedRatio(Double(experiencedDockFlowThemes.count), target: Double(target))
        case .unlockedIconsCount(let target):
            return Self.clampedRatio(Double(earnedIconCount(excluding: style)), target: Double(target))
        case .sameDayDawnAndMidnight:
            return hasSameDayDawnAndMidnight ? 1.0 : 0.0
        }
    }

    public func achievementStatusText(for style: MenuBarIconStyle) -> String {
        if isIconUnlocked(style) {
            if case .fastCleanUnlockSeconds = style.unlockCategory, let best = fastestCleanUnlockSeconds {
                return String(format: "已解锁 · %.2fs", best)
            }
            return style.isBuiltIn ? style.subtitle : "已解锁"
        }
        if style.isMystery {
            return "神秘隐藏彩蛋"
        }
        switch style.unlockCategory {
        case .builtIn:
            return style.subtitle
        case .totalInteractions(let target):
            return "互动 \(totalInteractionCount)/\(target)"
        case .companionDays(let targetDays):
            return "陪伴 \(activeDaysCount)/\(targetDays) 天"
        case .activeStreakDays(let targetStreak):
            return "连续 \(longestActiveStreakDays)/\(targetStreak) 天"
        case .dailyBurst(let target):
            return "单日 \(maxDailyInteractionCount)/\(target)"
        case .cleanDurationSeconds(let seconds):
            return "最长 \(Int(longestCleanSessionSeconds))/\(Int(seconds))s"
        case .fastCleanUnlockSeconds(let maxSeconds):
            if let best = fastestCleanUnlockSeconds {
                return String(format: "最快 %.2fs / ≤%.1fs", best, maxSeconds)
            }
            return String(format: "≤ %.1fs 极速解锁", maxSeconds)
        case .earlyMorningCount(let target):
            return "清晨 \(earlyMorningDayKeys.count)/\(target) 早"
        case .lateNightCount(let target):
            return "深夜 \(lateNightDayKeys.count)/\(target) 晚"
        case .chipTempBelowCalmMinutes(let temp, let mins):
            return "<\(Int(temp))°C 稳 \(mins) 分钟"
        case .chipTempAtLeast(let temp):
            return peakChipTemperatureCelsius > 0
                ? String(format: "峰值 %.0f/%d°C", peakChipTemperatureCelsius, Int(temp))
                : "温度 ≥ \(Int(temp))°C"
        case .memoryPressureObserved:
            return "经历内存警告"
        case .multiToolAnnotationExport(let target):
            return "单图 ≥ \(target) 工具"
        case .observedWindowCount(let target):
            return "同屏 \(maxObservedWindowCount)/\(target) 窗"
        case .firstPin:
            return "首次桌面贴图"
        case .distinctModules(let target):
            return "模块 \(distinctModulesUsedCount)/\(target)"
        case .dockFlowOrShortcutCustomized:
            return "切流光/改键"
        case .dockFlowThemesExperienced(let target):
            return "流光 \(experiencedDockFlowThemes.count)/\(target) 款"
        case .unlockedIconsCount(let target):
            return "图鉴 \(earnedIconCount(excluding: style))/\(target)"
        case .sameDayDawnAndMidnight:
            return "同日早鸟+夜猫"
        }
    }

}
