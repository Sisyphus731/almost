import CoreGraphics
import Foundation

// MARK: - 5. Annotation Item Data Model

public struct ScreenshotAnnotationItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var tool: ScreenshotAnnotationTool
    public var startPoint: CGPoint
    public var endPoint: CGPoint
    public var points: [CGPoint]
    public var text: String
    public var counterNumber: Int
    public var color: ScreenshotPaletteColor
    public var strokeWidth: CGFloat
    public var isFilledCapsuleText: Bool
    public var mosaicBlockSize: CGFloat

    public init(
        id: UUID = UUID(),
        tool: ScreenshotAnnotationTool,
        startPoint: CGPoint,
        endPoint: CGPoint,
        points: [CGPoint] = [],
        text: String = "",
        counterNumber: Int = 1,
        color: ScreenshotPaletteColor = .emeraldGreen,
        strokeWidth: CGFloat = ScreenshotStrokeWidthPreset.regular.strokePoints,
        isFilledCapsuleText: Bool = true,
        mosaicBlockSize: CGFloat = 16.0
    ) {
        self.id = id
        self.tool = tool
        self.startPoint = startPoint
        self.endPoint = endPoint
        self.points = points
        self.text = text
        self.counterNumber = counterNumber
        self.color = color
        self.strokeWidth = strokeWidth
        self.isFilledCapsuleText = isFilledCapsuleText
        self.mosaicBlockSize = mosaicBlockSize
    }

    public var boundingRect: CGRect {
        switch tool {
        case .rectangle, .ellipse, .mosaic, .spotlight, .line, .arrow:
            return ScreenshotSelectionGeometry.normalizedSelectionRect(from: startPoint, to: endPoint)
        case .freehand:
            let allPoints = points.isEmpty ? [startPoint, endPoint] : points
            guard let first = allPoints.first else {
                return CGRect(origin: startPoint, size: .zero)
            }
            var minX = first.x
            var minY = first.y
            var maxX = first.x
            var maxY = first.y
            for pt in allPoints {
                minX = min(minX, pt.x)
                minY = min(minY, pt.y)
                maxX = max(maxX, pt.x)
                maxY = max(maxY, pt.y)
            }
            let pad = max(4, strokeWidth)
            return CGRect(
                x: minX - pad,
                y: minY - pad,
                width: max(8, (maxX - minX) + pad * 2),
                height: max(8, (maxY - minY) + pad * 2)
            )
        case .counter:
            let radius = max(14, strokeWidth * 3.4)
            return CGRect(
                x: startPoint.x - radius,
                y: startPoint.y - radius,
                width: radius * 2,
                height: radius * 2
            )
        case .text:
            let fontSize = max(14, strokeWidth * 4.4)
            let charCount = max(2, CGFloat(text.count))
            let estimatedWidth = max(56, charCount * fontSize * 0.78 + 24)
            let estimatedHeight = fontSize * 1.55 + 10
            return CGRect(
                x: startPoint.x,
                y: startPoint.y - estimatedHeight * 0.5,
                width: estimatedWidth,
                height: estimatedHeight
            )
        case .select:
            return ScreenshotSelectionGeometry.normalizedSelectionRect(from: startPoint, to: endPoint)
        }
    }

    public var hasMeaningfulGeometry: Bool {
        switch tool {
        case .counter:
            return true
        case .text:
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .freehand:
            return points.count >= 2
        case .rectangle, .ellipse, .mosaic, .spotlight:
            let r = boundingRect
            return r.width >= 4 && r.height >= 4
        case .arrow, .line:
            let dx = endPoint.x - startPoint.x
            let dy = endPoint.y - startPoint.y
            return hypot(dx, dy) >= 6
        case .select:
            return false
        }
    }

    public func hitTest(point: CGPoint, tolerance: CGFloat = 10.0) -> Bool {
        switch tool {
        case .counter, .text, .mosaic, .spotlight:
            return boundingRect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case .rectangle:
            let rect = boundingRect
            let outer = rect.insetBy(dx: -tolerance - strokeWidth * 0.5, dy: -tolerance - strokeWidth * 0.5)
            guard outer.contains(point) else { return false }
            let inner = rect.insetBy(dx: tolerance + strokeWidth * 0.5, dy: tolerance + strokeWidth * 0.5)
            if inner.width > 8 && inner.height > 8 {
                return !inner.contains(point)
            }
            return true
        case .ellipse:
            let rect = boundingRect.insetBy(dx: -tolerance, dy: -tolerance)
            return rect.contains(point)
        case .line, .arrow:
            return ScreenshotSelectionGeometry.distanceFromPoint(point, toSegmentFrom: startPoint, to: endPoint)
                <= (tolerance + strokeWidth * 0.6)
        case .freehand:
            guard points.count >= 2 else {
                return boundingRect.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
            }
            for i in 0..<(points.count - 1) {
                let d = ScreenshotSelectionGeometry.distanceFromPoint(
                    point,
                    toSegmentFrom: points[i],
                    to: points[i + 1]
                )
                if d <= (tolerance + strokeWidth * 0.6) {
                    return true
                }
            }
            return false
        case .select:
            return false
        }
    }

    public func translated(by delta: CGSize) -> ScreenshotAnnotationItem {
        var copy = self
        copy.startPoint = CGPoint(x: startPoint.x + delta.width, y: startPoint.y + delta.height)
        copy.endPoint = CGPoint(x: endPoint.x + delta.width, y: endPoint.y + delta.height)
        if !points.isEmpty {
            copy.points = points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }
        }
        return copy
    }
}

// MARK: - 6. Capturable Window & Capture Result Models

public struct ScreenshotCapturableWindow: Identifiable, Equatable, Sendable {
    public let windowID: CGWindowID
    public let ownerPID: pid_t
    public let ownerName: String
    public let title: String
    public let appKitFrame: CGRect
    public let cgBounds: CGRect
    public let layer: Int
    public let isCaptureProtected: Bool

    public var id: CGWindowID { windowID }

    public init(
        windowID: CGWindowID,
        ownerPID: pid_t,
        ownerName: String,
        title: String,
        appKitFrame: CGRect,
        cgBounds: CGRect,
        layer: Int = 0,
        isCaptureProtected: Bool = false
    ) {
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.title = title
        self.appKitFrame = appKitFrame
        self.cgBounds = cgBounds
        self.layer = layer
        self.isCaptureProtected = isCaptureProtected
    }

    public var displayLabel: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let dimensions = "\(Int(appKitFrame.width.rounded())) × \(Int(appKitFrame.height.rounded()))"
        if trimmedTitle.isEmpty || trimmedTitle == ownerName {
            return "\(ownerName) · \(dimensions)"
        }
        return "\(ownerName) — \(trimmedTitle) · \(dimensions)"
    }
}

public struct ScreenshotCaptureResult: Identifiable, Sendable {
    public let id: UUID
    public let cgImage: CGImage
    public let pointSize: CGSize
    public let scaleFactor: CGFloat
    public let capturedAt: Date
    public let sourceMode: ScreenshotCaptureMode
    public let windowTitle: String?

    public init(
        id: UUID = UUID(),
        cgImage: CGImage,
        pointSize: CGSize? = nil,
        scaleFactor: CGFloat = 2.0,
        capturedAt: Date = Date(),
        sourceMode: ScreenshotCaptureMode = .interactive,
        windowTitle: String? = nil
    ) {
        self.id = id
        self.cgImage = cgImage
        let safeScale = max(1.0, scaleFactor)
        self.scaleFactor = safeScale
        self.pointSize = pointSize ?? CGSize(
            width: CGFloat(cgImage.width) / safeScale,
            height: CGFloat(cgImage.height) / safeScale
        )
        self.capturedAt = capturedAt
        self.sourceMode = sourceMode
        self.windowTitle = windowTitle
    }

    public var pixelWidth: Int { cgImage.width }
    public var pixelHeight: Int { cgImage.height }

    public var dimensionsSummary: String {
        "\(pixelWidth) × \(pixelHeight) px"
    }
}

// MARK: - 7. Pure Geometry & Filename Helpers

public enum ScreenshotSelectionGeometry {
    public static func normalizedSelectionRect(
        from start: CGPoint,
        to current: CGPoint,
        shiftConstrainSquare: Bool = false,
        optionFromCenter: Bool = false,
        within bounds: CGRect? = nil
    ) -> CGRect {
        var dx = current.x - start.x
        var dy = current.y - start.y

        if shiftConstrainSquare {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }

        let rawRect: CGRect
        if optionFromCenter {
            let halfW = abs(dx)
            let halfH = abs(dy)
            rawRect = CGRect(
                x: start.x - halfW,
                y: start.y - halfH,
                width: halfW * 2.0,
                height: halfH * 2.0
            )
        } else {
            rawRect = CGRect(
                x: min(start.x, start.x + dx),
                y: min(start.y, start.y + dy),
                width: abs(dx),
                height: abs(dy)
            )
        }

        if let bounds {
            let intersected = rawRect.intersection(bounds)
            return intersected.isNull ? .zero : intersected
        }
        return rawRect
    }

    public static func hitTestWindow(
        at appKitPoint: CGPoint,
        in windows: [ScreenshotCapturableWindow]
    ) -> ScreenshotCapturableWindow? {
        windows.first { $0.appKitFrame.contains(appKitPoint) }
    }

    public static func cropPixelRect(
        for selectionRectInAppKitScreen: CGRect,
        screenFrameInAppKit: CGRect,
        imagePixelWidth: Int,
        imagePixelHeight: Int
    ) -> CGRect {
        guard screenFrameInAppKit.width > 0,
              screenFrameInAppKit.height > 0,
              imagePixelWidth > 0,
              imagePixelHeight > 0
        else {
            return .zero
        }

        let scaleX = CGFloat(imagePixelWidth) / screenFrameInAppKit.width
        let scaleY = CGFloat(imagePixelHeight) / screenFrameInAppKit.height

        let localX = selectionRectInAppKitScreen.minX - screenFrameInAppKit.minX
        // AppKit Y is bottom-up; CGImage Y is top-down
        let localTopY = screenFrameInAppKit.maxY - selectionRectInAppKitScreen.maxY

        let pixelX = (localX * scaleX).rounded(.down)
        let pixelY = (localTopY * scaleY).rounded(.down)
        let pixelW = (selectionRectInAppKitScreen.width * scaleX).rounded(.toNearestOrAwayFromZero)
        let pixelH = (selectionRectInAppKitScreen.height * scaleY).rounded(.toNearestOrAwayFromZero)

        let imageBounds = CGRect(x: 0, y: 0, width: CGFloat(imagePixelWidth), height: CGFloat(imagePixelHeight))
        let candidate = CGRect(x: pixelX, y: pixelY, width: max(1, pixelW), height: max(1, pixelH))
            .intersection(imageBounds)
            .integral

        return candidate.isNull ? .zero : candidate
    }

    public static func arrowHeadPoints(
        from start: CGPoint,
        to end: CGPoint,
        lineWidth: CGFloat
    ) -> (tip: CGPoint, leftWing: CGPoint, rightWing: CGPoint, neck: CGPoint) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0.001 else {
            return (end, end, end, end)
        }

        let angle = atan2(dy, dx)
        let headLength = min(max(14.0, lineWidth * 4.2), max(10.0, length * 0.55))
        let wingAngle: CGFloat = 0.46 // ~26 degrees

        let leftWing = CGPoint(
            x: end.x - headLength * cos(angle + wingAngle),
            y: end.y - headLength * sin(angle + wingAngle)
        )
        let rightWing = CGPoint(
            x: end.x - headLength * cos(angle - wingAngle),
            y: end.y - headLength * sin(angle - wingAngle)
        )
        let neckDistance = headLength * 0.72
        let neck = CGPoint(
            x: end.x - neckDistance * cos(angle),
            y: end.y - neckDistance * sin(angle)
        )
        return (tip: end, leftWing: leftWing, rightWing: rightWing, neck: neck)
    }

    public static func distanceFromPoint(_ p: CGPoint, toSegmentFrom a: CGPoint, to b: CGPoint) -> CGFloat {
        let vx = b.x - a.x
        let vy = b.y - a.y
        let lenSq = vx * vx + vy * vy
        guard lenSq > 0.0001 else {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = min(1.0, max(0.0, ((p.x - a.x) * vx + (p.y - a.y) * vy) / lenSq))
        let projX = a.x + t * vx
        let projY = a.y + t * vy
        return hypot(p.x - projX, p.y - projY)
    }

    public static func formattedFilename(
        date: Date = Date(),
        prefix: String = "almost",
        timeZone: TimeZone = .current
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "\(prefix) \(formatter.string(from: date)).png"
    }
}
