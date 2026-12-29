import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - 1. Screenshot Capture Modes & Post-Capture Actions

public enum ScreenshotCaptureMode: String, CaseIterable, Identifiable, Sendable {
    case interactive = "interactive"
    case fullScreen = "fullScreen"
    case delayed3s = "delayed3s"
    case clipboard = "clipboard"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .interactive: return "区域 / 窗口智能截图"
        case .fullScreen: return "当前屏幕全屏截图"
        case .delayed3s: return "3 秒延时截图"
        case .clipboard: return "从剪贴板图片标注"
        }
    }

    public var symbolName: String {
        switch self {
        case .interactive: return "viewfinder"
        case .fullScreen: return "rectangle.inset.filled"
        case .delayed3s: return "timer"
        case .clipboard: return "doc.on.clipboard"
        }
    }
}

public enum ScreenshotAfterCaptureAction: String, CaseIterable, Identifiable, Sendable {
    case quickPreviewAndCopy = "quickPreviewAndCopy"
    case openEditorDirectly = "openEditorDirectly"
    case copyOnly = "copyOnly"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .quickPreviewAndCopy: return "自动写入剪贴板，并在右下角滑出液态玻璃快览卡片（可一键编辑、置顶贴图、保存）"
        case .openEditorDirectly: return "截图后立即自动复制并弹出标注编辑器窗口（最适合高频画框、画箭头、打码的用户）"
        case .copyOnly: return "仅将高清截图静默写入系统剪贴板，不弹出任何浮窗"
        }
    }
}

public enum ScreenshotSoundEffect: String, CaseIterable, Identifiable, Sendable {
    case screenCapture = "screenCapture"
    case hasselblad500C = "hasselblad500C"
    case fujiX100S = "fujiX100S"
    case leicaM10 = "leicaM10"
    case canonAE1 = "canonAE1"
    case polaroidSX70 = "polaroidSX70"
    case olympusTrip35 = "olympusTrip35"
    case nikonFM2 = "nikonFM2"
    case canon5DMk2 = "canon5DMk2"
    case sonyA7III = "sonyA7III"
    case rolleiflex = "rolleiflex"
    case nikonF4Wind = "nikonF4Wind"
    case custom = "custom"

    public var id: String { rawValue }

    /// All 11 bundled authentic CC0 real-camera shutter recordings.
    public static var bundledCameraEffects: [ScreenshotSoundEffect] {
        [
            .hasselblad500C,
            .fujiX100S,
            .leicaM10,
            .canonAE1,
            .polaroidSX70,
            .olympusTrip35,
            .nikonFM2,
            .canon5DMk2,
            .sonyA7III,
            .rolleiflex,
            .nikonF4Wind
        ]
    }

    /// The 12 built-in shutter options displayed in the symmetrical 6×2 Settings grid.
    public static var builtInGridEffects: [ScreenshotSoundEffect] {
        [.screenCapture] + bundledCameraEffects
    }

    public var title: String {
        switch self {
        case .screenCapture: return "macOS 原生"
        case .hasselblad500C: return "哈苏 Hasselblad 500C"
        case .fujiX100S: return "富士 Fujifilm X100S"
        case .leicaM10: return "徕卡 Leica M10"
        case .canonAE1: return "佳能 Canon AE-1"
        case .polaroidSX70: return "拍立得 Polaroid SX-70"
        case .olympusTrip35: return "奥林巴斯 Olympus Trip 35"
        case .nikonFM2: return "尼康 Nikon FM2"
        case .canon5DMk2: return "佳能 Canon 5D Mark II"
        case .sonyA7III: return "索尼 Sony A7 III"
        case .rolleiflex: return "禄来 Rolleiflex 双反"
        case .nikonF4Wind: return "尼康 Nikon F4 过片"
        case .custom: return "自定义快门音效"
        }
    }

    public var subtitle: String {
        switch self {
        case .screenCapture: return "系统内置经典截图快门声"
        case .hasselblad500C: return "中画幅厚重机械叶片与空间余韵"
        case .fujiX100S: return "轻柔清脆的镜间叶片声"
        case .leicaM10: return "克制干脆的旁轴金属微震"
        case .canonAE1: return "经典胶片单反反光板回弹声"
        case .polaroidSX70: return "咔哒快门伴随标志马达吐片声"
        case .olympusTrip35: return "利落轻快的复古街拍机械声"
        case .nikonFM2: return "全机械钛快门清亮金属脆响"
        case .canon5DMk2: return "全画幅旗舰单反沉稳棚拍质感"
        case .sonyA7III: return "现代全画幅微单利落双段快门"
        case .rolleiflex: return "经典中画幅双反温润叶片声"
        case .nikonF4Wind: return "复古胶片咔嚓伴随马达过片声"
        case .custom: return "导入本地 .wav / .m4a 快门声"
        }
    }

    public var bundledResourceName: String? {
        switch self {
        case .hasselblad500C: return "hasselblad_500c"
        case .fujiX100S: return "fuji_x100s"
        case .leicaM10: return "leica_m10"
        case .canonAE1: return "canon_ae1"
        case .polaroidSX70: return "polaroid_sx70"
        case .olympusTrip35: return "olympus_trip35"
        case .nikonFM2: return "nikon_fm2"
        case .canon5DMk2: return "canon_5d_mk2"
        case .sonyA7III: return "sony_a7iii"
        case .rolleiflex: return "rolleiflex"
        case .nikonF4Wind: return "nikon_f4_wind"
        case .screenCapture, .custom: return nil
        }
    }

    /// Seamlessly migrates legacy popup sound rawValues (`shutter`, `pop`, `glass`, `chime`, `tink`)
    /// or unknown values back to `.screenCapture`.
    public static func resolve(rawValue: String) -> ScreenshotSoundEffect {
        if let exact = ScreenshotSoundEffect(rawValue: rawValue) {
            return exact
        }
        return .screenCapture
    }

    public func play(customFileName: String? = nil) {
        ShutterSoundEngine.shared.play(effect: self, customFileName: customFileName)
    }
}

// MARK: - 2. Ten Annotation Tools (Digit Shortcuts 1~9 & 0)

public enum ScreenshotAnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case select = "select"
    case rectangle = "rectangle"
    case arrow = "arrow"
    case ellipse = "ellipse"
    case line = "line"
    case freehand = "freehand"
    case text = "text"
    case counter = "counter"
    case mosaic = "mosaic"
    case spotlight = "spotlight"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .select: return "选择"
        case .rectangle: return "矩形框"
        case .arrow: return "箭头"
        case .ellipse: return "椭圆"
        case .line: return "直线"
        case .freehand: return "画笔"
        case .text: return "文字"
        case .counter: return "序号"
        case .mosaic: return "马赛克"
        case .spotlight: return "聚光灯"
        }
    }

    public var tooltip: String {
        switch self {
        case .select: return "选择、拖动或按 Delete 删除已有标注 (快捷键 1)"
        case .rectangle: return "圆角高亮矩形框——最常用的绿框/红框重点标注 (快捷键 2)"
        case .arrow: return "流线型指向箭头标注 (快捷键 3)"
        case .ellipse: return "椭圆与圆圈高亮标注 (快捷键 4)"
        case .line: return "直线连接与分隔标注 (快捷键 5)"
        case .freehand: return "自由画笔涂鸦与荧光标记 (快捷键 6)"
        case .text: return "添加带胶囊底色或高对比描边的文字标注 (快捷键 7)"
        case .counter: return "点击画布自动递增 ① ② ③ 步骤序号贴纸 (快捷键 8)"
        case .mosaic: return "拖拽框选区域对底层图像进行真实像素块马赛克脱敏 (快捷键 9)"
        case .spotlight: return "聚光灯高亮——压暗周围背景，仅突出框选重点区域 (快捷键 0)"
        }
    }

    public var shortcutKey: String {
        switch self {
        case .select: return "1"
        case .rectangle: return "2"
        case .arrow: return "3"
        case .ellipse: return "4"
        case .line: return "5"
        case .freehand: return "6"
        case .text: return "7"
        case .counter: return "8"
        case .mosaic: return "9"
        case .spotlight: return "0"
        }
    }

    public var symbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .rectangle: return "rectangle"
        case .arrow: return "arrow.up.right"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .freehand: return "scribble.variable"
        case .text: return "textformat"
        case .counter: return "1.circle.fill"
        case .mosaic: return "checkerboard.rectangle"
        case .spotlight: return "light.max"
        }
    }

    public static func tool(forDigitKey key: String) -> ScreenshotAnnotationTool? {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.first { $0.shortcutKey == trimmed }
    }
}

// MARK: - 3. Canvas Backdrop Beautifier Styles

public enum ScreenshotBackdropStyle: String, CaseIterable, Identifiable, Sendable {
    case none = "none"
    case oceanGlass = "oceanGlass"
    case violetNebula = "violetNebula"
    case emeraldForest = "emeraldForest"
    case obsidianDark = "obsidianDark"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return "无衬底"
        case .oceanGlass: return "深海青蓝"
        case .violetNebula: return "星云幻紫"
        case .emeraldForest: return "翡翠森林"
        case .obsidianDark: return "曜石暗黑"
        }
    }

    public var gradientRGBStops: [(Double, Double, Double)] {
        switch self {
        case .none: return []
        case .oceanGlass:
            return [
                (0.06, 0.24, 0.48),
                (0.08, 0.48, 0.68),
                (0.14, 0.72, 0.86)
            ]
        case .violetNebula:
            return [
                (0.18, 0.10, 0.42),
                (0.42, 0.20, 0.74),
                (0.76, 0.32, 0.82)
            ]
        case .emeraldForest:
            return [
                (0.05, 0.24, 0.20),
                (0.09, 0.52, 0.40),
                (0.18, 0.78, 0.56)
            ]
        case .obsidianDark:
            return [
                (0.07, 0.08, 0.13),
                (0.12, 0.14, 0.22),
                (0.05, 0.06, 0.09)
            ]
        }
    }

    public var swiftUIGradient: LinearGradient {
        let stops = gradientRGBStops
        if stops.isEmpty {
            return LinearGradient(
                colors: [Color.black.opacity(0.25), Color.black.opacity(0.40)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: stops.map { Color(red: $0.0, green: $0.1, blue: $0.2) },
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public func paddingInPoints(for imagePointSize: CGSize) -> CGFloat {
        guard self != .none else { return 0 }
        let shortEdge = max(1, min(imagePointSize.width, imagePointSize.height))
        return min(72, max(28, (shortEdge * 0.085).rounded()))
    }

    public var innerCornerRadiusInPoints: CGFloat {
        self == .none ? 18 : 16
    }
}

// MARK: - 4. Annotation Palette Colors & Stroke Presets

public enum ScreenshotPaletteColor: String, CaseIterable, Identifiable, Equatable, Sendable {
    case emeraldGreen = "emeraldGreen"
    case coralRed = "coralRed"
    case amberOrange = "amberOrange"
    case electricCyan = "electricCyan"
    case nebulaViolet = "nebulaViolet"
    case pureWhite = "pureWhite"
    case obsidianBlack = "obsidianBlack"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .emeraldGreen: return "翡翠绿"
        case .coralRed: return "珊瑚红"
        case .amberOrange: return "琥珀橙"
        case .electricCyan: return "电光青"
        case .nebulaViolet: return "星云紫"
        case .pureWhite: return "纯白"
        case .obsidianBlack: return "曜石黑"
        }
    }

    public var hexString: String {
        switch self {
        case .emeraldGreen: return "#29D685"
        case .coralRed: return "#FF4D57"
        case .amberOrange: return "#FF9E29"
        case .electricCyan: return "#2ED1FA"
        case .nebulaViolet: return "#8F6BFA"
        case .pureWhite: return "#FFFFFF"
        case .obsidianBlack: return "#14171F"
        }
    }

    public var rgbComponents: (red: CGFloat, green: CGFloat, blue: CGFloat) {
        switch self {
        case .emeraldGreen: return (0.16, 0.84, 0.52)
        case .coralRed: return (1.00, 0.30, 0.34)
        case .amberOrange: return (1.00, 0.62, 0.16)
        case .electricCyan: return (0.18, 0.82, 0.98)
        case .nebulaViolet: return (0.56, 0.42, 0.98)
        case .pureWhite: return (1.00, 1.00, 1.00)
        case .obsidianBlack: return (0.08, 0.09, 0.12)
        }
    }

    public var swiftUIColor: Color {
        let c = rgbComponents
        return Color(red: c.red, green: c.green, blue: c.blue)
    }

    public var cgColor: CGColor {
        let c = rgbComponents
        return CGColor(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1.0)
    }

    public var contrastingTextCGColor: CGColor {
        switch self {
        case .pureWhite, .emeraldGreen, .amberOrange, .electricCyan:
            return CGColor(srgbRed: 0.05, green: 0.07, blue: 0.11, alpha: 1.0)
        case .coralRed, .nebulaViolet, .obsidianBlack:
            return CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        }
    }
}

public enum ScreenshotStrokeWidthPreset: String, CaseIterable, Identifiable, Equatable, Sendable {
    case thin = "thin"
    case regular = "regular"
    case bold = "bold"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .thin: return "细"
        case .regular: return "标准"
        case .bold: return "粗"
        }
    }

    public var strokePoints: CGFloat {
        switch self {
        case .thin: return 2.5
        case .regular: return 4.5
        case .bold: return 7.5
        }
    }

    public var mosaicBlockSize: CGFloat {
        switch self {
        case .thin: return 10
        case .regular: return 16
        case .bold: return 24
        }
    }
}
