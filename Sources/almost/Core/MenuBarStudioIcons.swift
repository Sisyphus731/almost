import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - 1. Three New Bespoke Self-Drawn Vector Theme Packs (18 Studio Icons)

public enum StudioVectorPack: String, CaseIterable, Identifiable, Sendable {
    case pixelRetro = "pixelRetro"
    case geometricOptics = "geometricOptics"
    case duotoneCraft = "duotoneCraft"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pixelRetro: return "复古像素风"
        case .geometricOptics: return "精致几何光学"
        case .duotoneCraft: return "克制双色点彩"
        }
    }

    public var subtitle: String {
        switch self {
        case .pixelRetro: return "12×12 像素点阵手绘"
        case .geometricOptics: return "极简几何与光学线条"
        case .duotoneCraft: return "单色骨架 + 克制语义微点"
        }
    }

    public var symbolName: String {
        switch self {
        case .pixelRetro: return "square.grid.3x3"
        case .geometricOptics: return "hexagon"
        case .duotoneCraft: return "paintpalette"
        }
    }

    public var icons: [StudioVectorIcon] {
        StudioVectorIcon.allCases.filter { $0.pack == self }
    }
}

public enum StudioVectorIcon: String, CaseIterable, Identifiable, Codable, Sendable {
    // 复古像素风 (6)
    case pixelCat = "pixelCat"
    case pixelSmile = "pixelSmile"
    case pixelRocket = "pixelRocket"
    case pixelHeart = "pixelHeart"
    case pixelCamera = "pixelCamera"
    case pixelCoffee = "pixelCoffee"

    // 精致几何光学 (6)
    case hexAperture = "hexAperture"
    case prismLens = "prismLens"
    case concentricTarget = "concentricTarget"
    case mobiusOrbit = "mobiusOrbit"
    case eclipseRings = "eclipseRings"
    case goldenGrid = "goldenGrid"

    // 克制双色点彩 (6)
    case duotoneDrop = "duotoneDrop"
    case duotoneSun = "duotoneSun"
    case duotoneCompass = "duotoneCompass"
    case duotoneShutter = "duotoneShutter"
    case duotoneLeaf = "duotoneLeaf"
    case duotoneStar = "duotoneStar"

    public var id: String { rawValue }

    public var pack: StudioVectorPack {
        switch self {
        case .pixelCat, .pixelSmile, .pixelRocket, .pixelHeart, .pixelCamera, .pixelCoffee:
            return .pixelRetro
        case .hexAperture, .prismLens, .concentricTarget, .mobiusOrbit, .eclipseRings, .goldenGrid:
            return .geometricOptics
        case .duotoneDrop, .duotoneSun, .duotoneCompass, .duotoneShutter, .duotoneLeaf, .duotoneStar:
            return .duotoneCraft
        }
    }

    public var title: String {
        switch self {
        case .pixelCat: return "像素小猫"
        case .pixelSmile: return "像素笑脸"
        case .pixelRocket: return "像素飞船"
        case .pixelHeart: return "像素爱心"
        case .pixelCamera: return "像素相机"
        case .pixelCoffee: return "像素热咖"
        case .hexAperture: return "六角光圈"
        case .prismLens: return "光学棱镜"
        case .concentricTarget: return "同心焦环"
        case .mobiusOrbit: return "双轨环流"
        case .eclipseRings: return "日蚀双环"
        case .goldenGrid: return "黄金分割"
        case .duotoneDrop: return "青点水滴"
        case .duotoneSun: return "暖阳微点"
        case .duotoneCompass: return "丹青指北"
        case .duotoneShutter: return "琥珀快门"
        case .duotoneLeaf: return "翠玉新叶"
        case .duotoneStar: return "星蓝芒印"
        }
    }

    public var supportsDuotoneAccent: Bool {
        pack == .duotoneCraft
    }

    public var duotoneAccentNSColor: NSColor {
        switch self {
        case .duotoneDrop:
            return NSColor(srgbRed: 0.14, green: 0.68, blue: 0.96, alpha: 1)
        case .duotoneSun:
            return NSColor(srgbRed: 0.96, green: 0.64, blue: 0.14, alpha: 1)
        case .duotoneCompass:
            return NSColor(srgbRed: 0.92, green: 0.30, blue: 0.26, alpha: 1)
        case .duotoneShutter:
            return NSColor(srgbRed: 0.95, green: 0.58, blue: 0.14, alpha: 1)
        case .duotoneLeaf:
            return NSColor(srgbRed: 0.18, green: 0.78, blue: 0.46, alpha: 1)
        case .duotoneStar:
            return NSColor(srgbRed: 0.32, green: 0.54, blue: 0.98, alpha: 1)
        default:
            return NSColor.controlAccentColor
        }
    }
}

// MARK: - 2. Custom Menu Bar Icon Override Model

public enum MenuBarCustomIconSource: Equatable, Codable, Sendable {
    case none
    case studio(StudioVectorIcon)
    case emoji(String)
    case imageFile(fileName: String, displayName: String)

    public var isCustomActive: Bool {
        self != .none
    }

    public var displayTitle: String? {
        switch self {
        case .none:
            return nil
        case .studio(let icon):
            return icon.title
        case .emoji(let value):
            return "Emoji · \(value)"
        case .imageFile(_, let displayName):
            return displayName.isEmpty ? "自定义图片" : displayName
        }
    }

    public var sourceTag: String? {
        switch self {
        case .none:
            return nil
        case .studio(let icon):
            return icon.pack.title
        case .emoji:
            return "自定义 Emoji"
        case .imageFile:
            return "自定义图片"
        }
    }

    public func encodeToStorageString() -> String? {
        guard self != .none else { return nil }
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func decode(fromStorageString raw: String?) -> MenuBarCustomIconSource {
        guard let raw, !raw.isEmpty, let data = raw.data(using: .utf8) else {
            return .none
        }
        return (try? JSONDecoder().decode(MenuBarCustomIconSource.self, from: data)) ?? .none
    }
}

// MARK: - 3. Bespoke Vector Renderer & Custom Emoji / PNG / SVG 18×18 Retina Importer

public enum CustomMenuBarIconStore {
    public static let curatedEmojis: [String] = [
        "⚡️", "✨", "📷", "🎯", "☕️", "🦊",
        "🌙", "🔥", "🍀", "💎", "🎧", "🚀"
    ]

    public static var defaultStorageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("almost/custom-menubar-icons", isDirectory: true)
    }

    /// Extracts a single sanitized grapheme cluster (Emoji or symbol) from arbitrary user text.
    public static func sanitizeEmojiInput(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return nil }
        return String(first)
    }

    /// Imports a local PNG / SVG / JPEG / TIFF / PDF file, center-crops to square,
    /// renders at crisp 18×18 pt @2x (36×36 px), and persists as PNG in the storage directory.
    public static func importImage(
        from sourceURL: URL,
        storageDirectory: URL = defaultStorageDirectory
    ) throws -> (fileName: String, displayName: String) {
        guard let sourceImage = NSImage(contentsOf: sourceURL),
              sourceImage.size.width > 0,
              sourceImage.size.height > 0
        else {
            throw NSError(
                domain: "almost.CustomMenuBarIconStore",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "无法解析所选图片文件，请选择有效的 PNG 或 SVG 图标。"]
            )
        }

        let croppedPNGData = try renderCroppedRetinaPNGData(from: sourceImage)
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)

        let fileName = "custom-icon-\(UUID().uuidString.prefix(8)).png"
        let destinationURL = storageDirectory.appendingPathComponent(fileName)
        try croppedPNGData.write(to: destinationURL, options: .atomic)

        // Prune stale previous custom icons to keep storage tidy (keep latest 3 files).
        pruneOldCustomIcons(in: storageDirectory, keepingFileName: fileName)

        let displayName = sourceURL.deletingPathExtension().lastPathComponent
        return (fileName, displayName.isEmpty ? "自定义图标" : String(displayName.prefix(18)))
    }

    public static func renderCroppedRetinaPNGData(from sourceImage: NSImage) throws -> Data {
        let pixelSize = 36 // 18pt × 2x Retina
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(
                domain: "almost.CustomMenuBarIconStore",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "创建高清图标画布失败。"]
            )
        }
        rep.size = NSSize(width: 18, height: 18)

        NSGraphicsContext.saveGraphicsState()
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            NSGraphicsContext.restoreGraphicsState()
            throw NSError(domain: "almost.CustomMenuBarIconStore", code: 3)
        }
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        let srcSize = sourceImage.size
        let side = min(srcSize.width, srcSize.height)
        let cropRect = NSRect(
            x: (srcSize.width - side) * 0.5,
            y: (srcSize.height - side) * 0.5,
            width: side,
            height: side
        )
        let targetRect = NSRect(x: 1, y: 1, width: 16, height: 16)
        sourceImage.draw(in: targetRect, from: cropRect, operation: .sourceOver, fraction: 1.0)
        ctx.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "almost.CustomMenuBarIconStore", code: 4)
        }
        return pngData
    }

    private static func pruneOldCustomIcons(in directory: URL, keepingFileName: String) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        let oldFiles = files
            .filter { $0.lastPathComponent != keepingFileName && $0.pathExtension.lowercased() == "png" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
        for stale in oldFiles.dropFirst(2) {
            try? FileManager.default.removeItem(at: stale)
        }
    }

    public static func loadCustomImage(
        fileName: String,
        renderAsTemplate: Bool,
        storageDirectory: URL = defaultStorageDirectory
    ) -> NSImage? {
        let url = storageDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let image = NSImage(data: data),
              image.size.width > 0,
              image.size.height > 0
        else {
            return nil
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = renderAsTemplate
        return image
    }

    public static func renderEmojiGlyph(
        _ emoji: String,
        renderAsTemplate: Bool
    ) -> NSImage {
        let pixelSize = 36
        let canvasSize = NSSize(width: 18, height: 18)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSize,
            pixelsHigh: pixelSize,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            let fallback = NSImage(size: canvasSize)
            fallback.isTemplate = renderAsTemplate
            return fallback
        }
        rep.size = canvasSize

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13.5),
                .foregroundColor: NSColor.black
            ]
            let attrStr = NSAttributedString(string: emoji, attributes: attrs)
            let strSize = attrStr.size()
            let drawRect = NSRect(
                x: (canvasSize.width - strSize.width) * 0.5,
                y: (canvasSize.height - strSize.height) * 0.5 - 0.5,
                width: strSize.width,
                height: strSize.height
            )
            attrStr.draw(in: drawRect)
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: canvasSize)
        image.addRepresentation(rep)
        image.isTemplate = renderAsTemplate
        return image
    }

    /// Resolves the active 18×18 menu bar glyph for `FeatureToggles`, supporting classic 40 icons,
    /// 18 studio vector icons, custom Emoji, and imported PNG/SVG with safe fallback.
    public static func resolveActiveMenuBarGlyph(
        toggles: FeatureToggles,
        isDarkBar: Bool = true,
        storageDirectory: URL = defaultStorageDirectory
    ) -> NSImage {
        switch toggles.customMenuBarIconSource {
        case .none:
            return MenuBarIconRenderer.makeMenuBarGlyph(style: toggles.selectedMenuBarIcon)
        case .studio(let studioIcon):
            return StudioVectorIconRenderer.render(
                icon: studioIcon,
                renderAsTemplate: toggles.customMenuBarIconTemplate,
                isDarkBar: isDarkBar
            )
        case .emoji(let emoji):
            return renderEmojiGlyph(emoji, renderAsTemplate: toggles.customMenuBarIconTemplate)
        case .imageFile(let fileName, _):
            if let loaded = loadCustomImage(
                fileName: fileName,
                renderAsTemplate: toggles.customMenuBarIconTemplate,
                storageDirectory: storageDirectory
            ) {
                return loaded
            }
            return MenuBarIconRenderer.makeMenuBarGlyph(style: toggles.selectedMenuBarIcon)
        }
    }
}

// MARK: - 4. Crisp Self-Drawn CoreGraphics Vector Engine (Pixel Retro / Geometric Optics / Duotone Craft)

public enum StudioVectorIconRenderer {
    public static func render(
        icon: StudioVectorIcon,
        renderAsTemplate: Bool = true,
        isDarkBar: Bool = true
    ) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let useDuotoneColor = icon.supportsDuotoneAccent && !renderAsTemplate

        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.saveGState()
            let baseInk: NSColor = useDuotoneColor
                ? (isDarkBar ? NSColor.white.withAlphaComponent(0.92) : NSColor.black.withAlphaComponent(0.86))
                : NSColor.black
            ctx.setStrokeColor(baseInk.cgColor)
            ctx.setFillColor(baseInk.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            switch icon.pack {
            case .pixelRetro:
                drawPixelIcon(icon, in: ctx, rect: rect)
            case .geometricOptics:
                drawGeometricIcon(icon, in: ctx, rect: rect)
            case .duotoneCraft:
                let accentColor = useDuotoneColor ? icon.duotoneAccentNSColor : baseInk
                drawDuotoneIcon(icon, in: ctx, rect: rect, baseInk: baseInk, accentInk: accentColor)
            }

            ctx.restoreGState()
            return true
        }
        image.isTemplate = !useDuotoneColor
        return image
    }

    // MARK: Pack 1 — 复古像素风 (12×12 Pixel Grid)

    private static func drawPixelIcon(_ icon: StudioVectorIcon, in ctx: CGContext, rect: NSRect) {
        let grid: [String]
        switch icon {
        case .pixelCat:
            grid = [
                "............",
                ".#........#.",
                ".##......##.",
                ".###....###.",
                ".##########.",
                "###..##..###",
                "###..##..###",
                "############",
                ".####..####.",
                "..########..",
                "...######...",
                "............"
            ]
        case .pixelSmile:
            grid = [
                "...######...",
                ".##......##.",
                ".#........#.",
                "#..##..##..#",
                "#..##..##..#",
                "#..........#",
                "#..#....#..#",
                "#...####...#",
                ".#........#.",
                ".##......##.",
                "...######...",
                "............"
            ]
        case .pixelRocket:
            grid = [
                ".....##.....",
                "....####....",
                "...######...",
                "...##..##...",
                "...######...",
                "..########..",
                ".##.####.##.",
                ".#..####..#.",
                "....####....",
                "...##..##...",
                "....#..#....",
                ".....##....."
            ]
        case .pixelHeart:
            grid = [
                "............",
                ".###....###.",
                "#####..#####",
                "############",
                "############",
                "############",
                ".##########.",
                "..########..",
                "...######...",
                "....####....",
                ".....##.....",
                "............"
            ]
        case .pixelCamera:
            grid = [
                "............",
                "....####....",
                ".#..####....",
                "############",
                "##########.#",
                "####....####",
                "###..##..###",
                "###..##..###",
                "####....####",
                "############",
                "............",
                "............"
            ]
        case .pixelCoffee:
            grid = [
                "...#...#....",
                "....#...#...",
                "............",
                ".#########..",
                ".########.##",
                ".########..#",
                ".########.##",
                ".#########..",
                "..#######...",
                "............",
                ".##########.",
                "............"
            ]
        default:
            grid = []
        }

        let cell: CGFloat = 1.2
        let total = CGFloat(grid.count) * cell
        let originX = (rect.width - total) * 0.5
        let originY = (rect.height - total) * 0.5

        ctx.setShouldAntialias(false)
        for (rowIdx, row) in grid.enumerated() {
            for (colIdx, ch) in row.enumerated() where ch == "#" {
                let x = originX + CGFloat(colIdx) * cell
                let y = originY + CGFloat(grid.count - 1 - rowIdx) * cell
                ctx.fill(CGRect(x: x, y: y, width: cell, height: cell))
            }
        }
        ctx.setShouldAntialias(true)
    }

    // MARK: Pack 2 — 精致几何光学 (Razor-Sharp Vector Geometry)

    private static func drawGeometricIcon(_ icon: StudioVectorIcon, in ctx: CGContext, rect: NSRect) {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        ctx.setLineWidth(1.35)

        switch icon {
        case .hexAperture:
            let outer = regularPolygonPath(center: c, radius: 6.8, sides: 6, rotation: .pi / 6)
            ctx.addPath(outer)
            ctx.strokePath()
            let inner = regularPolygonPath(center: c, radius: 3.1, sides: 6, rotation: 0)
            ctx.addPath(inner)
            ctx.strokePath()
            for i in 0..<6 {
                let a = CGFloat(i) * (.pi / 3.0)
                let p1 = CGPoint(x: c.x + cos(a) * 3.1, y: c.y + sin(a) * 3.1)
                let p2 = CGPoint(x: c.x + cos(a + 0.52) * 6.5, y: c.y + sin(a + 0.52) * 6.5)
                ctx.move(to: p1)
                ctx.addLine(to: p2)
            }
            ctx.setLineWidth(1.0)
            ctx.strokePath()

        case .prismLens:
            let tri = CGMutablePath()
            tri.move(to: CGPoint(x: c.x, y: c.y + 6.4))
            tri.addLine(to: CGPoint(x: c.x + 6.2, y: c.y - 4.6))
            tri.addLine(to: CGPoint(x: c.x - 6.2, y: c.y - 4.6))
            tri.closeSubpath()
            ctx.addPath(tri)
            ctx.strokePath()
            ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: c.x - 6.8, y: c.y + 0.4))
            ctx.addLine(to: CGPoint(x: c.x - 2.3, y: c.y + 0.4))
            ctx.move(to: CGPoint(x: c.x + 2.3, y: c.y + 1.0))
            ctx.addLine(to: CGPoint(x: c.x + 6.8, y: c.y + 2.5))
            ctx.move(to: CGPoint(x: c.x + 2.3, y: c.y - 0.6))
            ctx.addLine(to: CGPoint(x: c.x + 6.8, y: c.y - 1.8))
            ctx.strokePath()

        case .concentricTarget:
            ctx.strokeEllipse(in: CGRect(x: c.x - 6.6, y: c.y - 6.6, width: 13.2, height: 13.2))
            ctx.setLineWidth(1.15)
            ctx.strokeEllipse(in: CGRect(x: c.x - 3.6, y: c.y - 3.6, width: 7.2, height: 7.2))
            ctx.fillEllipse(in: CGRect(x: c.x - 1.3, y: c.y - 1.3, width: 2.6, height: 2.6))

        case .mobiusOrbit:
            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: 0.48)
            ctx.strokeEllipse(in: CGRect(x: -7.0, y: -3.0, width: 14.0, height: 6.0))
            ctx.rotate(by: -0.96)
            ctx.strokeEllipse(in: CGRect(x: -7.0, y: -3.0, width: 14.0, height: 6.0))
            ctx.restoreGState()
            ctx.fillEllipse(in: CGRect(x: c.x - 1.4, y: c.y - 1.4, width: 2.8, height: 2.8))

        case .eclipseRings:
            ctx.strokeEllipse(in: CGRect(x: c.x - 6.2, y: c.y - 5.2, width: 10.4, height: 10.4))
            ctx.fillEllipse(in: CGRect(x: c.x - 1.2, y: c.y - 4.0, width: 8.0, height: 8.0))

        case .goldenGrid:
            let box = CGRect(x: c.x - 6.2, y: c.y - 5.2, width: 12.4, height: 10.4)
            let rounded = CGPath(roundedRect: box, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            ctx.addPath(rounded)
            ctx.strokePath()
            ctx.setLineWidth(1.0)
            let splitX = box.minX + box.width * 0.618
            ctx.move(to: CGPoint(x: splitX, y: box.minY))
            ctx.addLine(to: CGPoint(x: splitX, y: box.maxY))
            let splitY = box.minY + box.height * 0.382
            ctx.move(to: CGPoint(x: splitX, y: splitY))
            ctx.addLine(to: CGPoint(x: box.maxX, y: splitY))
            ctx.strokePath()

        default:
            break
        }
    }

    // MARK: Pack 3 — 克制双色点彩 (Monochrome Frame + 1 Semantic Accent Point)

    private static func drawDuotoneIcon(
        _ icon: StudioVectorIcon,
        in ctx: CGContext,
        rect: NSRect,
        baseInk: NSColor,
        accentInk: NSColor
    ) {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        ctx.setLineWidth(1.45)
        ctx.setStrokeColor(baseInk.cgColor)
        ctx.setFillColor(baseInk.cgColor)

        switch icon {
        case .duotoneDrop:
            let drop = CGMutablePath()
            drop.move(to: CGPoint(x: c.x, y: c.y + 6.6))
            drop.addCurve(to: CGPoint(x: c.x - 5.2, y: c.y - 1.6), control1: CGPoint(x: c.x - 2.6, y: c.y + 2.8), control2: CGPoint(x: c.x - 5.2, y: c.y + 0.5))
            drop.addArc(center: CGPoint(x: c.x, y: c.y - 1.6), radius: 5.2, startAngle: .pi, endAngle: 0, clockwise: false)
            drop.addCurve(to: CGPoint(x: c.x, y: c.y + 6.6), control1: CGPoint(x: c.x + 5.2, y: c.y + 0.5), control2: CGPoint(x: c.x + 2.6, y: c.y + 2.8))
            drop.closeSubpath()
            ctx.addPath(drop)
            ctx.strokePath()
            ctx.setFillColor(accentInk.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - 1.8, y: c.y - 3.6, width: 3.6, height: 3.6))

        case .duotoneSun:
            ctx.strokeEllipse(in: CGRect(x: c.x - 5.8, y: c.y - 5.8, width: 11.6, height: 11.6))
            ctx.setFillColor(accentInk.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5.0, height: 5.0))

        case .duotoneCompass:
            ctx.strokeEllipse(in: CGRect(x: c.x - 6.6, y: c.y - 6.6, width: 13.2, height: 13.2))
            let south = CGMutablePath()
            south.move(to: CGPoint(x: c.x - 2.0, y: c.y))
            south.addLine(to: CGPoint(x: c.x + 2.0, y: c.y))
            south.addLine(to: CGPoint(x: c.x - 2.4, y: c.y - 4.0))
            south.closeSubpath()
            ctx.addPath(south)
            ctx.fillPath()

            ctx.setFillColor(accentInk.cgColor)
            let north = CGMutablePath()
            north.move(to: CGPoint(x: c.x - 2.0, y: c.y))
            north.addLine(to: CGPoint(x: c.x + 2.0, y: c.y))
            north.addLine(to: CGPoint(x: c.x + 2.4, y: c.y + 4.0))
            north.closeSubpath()
            ctx.addPath(north)
            ctx.fillPath()

        case .duotoneShutter:
            let body = CGRect(x: c.x - 6.8, y: c.y - 4.6, width: 13.6, height: 9.2)
            ctx.addPath(CGPath(roundedRect: body, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil))
            ctx.strokePath()
            ctx.strokeEllipse(in: CGRect(x: c.x - 2.8, y: c.y - 2.8, width: 5.6, height: 5.6))
            ctx.setFillColor(accentInk.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x + 3.2, y: c.y + 1.6, width: 2.2, height: 2.2))

        case .duotoneLeaf:
            let leaf = CGMutablePath()
            leaf.move(to: CGPoint(x: c.x - 5.2, y: c.y - 5.2))
            leaf.addQuadCurve(to: CGPoint(x: c.x + 5.6, y: c.y + 5.4), control: CGPoint(x: c.x - 5.6, y: c.y + 5.2))
            leaf.addQuadCurve(to: CGPoint(x: c.x - 5.2, y: c.y - 5.2), control: CGPoint(x: c.x + 5.4, y: c.y - 5.4))
            ctx.addPath(leaf)
            ctx.strokePath()
            ctx.setFillColor(accentInk.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - 1.6, y: c.y - 1.6, width: 3.4, height: 3.4))

        case .duotoneStar:
            let star = CGMutablePath()
            for i in 0..<8 {
                let a = CGFloat(i) * (.pi / 4.0)
                let r: CGFloat = (i % 2 == 0) ? 6.6 : 2.3
                let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
            }
            star.closeSubpath()
            ctx.addPath(star)
            ctx.strokePath()
            ctx.setFillColor(accentInk.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - 1.7, y: c.y - 1.7, width: 3.4, height: 3.4))

        default:
            break
        }
    }

    private static func regularPolygonPath(center: CGPoint, radius: CGFloat, sides: Int, rotation: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for i in 0..<sides {
            let angle = rotation + CGFloat(i) * (2.0 * .pi / CGFloat(sides))
            let pt = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}
