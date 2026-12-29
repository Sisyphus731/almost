import AppKit
import CoreGraphics
import Foundation

// MARK: - Pure Layout & Geometry Calculator

public enum DockPreviewLayoutCalculator {
    public static let panelCornerRadius: CGFloat = 24
    public static let cardCornerRadius: CGFloat = 16
    public static let cardWidth: CGFloat = 260
    public static let cardHeight: CGFloat = 176
    public static let cardThumbnailWidth: CGFloat = 240
    public static let cardThumbnailHeight: CGFloat = 128
    public static let cardSpacing: CGFloat = 10
    public static let panelPadding: CGFloat = 12
    public static let panelHeaderHeight: CGFloat = 44
    public static let permissionBannerHeight: CGFloat = 38
    /// Vertical/horizontal clearance between the hovered Dock icon and the preview panel,
    /// sized so the preview panel sits cleanly above Apple's native Dock App Name tooltip bubble.
    public static let panelGap: CGFloat = 46
    public static let edgePadding: CGFloat = 10
    public static let panelStayMargin: CGFloat = 8
    public static let corridorMargin: CGFloat = 12

    // MARK: - Summary Formatting

    public static func windowCountSummaryText(count: Int) -> String {
        "已开启 \(max(0, count)) 个窗口"
    }

    // MARK: - Coordinate Conversion (AX Top-Left <-> AppKit Bottom-Left)

    public static func primaryScreenHeight() -> CGFloat {
        let menuBarScreen = NSScreen.screens.first {
            abs($0.frame.minX) < 0.5 && abs($0.frame.minY) < 0.5
        }
        return (menuBarScreen ?? NSScreen.main ?? NSScreen.screens.first)?.frame.maxY ?? 900
    }

    public static func axPoint(fromAppKit appKitPoint: CGPoint, primaryScreenHeight: CGFloat) -> CGPoint {
        CGPoint(x: appKitPoint.x, y: primaryScreenHeight - appKitPoint.y)
    }

    public static func appKitRect(fromAX axRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: axRect.minX,
            y: primaryScreenHeight - axRect.maxY,
            width: axRect.width,
            height: axRect.height
        )
    }

    public static func axRect(fromAppKit appKitRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: appKitRect.minX,
            y: primaryScreenHeight - appKitRect.maxY,
            width: appKitRect.width,
            height: appKitRect.height
        )
    }

    // MARK: - Dock Proximity & Geometric Hit-Testing

    public static func isPointNearDock(
        _ appKitPoint: CGPoint,
        screenFrame: CGRect,
        preferences: DockPreferences,
        extraMargin: CGFloat = 0
    ) -> Bool {
        guard screenFrame.width > 0, screenFrame.height > 0 else { return true }
        let band = preferences.dockProximityBand + max(0, extraMargin)
        switch preferences.orientation {
        case .bottom:
            return appKitPoint.y >= screenFrame.minY - 8 && appKitPoint.y <= screenFrame.minY + band
        case .left:
            return appKitPoint.x >= screenFrame.minX - 8 && appKitPoint.x <= screenFrame.minX + band
        case .right:
            return appKitPoint.x >= screenFrame.maxX - band && appKitPoint.x <= screenFrame.maxX + 8
        }
    }

    public static func hitTestTile(
        atAppKitPoint point: CGPoint,
        in tiles: [DockTileItem],
        tolerance: CGFloat = 2.0
    ) -> DockTileItem? {
        for tile in tiles where tile.isRunning {
            let expanded = tile.appKitFrame.insetBy(dx: -tolerance, dy: -tolerance)
            if expanded.contains(point) {
                return tile
            }
        }
        return nil
    }

    public static func hitTestTile(
        atAXPoint point: CGPoint,
        in tiles: [DockTileItem],
        tolerance: CGFloat = 2.0
    ) -> DockTileItem? {
        for tile in tiles where tile.isRunning {
            let expanded = tile.axFrame.insetBy(dx: -tolerance, dy: -tolerance)
            if expanded.contains(point) {
                return tile
            }
        }
        return nil
    }

    // MARK: - Panel Sizing & Positioning

    public static func visibleCardCount(
        windowCount: Int,
        screenVisibleFrame: CGRect,
        orientation: DockOrientation,
        cardWidth: CGFloat = cardWidth,
        cardHeight: CGFloat = cardHeight,
        spacing: CGFloat = cardSpacing,
        padding: CGFloat = panelPadding
    ) -> Int {
        let count = max(1, windowCount)
        let vertical = orientation.stacksVertically(isOverview: false)
        let cardExtent = vertical ? cardHeight : cardWidth
        let screenExtent = vertical ? screenVisibleFrame.height : screenVisibleFrame.width
        let maxExtent = max(
            cardExtent + padding * 2,
            min(screenExtent * 0.90, screenExtent - edgePadding * 2)
        )
        let capacity = max(1, Int((maxExtent - padding * 2 + spacing) / (cardExtent + spacing)))
        return min(count, capacity)
    }

    public static func panelSize(
        windowCount: Int,
        screenVisibleFrame: CGRect,
        orientation: DockOrientation,
        hasPermissionBanner: Bool = false,
        cardWidth: CGFloat = cardWidth,
        cardHeight: CGFloat = cardHeight,
        spacing: CGFloat = cardSpacing,
        padding: CGFloat = panelPadding
    ) -> CGSize {
        let count = max(1, windowCount)
        let vertical = orientation.stacksVertically(isOverview: false)
        let visibleCards = visibleCardCount(
            windowCount: count,
            screenVisibleFrame: screenVisibleFrame,
            orientation: orientation,
            cardWidth: cardWidth,
            cardHeight: cardHeight,
            spacing: spacing,
            padding: padding
        )

        let extraChromeHeight: CGFloat = hasPermissionBanner ? (permissionBannerHeight + 2) : 0
        let runLength = CGFloat(visibleCards) * (vertical ? cardHeight : cardWidth)
            + CGFloat(max(0, visibleCards - 1)) * spacing
            + padding * 2
        let minSingleCardWidth = cardWidth + padding * 2

        if vertical {
            let maxHeight = max(
                cardHeight + padding * 2 + extraChromeHeight,
                min(screenVisibleFrame.height * 0.90, screenVisibleFrame.height - edgePadding * 2)
            )
            let width = max(minSingleCardWidth, cardWidth + padding * 2)
            let height = min(runLength + extraChromeHeight, maxHeight)
            return CGSize(width: width, height: height)
        } else {
            let maxWidth = max(
                cardWidth + padding * 2,
                min(screenVisibleFrame.width * 0.92, screenVisibleFrame.width - edgePadding * 2)
            )
            let width = max(minSingleCardWidth, min(runLength, maxWidth))
            let height = cardHeight + padding * 2 + extraChromeHeight
            return CGSize(width: width, height: height)
        }
    }

    /// Expands a Dock tile's `appKitFrame` outward to its full magnified size (`preferences.hoverTileSize`)
    /// when Dock magnification is enabled, so the preview panel always clears both the magnified icon
    /// and Apple's native Dock App Name tooltip bubble even if sampled mid-animation.
    public static func effectiveHoverAnchorRect(
        for tileRect: CGRect,
        preferences: DockPreferences
    ) -> CGRect {
        let targetExtent = max(
            preferences.orientation == .bottom ? tileRect.height : tileRect.width,
            preferences.hoverTileSize
        )
        switch preferences.orientation {
        case .bottom:
            return CGRect(
                x: tileRect.minX,
                y: tileRect.minY,
                width: tileRect.width,
                height: targetExtent
            )
        case .left:
            return CGRect(
                x: tileRect.minX,
                y: tileRect.minY,
                width: targetExtent,
                height: tileRect.height
            )
        case .right:
            return CGRect(
                x: tileRect.maxX - targetExtent,
                y: tileRect.minY,
                width: targetExtent,
                height: tileRect.height
            )
        }
    }

    public static func panelFrame(
        anchorRect: CGRect,
        panelSize: CGSize,
        screenVisibleFrame: CGRect,
        orientation: DockOrientation,
        gap: CGFloat = panelGap,
        edgePadding: CGFloat = edgePadding
    ) -> CGRect {
        let width = min(panelSize.width, max(120, screenVisibleFrame.width - edgePadding * 2))
        let height = min(panelSize.height, max(100, screenVisibleFrame.height - edgePadding * 2))

        func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            min(max(value, lower), max(lower, upper))
        }

        let minX = screenVisibleFrame.minX + edgePadding
        let maxX = screenVisibleFrame.maxX - width - edgePadding
        let minY = screenVisibleFrame.minY + edgePadding
        let maxY = screenVisibleFrame.maxY - height - edgePadding

        let x: CGFloat
        let y: CGFloat

        switch orientation {
        case .bottom:
            x = clamp(anchorRect.midX - width / 2.0, lower: minX, upper: maxX)
            y = clamp(anchorRect.maxY + gap, lower: minY, upper: maxY)
        case .left:
            x = clamp(anchorRect.maxX + gap, lower: minX, upper: maxX)
            y = clamp(anchorRect.midY - height / 2.0, lower: minY, upper: maxY)
        case .right:
            x = clamp(anchorRect.minX - width - gap, lower: minX, upper: maxX)
            y = clamp(anchorRect.midY - height / 2.0, lower: minY, upper: maxY)
        }

        return CGRect(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded())
    }

    public static func overviewPanelFrame(
        groupCount: Int,
        totalWindowCount: Int,
        screenVisibleFrame: CGRect,
        hasPermissionBanner: Bool = false
    ) -> CGRect {
        let maxW = min(980, max(540, screenVisibleFrame.width - edgePadding * 4))
        let maxH = min(680, max(360, screenVisibleFrame.height - edgePadding * 4))

        let estimatedRows = max(1, min(3, groupCount))
        let contentHeight = CGFloat(estimatedRows) * (cardHeight + 52) + 88 + (hasPermissionBanner ? permissionBannerHeight : 0)
        let height = min(maxH, max(310, contentHeight))
        let width = min(maxW, max(580, CGFloat(min(max(2, totalWindowCount), 4)) * (cardWidth + cardSpacing) + 48))

        let originX = (screenVisibleFrame.midX - width / 2.0).rounded()
        let originY = (screenVisibleFrame.midY - height / 2.0).rounded()
        return CGRect(x: originX, y: originY, width: width.rounded(), height: height.rounded())
    }

    public static func hoverCorridor(
        iconFrame: CGRect,
        panelFrame: CGRect,
        orientation: DockOrientation,
        margin: CGFloat = corridorMargin
    ) -> DockHoverCorridor {
        let expandedIcon = iconFrame.insetBy(dx: -margin, dy: -margin)
        let expandedPanel = panelFrame.insetBy(dx: -panelStayMargin, dy: -panelStayMargin)

        let bridge: CGRect
        switch orientation {
        case .bottom:
            let lowerY = min(iconFrame.maxY, panelFrame.minY)
            let upperY = max(iconFrame.maxY, panelFrame.minY)
            bridge = CGRect(
                x: iconFrame.minX - margin,
                y: lowerY,
                width: iconFrame.width + margin * 2,
                height: max(4, upperY - lowerY + margin)
            )
        case .left:
            let lowerX = min(iconFrame.maxX, panelFrame.minX)
            let upperX = max(iconFrame.maxX, panelFrame.minX)
            bridge = CGRect(
                x: lowerX,
                y: iconFrame.minY - margin,
                width: max(4, upperX - lowerX + margin),
                height: iconFrame.height + margin * 2
            )
        case .right:
            let lowerX = min(panelFrame.maxX, iconFrame.minX)
            let upperX = max(panelFrame.maxX, iconFrame.minX)
            bridge = CGRect(
                x: lowerX - margin,
                y: iconFrame.minY - margin,
                width: max(4, upperX - lowerX + margin),
                height: iconFrame.height + margin * 2
            )
        }

        return DockHoverCorridor(rects: [expandedIcon, expandedPanel, bridge])
    }
}
