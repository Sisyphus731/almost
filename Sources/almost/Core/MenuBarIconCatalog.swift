import AppKit
import CoreGraphics
import Foundation
import SwiftUI

/// Five distinct aesthetic themes grouping all 40 menu bar icons.
public enum MenuBarIconTheme: String, CaseIterable, Identifiable, Sendable {
    case classic = "classic"
    case petsNature = "petsNature"
    case lifePassion = "lifePassion"
    case geekCool = "geekCool"
    case legendary = "legendary"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .classic: return "经典极简"
        case .petsNature: return "萌宠自然"
        case .lifePassion: return "生活热爱"
        case .geekCool: return "极客潮酷"
        case .legendary: return "传说限定"
        }
    }

    public var symbolName: String {
        switch self {
        case .classic: return "sparkles"
        case .petsNature: return "pawprint.fill"
        case .lifePassion: return "cup.and.saucer.fill"
        case .geekCool: return "bolt.fill"
        case .legendary: return "crown.fill"
        }
    }

    public var icons: [MenuBarIconStyle] {
        MenuBarIconStyle.allCases.filter { $0.theme == self }
    }
}

public enum MenuBarIconRarity: String, CaseIterable, Identifiable, Sendable {
    case common = "common"
    case rare = "rare"
    case epic = "epic"
    case legendary = "legendary"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .common: return "普通"
        case .rare: return "稀有"
        case .epic: return "史诗"
        case .legendary: return "传说"
        }
    }

    public var badgeColor: Color {
        switch self {
        case .common:
            return Color.secondary
        case .rare:
            return Color(red: 0.14, green: 0.56, blue: 0.96)
        case .epic:
            return Color(red: 0.62, green: 0.36, blue: 0.96)
        case .legendary:
            return Color(red: 0.92, green: 0.62, blue: 0.10)
        }
    }
}

public enum MenuBarIconUnlockCategory: Equatable, Sendable {
    case builtIn
    case totalInteractions(Int)
    case companionDays(Int)
    case activeStreakDays(Int)
    case dailyBurst(Int)
    case cleanDurationSeconds(TimeInterval)
    case fastCleanUnlockSeconds(TimeInterval)
    case earlyMorningCount(Int)
    case lateNightCount(Int)
    case chipTempBelowCalmMinutes(Double, Int)
    case chipTempAtLeast(Double)
    case memoryPressureObserved
    case multiToolAnnotationExport(Int)
    case observedWindowCount(Int)
    case firstPin
    case distinctModules(Int)
    case dockFlowOrShortcutCustomized
    case dockFlowThemesExperienced(Int)
    case unlockedIconsCount(Int)
    case sameDayDawnAndMidnight
}

/// 40-icon Apple-native SF Symbols (+ 3 bespoke brand marks) menu bar gallery across 5 themes and 4 rarity tiers,
/// including 6 hidden `???` mystery easter eggs.
public enum MenuBarIconStyle: String, CaseIterable, Identifiable, Sendable {
    // MARK: 1. 经典极简 (7 Built-in Free · Common, incl. 3 Bespoke Brand Vectors)
    case starRing = "starRing"
    case liquidDrop = "liquidDrop"
    case sparkleClean = "sparkleClean"
    case appleSilicon = "appleSilicon"
    case minimalPulse = "minimalPulse"
    case crescentZen = "crescentZen"
    case infinityLoop = "infinityLoop"

    // MARK: 2. 萌宠自然 (9 Icons · incl. 2 Mystery)
    case pawPrint = "pawPrint"
    case softCat = "softCat"
    case loyalDog = "loyalDog"
    case zenTortoise = "zenTortoise"
    case dawnBird = "dawnBird"
    case turboHare = "turboHare"
    case absoluteCalm = "absoluteCalm"
    case nightOwl = "nightOwl"              // ??? #1
    case thermalSpark = "thermalSpark"      // ??? #2

    // MARK: 3. 生活热爱 (9 Icons · incl. 1 Mystery)
    case coffeeCup = "coffeeCup"
    case paperPlane = "paperPlane"
    case cameraShutter = "cameraShutter"
    case artistBrush = "artistBrush"
    case studioHeadphones = "studioHeadphones"
    case oceanSailboat = "oceanSailboat"
    case skyAirplane = "skyAirplane"
    case deepTelescope = "deepTelescope"
    case readyPlayerOne = "readyPlayerOne"  // ??? #3

    // MARK: 4. 极客潮酷 (9 Icons · incl. 1 Mystery)
    case pinThumbtack = "pinThumbtack"
    case windowMaster = "windowMaster"
    case highVoltage = "highVoltage"
    case hourglassFlow = "hourglassFlow"
    case compassRose = "compassRose"
    case terminalGeek = "terminalGeek"
    case quantumAtom = "quantumAtom"
    case flowWand = "flowWand"
    case pressureChip = "pressureChip"      // ??? #4

    // MARK: 5. 传说限定 (6 Legendary Icons · incl. 2 Mystery)
    case sisyphusCrown = "sisyphusCrown"
    case windowCommander = "windowCommander"
    case sunCentury = "sunCentury"
    case allRoundTrophy = "allRoundTrophy"
    case moltenCore = "moltenCore"          // ??? #5
    case dualPhantom = "dualPhantom"        // ??? #6

    public var id: String { rawValue }

    /// Resolves current or legacy `rawValue` strings seamlessly so existing users never lose their saved icon.
    public static func resolve(rawValue: String) -> MenuBarIconStyle? {
        if let exact = MenuBarIconStyle(rawValue: rawValue) {
            return exact
        }
        switch rawValue {
        case "prismShutter": return .cameraShutter
        case "dockOrbit": return .windowCommander
        case "diamondShield": return .quantumAtom
        case "eagleEyeScope": return .deepTelescope
        case "cyberCrown": return .sisyphusCrown
        case "supernovaCore": return .allRoundTrophy
        case "solsticeDisc": return .sunCentury
        case "prismRay": return .highVoltage
        default: return nil
        }
    }

    public var theme: MenuBarIconTheme {
        switch self {
        case .starRing, .liquidDrop, .sparkleClean, .appleSilicon, .minimalPulse, .crescentZen, .infinityLoop:
            return .classic
        case .pawPrint, .softCat, .loyalDog, .zenTortoise, .dawnBird, .turboHare, .absoluteCalm, .nightOwl, .thermalSpark:
            return .petsNature
        case .coffeeCup, .paperPlane, .cameraShutter, .artistBrush, .studioHeadphones, .oceanSailboat, .skyAirplane, .deepTelescope, .readyPlayerOne:
            return .lifePassion
        case .pinThumbtack, .windowMaster, .highVoltage, .hourglassFlow, .compassRose, .terminalGeek, .quantumAtom, .flowWand, .pressureChip:
            return .geekCool
        case .sisyphusCrown, .windowCommander, .sunCentury, .allRoundTrophy, .moltenCore, .dualPhantom:
            return .legendary
        }
    }

    public var rarity: MenuBarIconRarity {
        switch self {
        case .starRing, .liquidDrop, .sparkleClean, .appleSilicon, .minimalPulse, .crescentZen, .infinityLoop,
             .pawPrint, .softCat, .coffeeCup, .paperPlane, .pinThumbtack, .windowMaster:
            return .common
        case .loyalDog, .zenTortoise, .dawnBird, .cameraShutter, .artistBrush, .studioHeadphones,
             .oceanSailboat, .highVoltage, .hourglassFlow, .compassRose, .terminalGeek:
            return .rare
        case .turboHare, .absoluteCalm, .nightOwl, .thermalSpark, .skyAirplane, .deepTelescope,
             .readyPlayerOne, .quantumAtom, .flowWand, .pressureChip:
            return .epic
        case .sisyphusCrown, .windowCommander, .sunCentury, .allRoundTrophy, .moltenCore, .dualPhantom:
            return .legendary
        }
    }

    public var isMystery: Bool {
        switch self {
        case .nightOwl, .thermalSpark, .readyPlayerOne, .pressureChip, .moltenCore, .dualPhantom:
            return true
        default:
            return false
        }
    }

    public var unlockCategory: MenuBarIconUnlockCategory {
        switch self {
        case .starRing, .liquidDrop, .sparkleClean, .appleSilicon, .minimalPulse, .crescentZen, .infinityLoop:
            return .builtIn
        case .pawPrint:
            return .totalInteractions(10)
        case .softCat:
            return .companionDays(3)
        case .loyalDog:
            return .activeStreakDays(7)
        case .zenTortoise:
            return .cleanDurationSeconds(45)
        case .dawnBird:
            return .earlyMorningCount(5)
        case .turboHare:
            return .fastCleanUnlockSeconds(0.8)
        case .absoluteCalm:
            return .chipTempBelowCalmMinutes(42.0, 15)
        case .nightOwl:
            return .lateNightCount(5)
        case .thermalSpark:
            return .chipTempAtLeast(78.0)
        case .coffeeCup:
            return .totalInteractions(50)
        case .paperPlane:
            return .companionDays(7)
        case .cameraShutter:
            return .totalInteractions(200)
        case .artistBrush:
            return .multiToolAnnotationExport(3)
        case .studioHeadphones:
            return .dailyBurst(50)
        case .oceanSailboat:
            return .companionDays(30)
        case .skyAirplane:
            return .totalInteractions(500)
        case .deepTelescope:
            return .observedWindowCount(15)
        case .readyPlayerOne:
            return .dailyBurst(150)
        case .pinThumbtack:
            return .firstPin
        case .windowMaster:
            return .distinctModules(2)
        case .highVoltage:
            return .dockFlowOrShortcutCustomized
        case .hourglassFlow:
            return .companionDays(15)
        case .compassRose:
            return .distinctModules(4)
        case .terminalGeek:
            return .activeStreakDays(30)
        case .quantumAtom:
            return .totalInteractions(1500)
        case .flowWand:
            return .dockFlowThemesExperienced(4)
        case .pressureChip:
            return .memoryPressureObserved
        case .sisyphusCrown:
            return .totalInteractions(5000)
        case .windowCommander:
            return .observedWindowCount(25)
        case .sunCentury:
            return .activeStreakDays(100)
        case .allRoundTrophy:
            return .unlockedIconsCount(28)
        case .moltenCore:
            return .chipTempAtLeast(85.0)
        case .dualPhantom:
            return .sameDayDawnAndMidnight
        }
    }

    public var isBuiltIn: Bool {
        unlockCategory == .builtIn
    }

    public static var builtInStyles: [MenuBarIconStyle] {
        allCases.filter(\.isBuiltIn)
    }

    public static var achievementStyles: [MenuBarIconStyle] {
        allCases.filter { !$0.isBuiltIn }
    }

    public static var mysteryStyles: [MenuBarIconStyle] {
        allCases.filter(\.isMystery)
    }

    /// Native macOS SF Symbol name (nil for the 3 retained bespoke brand vector marks: `.starRing`, `.liquidDrop`, `.sparkleClean`).
    public var sfSymbolName: String? {
        switch self {
        case .starRing, .liquidDrop, .sparkleClean:
            return nil
        case .appleSilicon: return "cpu.fill"
        case .minimalPulse: return "waveform.path.ecg"
        case .crescentZen: return "moon.stars.fill"
        case .infinityLoop: return "infinity"
        case .pawPrint: return "pawprint.fill"
        case .softCat: return "cat.fill"
        case .loyalDog: return "dog.fill"
        case .zenTortoise: return "tortoise.fill"
        case .dawnBird: return "bird.fill"
        case .turboHare: return "hare.fill"
        case .absoluteCalm: return "snowflake"
        case .nightOwl: return "moon.zzz.fill"
        case .thermalSpark: return "flame.fill"
        case .coffeeCup: return "cup.and.saucer.fill"
        case .paperPlane: return "paperplane.fill"
        case .cameraShutter: return "camera.aperture"
        case .artistBrush: return "paintbrush.pointed.fill"
        case .studioHeadphones: return "headphones"
        case .oceanSailboat: return "sailboat.fill"
        case .skyAirplane: return "airplane"
        case .deepTelescope: return "binoculars.fill"
        case .readyPlayerOne: return "gamecontroller.fill"
        case .pinThumbtack: return "pin.fill"
        case .windowMaster: return "square.grid.2x2.fill"
        case .highVoltage: return "bolt.fill"
        case .hourglassFlow: return "hourglass"
        case .compassRose: return "safari.fill"
        case .terminalGeek: return "terminal.fill"
        case .quantumAtom: return "atom"
        case .flowWand: return "wand.and.sparkles"
        case .pressureChip: return "memorychip.fill"
        case .sisyphusCrown: return "crown.fill"
        case .windowCommander: return "macwindow.on.rectangle"
        case .sunCentury: return "sun.max.fill"
        case .allRoundTrophy: return "trophy.fill"
        case .moltenCore: return "flame.circle.fill"
        case .dualPhantom: return "theatermasks.fill"
        }
    }

    /// Whether this icon retains restrained intrinsic color on the menu bar (`isTemplate = false`).
    /// Strictly limited to icons whose visual meaning inherently depends on color (red-hot/thermal/molten/gold crown);
    /// all other 36 icons render as pure monochrome macOS menu bar templates (`isTemplate = true`).
    public var usesChromaticPalette: Bool {
        chromaticPaletteColors != nil
    }

    /// Restrained, high-contrast semantic `NSColor` palettes strictly for color-essential icons
    /// (`.pressureChip` 红温稳如狗, `.thermalSpark` 烤机火灵, `.moltenCore` 熔核烈焰, `.sisyphusCrown` 西西弗斯流金冠).
    /// All other icons return `nil` and render as crisp monochrome Apple menu bar templates.
    public var chromaticPaletteColors: [NSColor]? {
        switch self {
        case .pressureChip:
            return [NSColor(srgbRed: 0.90, green: 0.24, blue: 0.22, alpha: 1), NSColor(srgbRed: 0.96, green: 0.56, blue: 0.14, alpha: 1)]
        case .thermalSpark:
            return [NSColor(srgbRed: 0.94, green: 0.36, blue: 0.12, alpha: 1), NSColor(srgbRed: 0.98, green: 0.64, blue: 0.14, alpha: 1)]
        case .moltenCore:
            return [NSColor(srgbRed: 0.98, green: 0.68, blue: 0.14, alpha: 1), NSColor(srgbRed: 0.88, green: 0.18, blue: 0.16, alpha: 1)]
        case .sisyphusCrown:
            return [NSColor(srgbRed: 0.88, green: 0.60, blue: 0.08, alpha: 1), NSColor(srgbRed: 0.98, green: 0.80, blue: 0.20, alpha: 1)]
        default:
            return nil
        }
    }

    public var title: String {
        switch self {
        case .starRing: return "星环棱镜"
        case .liquidDrop: return "液态水滴"
        case .sparkleClean: return "净界星芒"
        case .appleSilicon: return "硅晶核心"
        case .minimalPulse: return "极简脉冲"
        case .crescentZen: return "静谧新月"
        case .infinityLoop: return "无尽星轨"
        case .pawPrint: return "喵星肉垫"
        case .softCat: return "软萌小猫"
        case .loyalDog: return "忠诚汪星"
        case .zenTortoise: return "漫步灵龟"
        case .dawnBird: return "破晓飞鸟"
        case .turboHare: return "极速飞兔"
        case .absoluteCalm: return "绝对冷静"
        case .nightOwl: return "资深夜猫"
        case .thermalSpark: return "烤机火灵"
        case .coffeeCup: return "灵感咖啡"
        case .paperPlane: return "轻翼纸飞机"
        case .cameraShutter: return "光圈快门"
        case .artistBrush: return "完美画笔"
        case .studioHeadphones: return "随身耳机"
        case .oceanSailboat: return "远航帆船"
        case .skyAirplane: return "星际航线"
        case .deepTelescope: return "深空望远镜"
        case .readyPlayerOne: return "头号玩家"
        case .pinThumbtack: return "极简图钉"
        case .windowMaster: return "空间矩阵"
        case .highVoltage: return "高能闪电"
        case .hourglassFlow: return "时光沙漏"
        case .compassRose: return "航海罗盘"
        case .terminalGeek: return "终端极客"
        case .quantumAtom: return "量子原子"
        case .flowWand: return "流光魔杖"
        case .pressureChip: return "红温稳如狗"
        case .sisyphusCrown: return "西西弗斯流金冠"
        case .windowCommander: return "百窗操盘手"
        case .sunCentury: return "百日长明"
        case .allRoundTrophy: return "全能大满贯"
        case .moltenCore: return "熔核烈焰"
        case .dualPhantom: return "双面幽灵"
        }
    }

    public var mysteryClue: String? {
        switch self {
        case .nightOwl: return "城市沉睡后，仍亮着五次屏幕的人"
        case .thermalSpark: return "当掌心滚烫，它会在热浪中现身"
        case .readyPlayerOne: return "一日之内，让效率连击突破百五十次"
        case .pressureChip: return "内存红灯拉响之时，稳住别慌"
        case .moltenCore: return "直面八十五度的沸腾，芯片不倒我不倒"
        case .dualPhantom: return "同一天里，既是破晓早鸟又是午夜守望者"
        default: return nil
        }
    }

    public var subtitle: String {
        switch unlockCategory {
        case .builtIn:
            return self == .starRing ? "默认标志" : "自由更换"
        case .totalInteractions(let n):
            return "总互动 \(n) 次"
        case .companionDays(let d):
            return "陪伴 \(d) 天"
        case .activeStreakDays(let d):
            return "连续打卡 \(d) 天"
        case .dailyBurst(let n):
            return "单日爆发 \(n) 次"
        case .cleanDurationSeconds(let s):
            return "单次清洁满 \(Int(s)) 秒"
        case .fastCleanUnlockSeconds(let s):
            return String(format: "6×⌘ ≤ %.1f 秒解锁", s)
        case .earlyMorningCount(let n):
            return "清晨互动 \(n) 早"
        case .lateNightCount(let n):
            return "深夜活跃 \(n) 晚"
        case .chipTempBelowCalmMinutes(let temp, let mins):
            return "<\(Int(temp))°C 平稳 \(mins) 分钟"
        case .chipTempAtLeast(let temp):
            return "芯片温度 ≥ \(Int(temp))°C"
        case .memoryPressureObserved:
            return "经历内存压力警告"
        case .multiToolAnnotationExport(let n):
            return "单图标注 ≥ \(n) 工具"
        case .observedWindowCount(let n):
            return "同屏 \(n)+ 活跃窗口"
        case .firstPin:
            return "首次桌面贴图"
        case .distinctModules(let n):
            return n >= 4 ? "4 大功能全体验" : "体验 \(n)+ 模块"
        case .dockFlowOrShortcutCustomized:
            return "切流光或改快捷键"
        case .dockFlowThemesExperienced(let n):
            return "体验 \(n)+ 款流光"
        case .unlockedIconsCount(let n):
            return "解锁满 \(n) 款图标"
        case .sameDayDawnAndMidnight:
            return "同日早鸟+夜猫"
        }
    }

    public var taskDescription: String {
        switch unlockCategory {
        case .builtIn:
            return self == .starRing
                ? "almost 原创星环棱镜品牌标志，随时可用"
                : "内置经典极简菜单栏图标，无需解锁即可自由切换"
        case .totalInteractions(let n):
            return "跨模块累计完成任意 \(n) 次互动（截图 / 贴图 / Dock 窗口调度 / 清洁模式均计入）"
        case .companionDays(let d):
            return "按本地自然日累计陪伴使用满 \(d) 天"
        case .activeStreakDays(let d):
            return "连续 \(d) 个自然日保持活跃打卡（任意互动或唤醒即计入）"
        case .dailyBurst(let n):
            return "在单个自然日内完成 \(n) 次跨模块效率互动"
        case .cleanDurationSeconds(let s):
            return "进入清洁模式并认真保持黑屏防误触满 \(Int(s)) 秒后解锁"
        case .fastCleanUnlockSeconds(let s):
            return String(format: "在清洁模式中连按 6 次 ⌘ Command 总耗时压缩至 %.1f 秒以内（手速之王）", s)
        case .earlyMorningCount(let n):
            return "在清晨 05:00–07:30 时段累计有 \(n) 个不同早晨的互动记录"
        case .lateNightCount(let n):
            return "在深夜 00:00–04:00 时段累计有 \(n) 个不同夜晚的互动记录"
        case .chipTempBelowCalmMinutes(let temp, let mins):
            return "芯片温度保持在 \(Int(temp))°C 以下且内存压力「正常」连续运行满 \(mins) 分钟"
        case .chipTempAtLeast(let temp):
            return "实测见证 Apple Silicon 芯片温度飙破 \(Int(temp))°C"
        case .memoryPressureObserved:
            return "实测经历一次 macOS 系统内存压力「警告」或「危急」状态"
        case .multiToolAnnotationExport(let n):
            return "在单张截图标注中一口气使用 \(n) 种以上不同工具并完成复制/保存/贴图"
        case .observedWindowCount(let n):
            return "在 Dock 预览或 ⌥⌘D 全局窗口总览中单次扫描到同时存在 \(n) 个及以上活跃窗口"
        case .firstPin:
            return "首次将截图「置顶贴在桌面 (Pin)」"
        case .distinctModules(let n):
            return n >= 4
                ? "完成清洁 / Dock 预览 / 截图 / 桌面贴图 4 项全体验"
                : "体验任意 \(n) 个及以上功能模块"
        case .dockFlowOrShortcutCustomized:
            return "首次切换 Dock 预览流光主题/纯透模式，或自定义任意一项截图快捷键"
        case .dockFlowThemesExperienced(let n):
            return "累计切换并体验过 \(n) 种以上不同的 Dock 流光主题（A–H）"
        case .unlockedIconsCount(let n):
            return "累计点亮并解锁 \(n) 款及以上菜单栏图标（收藏家大满贯）"
        case .sameDayDawnAndMidnight:
            return "在同一个自然日内，同时留下清晨（05:00–07:30）与深夜（00:00–04:00）的互动足迹"
        }
    }
}

// MARK: - Native SF Symbol & Brand Glyph Renderer (18x18 Menu Bar Optical Calibration)

public enum MenuBarIconRenderer {
    public static func makeMenuBarGlyph(
        style: MenuBarIconStyle = .starRing,
        maskedMystery: Bool = false
    ) -> NSImage {
        if maskedMystery {
            return renderSFSymbol(
                name: "questionmark.circle.dashed",
                paletteColors: nil,
                isTemplate: true
            )
        }

        if let sfName = style.sfSymbolName {
            return renderSFSymbol(
                name: sfName,
                paletteColors: style.chromaticPaletteColors,
                isTemplate: !style.usesChromaticPalette
            )
        }

        // Retain the 3 bespoke brand vector glyphs (.starRing, .liquidDrop, and .sparkleClean)
        return renderBespokeBrandGlyph(style: style)
    }

    private static func renderSFSymbol(
        name: String,
        paletteColors: [NSColor]?,
        isTemplate: Bool
    ) -> NSImage {
        let baseConfig = NSImage.SymbolConfiguration(
            pointSize: 14.5,
            weight: .semibold,
            scale: .medium
        )
        let config: NSImage.SymbolConfiguration
        if let paletteColors, !paletteColors.isEmpty {
            config = baseConfig.applying(NSImage.SymbolConfiguration(paletteColors: paletteColors))
        } else {
            config = baseConfig
        }

        let symbolImage = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
            ?? NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
                .withSymbolConfiguration(config)

        let canvasSize = NSSize(width: 18, height: 18)
        let rendered = NSImage(size: canvasSize, flipped: false) { rect in
            guard let symbolImage else { return false }
            let srcSize = symbolImage.size
            guard srcSize.width > 0, srcSize.height > 0 else { return false }
            let maxEdge: CGFloat = 16.0
            let scale = min(1.0, maxEdge / max(srcSize.width, srcSize.height))
            let drawW = (srcSize.width * scale)
            let drawH = (srcSize.height * scale)
            let drawRect = NSRect(
                x: (rect.width - drawW) * 0.5,
                y: (rect.height - drawH) * 0.5,
                width: drawW,
                height: drawH
            )
            symbolImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            return true
        }
        rendered.isTemplate = isTemplate
        return rendered
    }

    private static func renderBespokeBrandGlyph(style: MenuBarIconStyle) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            let c = CGPoint(x: rect.midX, y: rect.midY)

            switch style {
            case .starRing:
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                ctx.rotate(by: -0.38)
                ctx.setLineWidth(1.5)
                ctx.strokeEllipse(in: CGRect(x: -7.5, y: -3.2, width: 15.0, height: 6.4))
                ctx.restoreGState()

                let prism = CGMutablePath()
                prism.move(to: CGPoint(x: c.x, y: c.y + 5.8))
                prism.addLine(to: CGPoint(x: c.x + 4.2, y: c.y))
                prism.addLine(to: CGPoint(x: c.x, y: c.y - 5.8))
                prism.addLine(to: CGPoint(x: c.x - 4.2, y: c.y))
                prism.closeSubpath()
                ctx.addPath(prism)
                ctx.fillPath()

            case .liquidDrop:
                let drop = CGMutablePath()
                drop.move(to: CGPoint(x: c.x - 0.5, y: c.y + 6.6))
                drop.addCurve(
                    to: CGPoint(x: c.x - 5.5, y: c.y - 1.8),
                    control1: CGPoint(x: c.x - 3.2, y: c.y + 3.0),
                    control2: CGPoint(x: c.x - 5.5, y: c.y + 0.6)
                )
                drop.addArc(
                    center: CGPoint(x: c.x - 0.5, y: c.y - 1.8),
                    radius: 5.0,
                    startAngle: .pi,
                    endAngle: 0,
                    clockwise: false
                )
                drop.addCurve(
                    to: CGPoint(x: c.x - 0.5, y: c.y + 6.6),
                    control1: CGPoint(x: c.x + 4.5, y: c.y + 0.6),
                    control2: CGPoint(x: c.x + 2.2, y: c.y + 3.0)
                )
                drop.closeSubpath()
                ctx.setLineWidth(1.6)
                ctx.addPath(drop)
                ctx.strokePath()

                ctx.setLineWidth(1.3)
                ctx.addArc(
                    center: CGPoint(x: c.x - 0.5, y: c.y - 1.8),
                    radius: 2.6,
                    startAngle: .pi * 1.1,
                    endAngle: .pi * 1.65,
                    clockwise: false
                )
                ctx.strokePath()

                let star = CGMutablePath()
                let starCenter = CGPoint(x: c.x + 5.5, y: c.y + 4.8)
                for i in 0..<8 {
                    let angle = CGFloat(i) * (.pi / 4.0)
                    let r: CGFloat = (i % 2 == 0) ? 2.3 : 0.8
                    let pt = CGPoint(x: starCenter.x + cos(angle) * r, y: starCenter.y + sin(angle) * r)
                    if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                }
                star.closeSubpath()
                ctx.addPath(star)
                ctx.fillPath()

            case .sparkleClean:
                drawFourPointStar(in: ctx, center: c, outerRadius: 6.4, innerRadius: 2.0)
                ctx.setLineWidth(1.3)
                ctx.addArc(center: c, radius: 6.8, startAngle: .pi * 0.15, endAngle: .pi * 0.85, clockwise: false)
                ctx.strokePath()
                ctx.addArc(center: c, radius: 6.8, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
                ctx.strokePath()

            default:
                break
            }

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func drawFourPointStar(in ctx: CGContext, center: CGPoint, outerRadius: CGFloat, innerRadius: CGFloat) {
        let path = CGMutablePath()
        for i in 0..<8 {
            let angle = CGFloat(i) * (.pi / 4.0)
            let r = (i % 2 == 0) ? outerRadius : innerRadius
            let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
            if i == 0 {
                path.move(to: pt)
            } else {
                path.addLine(to: pt)
            }
        }
        path.closeSubpath()
        ctx.addPath(path)
        ctx.fillPath()
    }
}
