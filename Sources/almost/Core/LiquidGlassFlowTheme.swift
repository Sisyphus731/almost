import SwiftUI

public enum LiquidGlassFlowTheme: String, CaseIterable, Identifiable, Sendable {
    case geminiPrism = "geminiPrism"         // A · Gemini 流光棱镜
    case auroraBreathing = "auroraBreathing" // B · Aurora 极光呼吸
    case chromaticPrism = "chromaticPrism"   // C · Prism 虹彩光学透镜
    case dynamicPill = "dynamicPill"         // D · Dynamic 灵动胶囊

    case biolumeDeepSea = "biolumeDeepSea"   // E · Biolume 深海荧光
    case cosmicNebula = "cosmicNebula"       // F · Nebula 星云引力
    case solarGoldFlare = "solarGoldFlare"   // G · Solar 日冕黑金
    case holoPearl = "holoPearl"             // H · Pearl 幻彩珍珠

    public var id: String { rawValue }

    public var codeLetter: String {
        switch self {
        case .geminiPrism: return "A"
        case .auroraBreathing: return "B"
        case .chromaticPrism: return "C"
        case .dynamicPill: return "D"
        case .biolumeDeepSea: return "E"
        case .cosmicNebula: return "F"
        case .solarGoldFlare: return "G"
        case .holoPearl: return "H"
        }
    }

    public var shortTitle: String {
        switch self {
        case .geminiPrism: return "A · Gemini 流光"
        case .auroraBreathing: return "B · Aurora 极光"
        case .chromaticPrism: return "C · Prism 虹彩"
        case .dynamicPill: return "D · Dynamic 胶囊"
        case .biolumeDeepSea: return "E · Biolume 深海"
        case .cosmicNebula: return "F · Nebula 星云"
        case .solarGoldFlare: return "G · Solar 日冕"
        case .holoPearl: return "H · Pearl 珍珠"
        }
    }

    public var title: String {
        switch self {
        case .geminiPrism: return "A · Gemini 流光棱镜"
        case .auroraBreathing: return "B · Aurora 极光呼吸"
        case .chromaticPrism: return "C · Prism 虹彩光学透镜"
        case .dynamicPill: return "D · Dynamic 灵动胶囊"
        case .biolumeDeepSea: return "E · Biolume 深海荧光"
        case .cosmicNebula: return "F · Nebula 星云引力"
        case .solarGoldFlare: return "G · Solar 日冕黑金"
        case .holoPearl: return "H · Pearl 幻彩珍珠"
        }
    }

    public var subtitle: String {
        switch self {
        case .geminiPrism: return "Google 四色 360° 追光环 + 蓝紫斜向扫光"
        case .auroraBreathing: return "visionOS 高透空间玻璃 + 北极光流体呼吸"
        case .chromaticPrism: return "Siri 屏幕边缘色散光环 + 暖金五彩丝绸流光"
        case .dynamicPill: return "灵动岛全圆角胶囊形态 + Material 脉冲波纹"
        case .biolumeDeepSea: return "生物荧光绿 ⇄ 电光青双向对流 + 深海浮游光粒"
        case .cosmicNebula: return "超新星紫 ⇄ 洋红三旋臂星云场 + 闪烁星芒"
        case .solarGoldFlare: return "日全食顶部日冕金弧 + 24K 香槟金流光"
        case .holoPearl: return "Apple Card 珠光 × 薄荷/樱粉/冰蓝全息云母"
        }
    }

    public var symbolName: String {
        switch self {
        case .geminiPrism: return "sparkles"
        case .auroraBreathing: return "wind"
        case .chromaticPrism: return "rainbow"
        case .dynamicPill: return "capsule.portrait.fill"
        case .biolumeDeepSea: return "drop.halffull"
        case .cosmicNebula: return "hurricane"
        case .solarGoldFlare: return "sun.max.fill"
        case .holoPearl: return "seal.fill"
        }
    }

    public var isSecondBatchNew: Bool {
        switch self {
        case .biolumeDeepSea, .cosmicNebula, .solarGoldFlare, .holoPearl:
            return true
        default:
            return false
        }
    }

    public var primaryAccent: Color {
        switch self {
        case .geminiPrism: return Color(red: 0.26, green: 0.52, blue: 0.96)     // #4285F4
        case .auroraBreathing: return Color(red: 0.00, green: 0.96, blue: 0.83) // #00F5D4
        case .chromaticPrism: return Color(red: 1.00, green: 0.72, blue: 0.00)  // #FFB800
        case .dynamicPill: return Color(red: 0.38, green: 0.65, blue: 0.98)     // #60A5FA
        case .biolumeDeepSea: return Color(red: 0.00, green: 1.00, blue: 0.53)  // #00FF87
        case .cosmicNebula: return Color(red: 0.93, green: 0.28, blue: 0.60)    // #EC4899
        case .solarGoldFlare: return Color(red: 0.96, green: 0.62, blue: 0.04)  // #F59E0B
        case .holoPearl: return Color(red: 0.58, green: 0.77, blue: 0.99)       // #93C5FD
        }
    }

    public var secondaryAccent: Color {
        switch self {
        case .geminiPrism: return Color(red: 0.61, green: 0.45, blue: 0.80)     // #9B72CB
        case .auroraBreathing: return Color(red: 0.66, green: 0.33, blue: 0.97) // #A855F7
        case .chromaticPrism: return Color(red: 1.00, green: 0.18, blue: 0.58)  // #FF2E93
        case .dynamicPill: return Color(red: 0.75, green: 0.52, blue: 0.99)     // #C084FC
        case .biolumeDeepSea: return Color(red: 0.00, green: 0.90, blue: 1.00)  // #00E5FF
        case .cosmicNebula: return Color(red: 0.49, green: 0.23, blue: 0.93)    // #7C3AED
        case .solarGoldFlare: return Color(red: 0.92, green: 0.35, blue: 0.05)  // #EA580C
        case .holoPearl: return Color(red: 0.98, green: 0.66, blue: 0.83)       // #F9A8D4
        }
    }

    public var ringColors: [Color] {
        switch self {
        case .geminiPrism:
            return [
                Color.white.opacity(0.06),
                Color(red: 0.26, green: 0.52, blue: 0.96),
                Color(red: 0.61, green: 0.45, blue: 0.80),
                Color(red: 0.85, green: 0.40, blue: 0.44),
                Color(red: 0.20, green: 0.66, blue: 0.33),
                Color.white.opacity(0.06)
            ]
        case .auroraBreathing:
            return [
                Color(red: 0.00, green: 0.96, blue: 0.83),
                Color(red: 0.23, green: 0.53, blue: 1.00),
                Color(red: 0.66, green: 0.33, blue: 0.97),
                Color(red: 0.00, green: 0.96, blue: 0.83)
            ]
        case .chromaticPrism:
            return [
                Color(red: 1.00, green: 0.54, blue: 0.00),
                Color(red: 1.00, green: 0.18, blue: 0.58),
                Color(red: 0.47, green: 0.16, blue: 0.79),
                Color(red: 0.00, green: 0.82, blue: 1.00),
                Color(red: 1.00, green: 0.72, blue: 0.00),
                Color(red: 1.00, green: 0.54, blue: 0.00)
            ]
        case .dynamicPill:
            return [
                Color.white.opacity(0.08),
                Color(red: 0.38, green: 0.65, blue: 0.98),
                Color(red: 0.75, green: 0.52, blue: 0.99),
                Color(red: 0.22, green: 0.74, blue: 0.97),
                Color.white.opacity(0.08)
            ]
        case .biolumeDeepSea:
            return [
                Color.white.opacity(0.04),
                Color(red: 0.00, green: 1.00, blue: 0.53),
                Color(red: 0.00, green: 0.90, blue: 1.00),
                Color.white.opacity(0.04),
                Color(red: 0.00, green: 0.90, blue: 1.00),
                Color(red: 0.00, green: 1.00, blue: 0.53),
                Color.white.opacity(0.04)
            ]
        case .cosmicNebula:
            return [
                Color.white.opacity(0.05),
                Color(red: 0.49, green: 0.23, blue: 0.93),
                Color(red: 0.93, green: 0.28, blue: 0.60),
                Color(red: 0.22, green: 0.74, blue: 0.97),
                Color.white.opacity(0.05),
                Color(red: 0.75, green: 0.52, blue: 0.99),
                Color.white.opacity(0.05)
            ]
        case .solarGoldFlare:
            return [
                Color.white.opacity(0.05),
                Color(red: 0.92, green: 0.35, blue: 0.05),
                Color(red: 0.96, green: 0.62, blue: 0.04),
                Color(red: 1.00, green: 0.94, blue: 0.54),
                Color(red: 0.96, green: 0.62, blue: 0.04),
                Color.white.opacity(0.05)
            ]
        case .holoPearl:
            return [
                Color(red: 0.43, green: 0.91, blue: 0.72),
                Color(red: 0.58, green: 0.77, blue: 0.99),
                Color(red: 0.77, green: 0.71, blue: 0.99),
                Color(red: 0.98, green: 0.66, blue: 0.83),
                Color(red: 0.43, green: 0.91, blue: 0.72)
            ]
        }
    }
}
