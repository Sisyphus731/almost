import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Private SkyLight / HIServices symbol bridging an `AXUIElement` to its `CGWindowID`.
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(
    _ element: AXUIElement,
    _ windowID: UnsafeMutablePointer<CGWindowID>
) -> AXError

/// Private SkyLight symbols querying whether a `CGWindowID` is assigned to any Mission Control Space,
/// which Space is currently active, and the WindowServer `CGSWindowTags` bitmask for a window.
@_silgen_name("CGSMainConnectionID")
func _CGSMainConnectionID() -> Int32

@_silgen_name("CGSGetActiveSpace")
func _CGSGetActiveSpace(_ cid: Int32) -> Int

@_silgen_name("CGSCopySpacesForWindows")
func _CGSCopySpacesForWindows(
    _ cid: Int32,
    _ mask: Int32,
    _ windowIDs: CFArray
) -> CFArray?

@_silgen_name("CGSGetWindowTags")
func _CGSGetWindowTags(
    _ cid: Int32,
    _ wid: UInt32,
    _ tags: UnsafeMutablePointer<UInt64>,
    _ maxTagSize: Int32
) -> Int32

@_silgen_name("CGSWindowIsOrderedIn")
func _CGSWindowIsOrderedIn(
    _ cid: Int32,
    _ wid: UInt32,
    _ isOrderedIn: UnsafeMutablePointer<UInt8>
) -> Int32

// MARK: - Raw Window Descriptors for Pure Testable Merging & Filtering

public struct RawCGWindowDescriptor: Equatable, Sendable {
    public static let defaultStandardWindowTag: UInt64 = 0x0300_0001_0008_0001
    /// WindowServer tag bit (`1 << 60`) indicating a window is minimized in the Dock.
    public static let minimizedWindowTagBit: UInt64 = 0x1000_0000_0000_0000
    /// WindowServer high tag mask (`0x1300_0000_0000_0000`) present on all real user-facing standard/minimized windows
    /// and absent on internal helper/login/toolbar ghost windows (such as WeChat's 280x380 login ghost or Chrome's fullscreen toolbar strips).
    public static let presentationWindowTagMask: UInt64 = 0x1300_0000_0000_0000

    public let windowID: CGWindowID
    public let ownerPID: pid_t
    public let ownerName: String
    public let title: String
    public let layer: Int
    public let bounds: CGRect
    public let alpha: Double
    public let isOnScreen: Bool
    public let sharingState: Int
    /// True if WindowServer reports this window on at least one Mission Control Space (`CGSCopySpacesForWindows`).
    /// Hidden `orderOut` background windows (e.g. Electron preload windows) have `isOnAnySpace == false`.
    public let isOnAnySpace: Bool
    /// True if WindowServer reports this window on the currently active desktop Space (`CGSGetActiveSpace`).
    public let isOnActiveSpace: Bool
    /// True if WindowServer reports this window as currently ordered-in (`CGSWindowIsOrderedIn != 0`) on its Space.
    /// Closed/pooled `orderOut(nil)` windows (such as closed Microsoft Excel workbooks kept in memory) report `isOrderedIn == false`.
    public let isOrderedIn: Bool
    /// Raw 64-bit WindowServer tag mask (`CGSGetWindowTags`).
    public let cgsTags: UInt64

    public init(
        windowID: CGWindowID,
        ownerPID: pid_t,
        ownerName: String = "",
        title: String = "",
        layer: Int = 0,
        bounds: CGRect,
        alpha: Double = 1.0,
        isOnScreen: Bool = true,
        sharingState: Int = 1,
        isOnAnySpace: Bool? = nil,
        isOnActiveSpace: Bool? = nil,
        isOrderedIn: Bool? = nil,
        cgsTags: UInt64 = Self.defaultStandardWindowTag
    ) {
        let resolvedOnAnySpace = isOnAnySpace ?? (isOnScreen || sharingState != 0)
        let resolvedOnActiveSpace = isOnActiveSpace ?? isOnScreen
        self.windowID = windowID
        self.ownerPID = ownerPID
        self.ownerName = ownerName
        self.title = title
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
        self.isOnScreen = isOnScreen
        self.sharingState = sharingState
        self.isOnAnySpace = resolvedOnAnySpace
        self.isOnActiveSpace = resolvedOnActiveSpace
        self.isOrderedIn = isOrderedIn ?? (isOnScreen || (resolvedOnAnySpace && !resolvedOnActiveSpace))
        self.cgsTags = cgsTags
    }

    /// True if `cgsTags` has both the document/standard window bit (`0x1`) and the high presentation/Dock mask (`0x1300_0000_0000_0000`).
    public var hasStandardWindowTag: Bool {
        (cgsTags & 0x1) != 0 && (cgsTags & Self.presentationWindowTagMask) != 0
    }

    public var hasMinimizedWindowTag: Bool {
        (cgsTags & Self.minimizedWindowTagBit) != 0
    }

    public static func queryWindowServerSpaceAndTags(_ windowID: CGWindowID) -> (
        onAnySpace: Bool,
        onActiveSpace: Bool,
        isOrderedIn: Bool,
        tags: UInt64
    ) {
        guard windowID != 0 else { return (false, false, false, 0) }
        let cid = _CGSMainConnectionID()
        guard cid != 0 else { return (true, true, true, Self.defaultStandardWindowTag) }

        var tags: UInt64 = 0
        _ = _CGSGetWindowTags(cid, windowID, &tags, 64)

        var orderedInByte: UInt8 = 0
        let orderedStatus = _CGSWindowIsOrderedIn(cid, windowID, &orderedInByte)
        let orderedIn = (orderedStatus == 0) && (orderedInByte != 0)

        let activeSpace = _CGSGetActiveSpace(cid)
        let queryArray: CFArray = [NSNumber(value: windowID)] as CFArray
        guard let spaces = _CGSCopySpacesForWindows(cid, 0x7, queryArray) as? [Int], !spaces.isEmpty else {
            return (false, false, orderedIn, tags)
        }
        return (true, spaces.contains(activeSpace), orderedIn, tags)
    }

    public static func from(dictionary info: [String: Any]) -> RawCGWindowDescriptor? {
        guard let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              windowID != 0,
              let ownerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let boundsDict = info[kCGWindowBounds as String] as? [String: Any]
        else {
            return nil
        }

        let x = (boundsDict["X"] as? NSNumber)?.doubleValue ?? 0
        let y = (boundsDict["Y"] as? NSNumber)?.doubleValue ?? 0
        let w = (boundsDict["Width"] as? NSNumber)?.doubleValue ?? 0
        let h = (boundsDict["Height"] as? NSNumber)?.doubleValue ?? 0
        let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
        let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
        let isOnScreen = (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue
            ?? (info[kCGWindowIsOnscreen as String] as? Bool)
            ?? false
        let sharingState = (info[kCGWindowSharingState as String] as? NSNumber)?.intValue ?? 1
        let title = (info[kCGWindowName as String] as? String) ?? ""
        let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? ""
        let cgWinID = CGWindowID(windowID)
        let meta = queryWindowServerSpaceAndTags(cgWinID)

        return RawCGWindowDescriptor(
            windowID: cgWinID,
            ownerPID: ownerPID,
            ownerName: ownerName,
            title: title,
            layer: layer,
            bounds: CGRect(x: x, y: y, width: w, height: h),
            alpha: alpha,
            isOnScreen: isOnScreen,
            sharingState: sharingState,
            isOnAnySpace: isOnScreen ? true : meta.onAnySpace,
            isOnActiveSpace: isOnScreen ? true : meta.onActiveSpace,
            isOrderedIn: isOnScreen ? true : meta.isOrderedIn,
            cgsTags: meta.tags != 0 ? meta.tags : Self.defaultStandardWindowTag
        )
    }

    public static func isStandardCandidate(
        _ descriptor: RawCGWindowDescriptor,
        minimumSize: CGSize = CGSize(width: 80, height: 60)
    ) -> Bool {
        guard descriptor.layer == 0,
              descriptor.alpha > 0.01,
              descriptor.bounds.width >= minimumSize.width,
              descriptor.bounds.height >= minimumSize.height
        else {
            return false
        }
        return true
    }
}

public struct RawAXWindowDescriptor: Equatable {
    public let windowID: CGWindowID?
    public let pid: pid_t
    public let role: String
    public let subrole: String?
    public let title: String
    public let axFrame: CGRect
    public let isMinimized: Bool
    public let isFullscreen: Bool
    public let hasCloseButton: Bool
    public let axElement: AXUIElement?

    public init(
        windowID: CGWindowID?,
        pid: pid_t,
        role: String = kAXWindowRole as String,
        subrole: String? = kAXStandardWindowSubrole as String,
        title: String,
        axFrame: CGRect,
        isMinimized: Bool = false,
        isFullscreen: Bool = false,
        hasCloseButton: Bool = true,
        axElement: AXUIElement? = nil
    ) {
        self.windowID = windowID
        self.pid = pid
        self.role = role
        self.subrole = subrole
        self.title = title
        self.axFrame = axFrame
        self.isMinimized = isMinimized
        self.isFullscreen = isFullscreen
        self.hasCloseButton = hasCloseButton
        self.axElement = axElement
    }

    public static func == (lhs: RawAXWindowDescriptor, rhs: RawAXWindowDescriptor) -> Bool {
        lhs.windowID == rhs.windowID
            && lhs.pid == rhs.pid
            && lhs.role == rhs.role
            && lhs.subrole == rhs.subrole
            && lhs.title == rhs.title
            && lhs.axFrame == rhs.axFrame
            && lhs.isMinimized == rhs.isMinimized
            && lhs.isFullscreen == rhs.isFullscreen
            && lhs.hasCloseButton == rhs.hasCloseButton
    }

    public var isStandardUserWindow: Bool {
        guard role == (kAXWindowRole as String) else { return false }

        // Exclude floating palettes, tooltips, popovers, and system decorative elements
        if let subrole, !subrole.isEmpty {
            let allowedSubroles: Set<String> = [
                kAXStandardWindowSubrole as String,
                kAXDialogSubrole as String,
                "AXFloatingWindow"
            ]
            if !allowedSubroles.contains(subrole) && !isMinimized && !isFullscreen {
                return false
            }
        }

        // Minimized windows may report placeholder sizes on some macOS builds; always keep them.
        if isMinimized || isFullscreen {
            return true
        }

        return axFrame.width >= 80 && axFrame.height >= 60
    }
}
