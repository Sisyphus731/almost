import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Dock Orientation & System Preferences

public enum DockOrientation: String, Equatable, Sendable, CaseIterable {
    case bottom
    case left
    case right

    public static func sanitized(_ rawValue: String?) -> DockOrientation {
        switch rawValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "left":
            return .left
        case "right":
            return .right
        default:
            return .bottom
        }
    }

    public func stacksVertically(isOverview: Bool = false) -> Bool {
        !isOverview && (self == .left || self == .right)
    }
}

public struct DockPreferences: Equatable, Sendable {
    public let orientation: DockOrientation
    public let autohide: Bool
    public let tileSize: CGFloat
    public let magnification: Bool
    public let magnifiedTileSize: CGFloat

    public init(
        orientation: DockOrientation = .bottom,
        autohide: Bool = false,
        tileSize: CGFloat = 64,
        magnification: Bool = false,
        magnifiedTileSize: CGFloat = 128
    ) {
        self.orientation = orientation
        self.autohide = autohide
        self.tileSize = min(max(tileSize, 16), 256)
        self.magnification = magnification
        self.magnifiedTileSize = min(max(magnifiedTileSize, 16), 256)
    }

    public var hoverTileSize: CGFloat {
        magnification ? max(tileSize, magnifiedTileSize) : tileSize
    }

    public var dockProximityBand: CGFloat {
        max(160, hoverTileSize * 1.5 + 64)
    }

    public static func sanitized(
        orientation rawOrientation: String?,
        autohide: Bool?,
        tileSize rawTileSize: Double?,
        magnification: Bool?,
        magnifiedTileSize rawMagnifiedTileSize: Double?
    ) -> DockPreferences {
        let baseSize = rawTileSize ?? 64.0
        let largeSize = rawMagnifiedTileSize ?? 128.0
        return DockPreferences(
            orientation: DockOrientation.sanitized(rawOrientation),
            autohide: autohide ?? false,
            tileSize: CGFloat(baseSize),
            magnification: magnification ?? false,
            magnifiedTileSize: CGFloat(largeSize)
        )
    }

    public static func readFromSystem() -> DockPreferences {
        let domain = UserDefaults.standard.persistentDomain(forName: "com.apple.dock")
            ?? UserDefaults(suiteName: "com.apple.dock")?.dictionaryRepresentation()
            ?? [:]

        return sanitized(
            orientation: domain["orientation"] as? String,
            autohide: parseBool(domain["autohide"]),
            tileSize: parseDouble(domain["tilesize"]),
            magnification: parseBool(domain["magnification"]),
            magnifiedTileSize: parseDouble(domain["largesize"])
        )
    }

    private static func parseBool(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        if let s = value as? String {
            switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "1", "true", "yes": return true
            case "0", "false", "no": return false
            default: return nil
            }
        }
        return nil
    }

    private static func parseDouble(_ value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let f = value as? CGFloat { return Double(f) }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }
}

// MARK: - Dock Tile Model

public struct DockTileItem: Equatable, Identifiable {
    public var id: String {
        "\(pid)-\(bundleIdentifier ?? appName)-\(Int(axFrame.origin.x))-\(Int(axFrame.origin.y))"
    }

    public let pid: pid_t
    public let bundleIdentifier: String?
    public let bundleURL: URL?
    public let appName: String
    public let axFrame: CGRect
    public let appKitFrame: CGRect
    public let isRunning: Bool
    public let appIcon: NSImage?

    public init(
        pid: pid_t,
        bundleIdentifier: String?,
        bundleURL: URL? = nil,
        appName: String,
        axFrame: CGRect,
        appKitFrame: CGRect,
        isRunning: Bool = true,
        appIcon: NSImage? = nil
    ) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.bundleURL = bundleURL
        self.appName = appName
        self.axFrame = axFrame
        self.appKitFrame = appKitFrame
        self.isRunning = isRunning
        self.appIcon = appIcon
    }

    public static func == (lhs: DockTileItem, rhs: DockTileItem) -> Bool {
        lhs.pid == rhs.pid
            && lhs.bundleIdentifier == rhs.bundleIdentifier
            && lhs.appName == rhs.appName
            && lhs.axFrame == rhs.axFrame
            && lhs.appKitFrame == rhs.appKitFrame
            && lhs.isRunning == rhs.isRunning
    }
}

// MARK: - Window Space & Display State

public enum DockWindowSpaceState: String, Equatable, Sendable {
    case activeSpace
    case otherSpace
    case minimized
    case fullscreen

    public var label: String {
        switch self {
        case .activeSpace:
            return "当前空间"
        case .otherSpace:
            return "其他空间"
        case .minimized:
            return "已最小化"
        case .fullscreen:
            return "全屏"
        }
    }

    public var semanticColor: Color {
        switch self {
        case .activeSpace:
            return DesignTokens.SemanticColor.normal
        case .otherSpace:
            return DesignTokens.SemanticColor.accentCyan
        case .minimized:
            return DesignTokens.SemanticColor.warning
        case .fullscreen:
            return DesignTokens.SemanticColor.accentViolet
        }
    }
}

// MARK: - Dock Window Item

public struct DockWindowItem: Identifiable, Equatable {
    public var id: String {
        "\(pid)-\(windowID)"
    }

    public let windowID: CGWindowID
    public let pid: pid_t
    public let appName: String
    public let bundleIdentifier: String?
    public let title: String
    public var axFrame: CGRect
    public var appKitFrame: CGRect
    public var isMinimized: Bool
    public var isFullscreen: Bool
    public var isMaximized: Bool
    public var isOnScreen: Bool
    public let appIcon: NSImage?
    public let axElement: AXUIElement?

    public init(
        windowID: CGWindowID,
        pid: pid_t,
        appName: String,
        bundleIdentifier: String? = nil,
        title: String,
        axFrame: CGRect,
        appKitFrame: CGRect,
        isMinimized: Bool = false,
        isFullscreen: Bool = false,
        isMaximized: Bool = false,
        isOnScreen: Bool = true,
        appIcon: NSImage? = nil,
        axElement: AXUIElement? = nil
    ) {
        self.windowID = windowID
        self.pid = pid
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.title = title
        self.axFrame = axFrame
        self.appKitFrame = appKitFrame
        self.isMinimized = isMinimized
        self.isFullscreen = isFullscreen
        self.isMaximized = isMaximized
        self.isOnScreen = isOnScreen
        self.appIcon = appIcon
        self.axElement = axElement
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }

    public var dimensionsText: String {
        let w = max(0, Int(axFrame.width.rounded()))
        let h = max(0, Int(axFrame.height.rounded()))
        guard w > 0, h > 0 else { return "标准窗口" }
        return "\(w) × \(h)"
    }

    public var spaceState: DockWindowSpaceState {
        if isMinimized {
            return .minimized
        } else if isFullscreen {
            return .fullscreen
        } else if !isOnScreen {
            return .otherSpace
        } else {
            return .activeSpace
        }
    }

    public func withMinimized(_ minimized: Bool) -> DockWindowItem {
        var copy = self
        copy.isMinimized = minimized
        if !minimized {
            copy.isOnScreen = true
        }
        return copy
    }

    public func withMaximized(
        _ maximized: Bool,
        newAXFrame: CGRect? = nil,
        newAppKitFrame: CGRect? = nil
    ) -> DockWindowItem {
        var copy = self
        copy.isMaximized = maximized
        if let newAXFrame {
            copy.axFrame = newAXFrame
        }
        if let newAppKitFrame {
            copy.appKitFrame = newAppKitFrame
        }
        return copy
    }

    public static func == (lhs: DockWindowItem, rhs: DockWindowItem) -> Bool {
        lhs.windowID == rhs.windowID
            && lhs.pid == rhs.pid
            && lhs.title == rhs.title
            && lhs.axFrame == rhs.axFrame
            && lhs.isMinimized == rhs.isMinimized
            && lhs.isFullscreen == rhs.isFullscreen
            && lhs.isMaximized == rhs.isMaximized
            && lhs.isOnScreen == rhs.isOnScreen
    }
}

public struct DockAppWindowGroup: Identifiable, Equatable {
    public var id: pid_t { pid }

    public let pid: pid_t
    public let appName: String
    public let bundleIdentifier: String?
    public let appIcon: NSImage?
    public var windows: [DockWindowItem]

    public init(
        pid: pid_t,
        appName: String,
        bundleIdentifier: String? = nil,
        appIcon: NSImage? = nil,
        windows: [DockWindowItem]
    ) {
        self.pid = pid
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
        self.appIcon = appIcon
        self.windows = windows
    }

    public var windowCountBadgeText: String {
        DockPreviewLayoutCalculator.windowCountSummaryText(count: windows.count)
    }
}

// MARK: - Display Mode

public enum DockPreviewDisplayMode: Equatable {
    case hidden
    case singleAppHover(tile: DockTileItem)
    case allAppsOverview
}

// MARK: - Hover Corridor

/// A safe pointer transit region connecting a hovered Dock icon to its floating preview panel.
/// Prevents the panel from closing while the user moves the cursor across the gap from the Dock icon into the panel,
/// without swallowing adjacent Dock icons along the Dock axis.
public struct DockHoverCorridor: Equatable, Sendable {
    public let rects: [CGRect]

    public init(rects: [CGRect]) {
        self.rects = rects
    }

    public func contains(_ point: CGPoint) -> Bool {
        rects.contains { $0.contains(point) }
    }
}
