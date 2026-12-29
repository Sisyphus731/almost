import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

public struct RunningAppCandidate: Equatable, Sendable {
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let bundleURLPath: String?
    public let localizedName: String
    public let isRegular: Bool
    public let isTerminated: Bool

    public init(
        pid: pid_t,
        bundleIdentifier: String?,
        bundleURLPath: String?,
        localizedName: String,
        isRegular: Bool = true,
        isTerminated: Bool = false
    ) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.bundleURLPath = bundleURLPath
        self.localizedName = localizedName
        self.isRegular = isRegular
        self.isTerminated = isTerminated
    }
}

public struct RawDockTileSnapshot: Equatable, Sendable {
    public let role: String?
    public let subrole: String?
    public let title: String?
    public let urlPath: String?
    public let isApplicationRunning: Bool
    public let axPosition: CGPoint
    public let axSize: CGSize

    public init(
        role: String? = "AXDockItem",
        subrole: String? = "AXApplicationDockItem",
        title: String?,
        urlPath: String?,
        isApplicationRunning: Bool = true,
        axPosition: CGPoint,
        axSize: CGSize
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.urlPath = urlPath
        self.isApplicationRunning = isApplicationRunning
        self.axPosition = axPosition
        self.axSize = axSize
    }

    public var axFrame: CGRect {
        CGRect(origin: axPosition, size: axSize)
    }

    public var isValidApplicationDockItem: Bool {
        guard axSize.width > 4, axSize.height > 4 else { return false }
        if let subrole, !subrole.isEmpty {
            return subrole == "AXApplicationDockItem"
        }
        return role == "AXDockItem" && (urlPath != nil || title != nil)
    }
}

/// Lightweight snapshot of an on-screen window returned by WindowServer (`CGWindowListCopyWindowInfo`)
/// ordered front-to-back, used to verify whether the Dock bar is genuinely visible and owns a screen point.
public struct OnScreenWindowInfo: Equatable, Sendable {
    public let processID: pid_t
    public let layer: Int
    public let frame: CGRect
    public let alpha: Double

    public init(
        processID: pid_t,
        layer: Int,
        frame: CGRect,
        alpha: Double = 1.0
    ) {
        self.processID = processID
        self.layer = layer
        self.frame = frame
        self.alpha = alpha
    }
}

public final class DockTileResolver {
    public static let shared = DockTileResolver()

    private static let axMessagingTimeout: Float = 0.25
    private var cachedDockPID: pid_t?

    public init() {}

    // MARK: - Pure Testable Resolution Logic

    public static func normalizePath(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let url = URL(fileURLWithPath: path).standardizedFileURL
        var cleaned = url.path
        while cleaned.count > 1 && cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        return cleaned.lowercased()
    }

    public static func normalizeAppName(_ name: String?) -> String? {
        guard let name else { return nil }
        let firstLine = name.components(separatedBy: .newlines).first ?? name
        let stripped = firstLine
            .replacingOccurrences(of: ".app", with: "", options: [.caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return stripped.isEmpty ? nil : stripped
    }

    /// Matches a `RawDockTileSnapshot` to a `RunningAppCandidate` from a list of running applications.
    ///
    /// - Matching priority:
    ///   1. Standardized `bundleURL` path match (`AXURL` vs `app.bundleURL`).
    ///      If multiple instances of the same bundle are running, pairs by ordinal index (`occurrenceIndex`).
    ///   2. Fallback to normalized application title / bundle filename match (`AXTitle` vs `localizedName` or bundle basename).
    public static func matchRunningApplication(
        for snapshot: RawDockTileSnapshot,
        in runningApps: [RunningAppCandidate],
        occurrenceIndex: Int = 0
    ) -> RunningAppCandidate? {
        guard snapshot.isValidApplicationDockItem, snapshot.isApplicationRunning else {
            return nil
        }

        let activeRegularApps = runningApps.filter { $0.isRegular && !$0.isTerminated }
        guard !activeRegularApps.isEmpty else { return nil }

        if let tilePath = normalizePath(snapshot.urlPath) {
            let matchingInstances = activeRegularApps.filter { candidate in
                normalizePath(candidate.bundleURLPath) == tilePath
            }
            if !matchingInstances.isEmpty {
                let clampedIndex = min(max(0, occurrenceIndex), matchingInstances.count - 1)
                return matchingInstances[clampedIndex]
            }
        }

        if let tileTitle = normalizeAppName(snapshot.title) {
            if let matched = activeRegularApps.first(where: { candidate in
                if normalizeAppName(candidate.localizedName) == tileTitle {
                    return true
                }
                if let bundlePath = candidate.bundleURLPath {
                    let basename = URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
                    if normalizeAppName(basename) == tileTitle {
                        return true
                    }
                }
                return false
            }) {
                return matched
            }
        }

        if let urlPath = snapshot.urlPath {
            let urlBasename = URL(fileURLWithPath: urlPath).deletingPathExtension().lastPathComponent
            if let normalizedBasename = normalizeAppName(urlBasename) {
                return activeRegularApps.first { candidate in
                    normalizeAppName(candidate.localizedName) == normalizedBasename
                }
            }
        }

        return nil
    }

    public static func resolveDockTiles(
        from snapshots: [RawDockTileSnapshot],
        runningApps: [RunningAppCandidate],
        primaryScreenHeight: CGFloat,
        iconProvider: ((pid_t) -> NSImage?)? = nil
    ) -> [DockTileItem] {
        var bundleOccurrenceCounts: [String: Int] = [:]
        var resolved: [DockTileItem] = []

        for snapshot in snapshots {
            guard snapshot.isValidApplicationDockItem, snapshot.isApplicationRunning else {
                continue
            }

            let normalizedBundlePath = normalizePath(snapshot.urlPath) ?? ""
            let occurrenceIndex: Int
            if !normalizedBundlePath.isEmpty {
                occurrenceIndex = bundleOccurrenceCounts[normalizedBundlePath, default: 0]
                bundleOccurrenceCounts[normalizedBundlePath] = occurrenceIndex + 1
            } else {
                occurrenceIndex = 0
            }

            guard let matchedApp = matchRunningApplication(
                for: snapshot,
                in: runningApps,
                occurrenceIndex: occurrenceIndex
            ) else {
                continue
            }

            let axRect = snapshot.axFrame
            let appKitRect = DockPreviewLayoutCalculator.appKitRect(
                fromAX: axRect,
                primaryScreenHeight: primaryScreenHeight
            )
            let bundleURL = matchedApp.bundleURLPath.map { URL(fileURLWithPath: $0) }
                ?? snapshot.urlPath.map { URL(fileURLWithPath: $0) }

            resolved.append(
                DockTileItem(
                    pid: matchedApp.pid,
                    bundleIdentifier: matchedApp.bundleIdentifier,
                    bundleURL: bundleURL,
                    appName: matchedApp.localizedName.isEmpty ? (snapshot.title ?? "应用") : matchedApp.localizedName,
                    axFrame: axRect,
                    appKitFrame: appKitRect,
                    isRunning: true,
                    appIcon: iconProvider?(matchedApp.pid)
                )
            )
        }

        return resolved
    }

    // MARK: - Pure Testable Dock On-Screen Ownership & Frame Visibility Validation

    /// Determines whether the macOS Dock bar is genuinely on-screen and owns `axPoint` based on
    /// WindowServer's front-to-back on-screen window list (`CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements])`).
    ///
    /// - When a fullscreen game/app (e.g. Football Manager) is active and the Dock is hidden, or when
    ///   Dock auto-hide has collapsed the Dock off-screen, no on-screen Dock window at `layer >= dockLayer`
    ///   (`CGWindowLevelForKey(.dockWindow)`) contains `axPoint`, so this function returns `false`.
    /// - If another app's on-screen window appears in front of the Dock window (`isCovered == true`),
    ///   falls back to `systemWideHitPID()` and only returns `true` if Accessibility confirms `dockProcessID` owns `axPoint`.
    public static func dockOwnsPoint(
        axPoint: CGPoint,
        windows: [OnScreenWindowInfo],
        dockProcessID: pid_t,
        dockLayer: Int = Int(CGWindowLevelForKey(.dockWindow)),
        ownProcessID: pid_t = ProcessInfo.processInfo.processIdentifier,
        systemWideHitPID: () -> pid_t? = { nil }
    ) -> Bool {
        let minimumDockLayer = max(1, dockLayer)
        var isCovered = false

        for window in windows {
            guard window.processID != ownProcessID,
                  window.alpha > 0.01,
                  window.frame.width > 4,
                  window.frame.height > 4
            else {
                continue
            }

            let isDockStrip = window.processID == dockProcessID
                && window.layer >= minimumDockLayer
                && window.frame.width >= 24
                && window.frame.height >= 24

            if isDockStrip {
                if window.frame.insetBy(dx: -6, dy: -6).contains(axPoint) {
                    if !isCovered {
                        return true
                    }
                    return systemWideHitPID() == dockProcessID
                }
                continue
            }

            if window.processID != dockProcessID && window.frame.contains(axPoint) {
                isCovered = true
            }
        }

        return false
    }

    /// Validates that a candidate `AXDockItem`'s `axFrame` is genuinely visible inside a screen's bounds
    /// (not slid off the bottom/left/right edge when hidden) and contains `axPoint` within `tolerance`.
    public static func isDockTileFrameVisibleOnScreen(
        axFrame: CGRect,
        atAXPoint axPoint: CGPoint,
        screenAXFrames: [CGRect],
        tolerance: CGFloat = 12.0
    ) -> Bool {
        guard axFrame.width > 4,
              axFrame.height > 4,
              axFrame.insetBy(dx: -tolerance, dy: -tolerance).contains(axPoint)
        else {
            return false
        }

        guard !screenAXFrames.isEmpty else {
            return true
        }

        let minimumVisibleExtent = min(12.0, min(axFrame.width, axFrame.height) * 0.5)
        for screenAX in screenAXFrames where screenAX.width > 0 && screenAX.height > 0 {
            guard axFrame.minY < screenAX.maxY - 4,
                  axFrame.maxY > screenAX.minY + 4,
                  axFrame.minX < screenAX.maxX - 4,
                  axFrame.maxX > screenAX.minX + 4
            else {
                continue
            }
            let intersection = axFrame.intersection(screenAX)
            if !intersection.isNull,
               intersection.width >= minimumVisibleExtent,
               intersection.height >= minimumVisibleExtent {
                return true
            }
        }

        return false
    }

    public static func captureOnScreenWindows() -> [OnScreenWindowInfo] {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        var result: [OnScreenWindowInfo] = []
        result.reserveCapacity(rawList.count)

        for info in rawList {
            guard let ownerPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any]
            else {
                continue
            }
            let x = (boundsDict["X"] as? NSNumber)?.doubleValue ?? 0
            let y = (boundsDict["Y"] as? NSNumber)?.doubleValue ?? 0
            let w = (boundsDict["Width"] as? NSNumber)?.doubleValue ?? 0
            let h = (boundsDict["Height"] as? NSNumber)?.doubleValue ?? 0
            let layer = (info[kCGWindowLayer as String] as? NSNumber)?.intValue ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0

            result.append(
                OnScreenWindowInfo(
                    processID: ownerPID,
                    layer: layer,
                    frame: CGRect(x: x, y: y, width: w, height: h),
                    alpha: alpha
                )
            )
        }

        return result
    }

    public static func currentScreenAXFrames(
        primaryScreenHeight: CGFloat = DockPreviewLayoutCalculator.primaryScreenHeight()
    ) -> [CGRect] {
        let screens = NSScreen.screens
        guard !screens.isEmpty else {
            return [CGRect(x: 0, y: 0, width: 4096, height: max(900, primaryScreenHeight))]
        }
        return screens.map {
            DockPreviewLayoutCalculator.axRect(
                fromAppKit: $0.frame,
                primaryScreenHeight: primaryScreenHeight
            )
        }
    }

    // MARK: - Live Accessibility Dock Queries

    public func dockProcessID() -> pid_t? {
        if let cachedDockPID,
           let app = NSRunningApplication(processIdentifier: cachedDockPID),
           !app.isTerminated {
            return cachedDockPID
        }
        let pid = NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == "com.apple.dock"
        }?.processIdentifier
        cachedDockPID = pid
        return pid
    }

    /// Hit-tests the Dock at `axPoint` (top-left global coordinates).
    ///
    /// 1. First verifies via WindowServer (`dockOwnsPoint`) that the Dock bar is genuinely visible on-screen
    ///    at `axPoint` and not hidden in fullscreen or occluded by a foreground window.
    /// 2. Queries system-wide Accessibility (`AXUIElementCreateSystemWide()`) and `com.apple.dock` at `axPoint`
    ///    to resolve the live `AXDockItem`, verifying that its `axFrame` lies within the screen bounds.
    /// 3. Never falls back to blind `AXList` geometric hit-testing when the Dock is hidden or not hit.
    public func hitTestRunningDockTile(
        atAXPoint axPoint: CGPoint,
        primaryScreenHeight: CGFloat = DockPreviewLayoutCalculator.primaryScreenHeight()
    ) -> DockTileItem? {
        guard AXIsProcessTrusted(), let dockPID = dockProcessID() else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let onScreenWindows = Self.captureOnScreenWindows()

        var cachedSystemHitElement: AXUIElement?
        var cachedSystemHitPID: pid_t?
        var didQuerySystemWide = false

        let querySystemWideHitPID: () -> pid_t? = { [weak self] in
            if !didQuerySystemWide {
                didQuerySystemWide = true
                if let self,
                   let hit = self.copySystemWideElement(atAXPoint: axPoint) {
                    cachedSystemHitElement = hit.element
                    cachedSystemHitPID = hit.pid
                }
            }
            return cachedSystemHitPID
        }

        guard Self.dockOwnsPoint(
            axPoint: axPoint,
            windows: onScreenWindows,
            dockProcessID: dockPID,
            ownProcessID: ownPID,
            systemWideHitPID: querySystemWideHitPID
        ) else {
            return nil
        }

        if let sysPID = querySystemWideHitPID(),
           sysPID != dockPID,
           sysPID != ownPID {
            return nil
        }

        let screenAXFrames = Self.currentScreenAXFrames(primaryScreenHeight: primaryScreenHeight)

        var candidateElements: [AXUIElement] = []
        if cachedSystemHitPID == dockPID, let sysElem = cachedSystemHitElement {
            candidateElements.append(contentsOf: elementAndParents(from: sysElem, expectedPID: dockPID))
        }

        let dockApp = AXUIElementCreateApplication(dockPID)
        AXUIElementSetMessagingTimeout(dockApp, Self.axMessagingTimeout)

        var hitElement: AXUIElement?
        let hitStatus = AXUIElementCopyElementAtPosition(
            dockApp,
            Float(axPoint.x),
            Float(axPoint.y),
            &hitElement
        )

        if hitStatus == .success, let hitElement {
            for elem in elementAndParents(from: hitElement, expectedPID: dockPID) {
                if !candidateElements.contains(where: { CFEqual($0, elem) }) {
                    candidateElements.append(elem)
                }
            }
        }

        guard !candidateElements.isEmpty else {
            return nil
        }

        var liveApps: [RunningAppCandidate]?
        for candidate in candidateElements {
            guard let snapshot = readDockTileSnapshot(from: candidate),
                  snapshot.isValidApplicationDockItem,
                  snapshot.isApplicationRunning,
                  Self.isDockTileFrameVisibleOnScreen(
                      axFrame: snapshot.axFrame,
                      atAXPoint: axPoint,
                      screenAXFrames: screenAXFrames
                  )
            else {
                continue
            }

            let apps = liveApps ?? Self.captureLiveRunningAppCandidates()
            liveApps = apps
            let occurrenceIndex = computeOccurrenceIndex(for: candidate, bundleURLPath: snapshot.urlPath)
            if let matched = Self.matchRunningApplication(
                for: snapshot,
                in: apps,
                occurrenceIndex: occurrenceIndex
            ) {
                let axRect = snapshot.axFrame
                let appKitRect = DockPreviewLayoutCalculator.appKitRect(
                    fromAX: axRect,
                    primaryScreenHeight: primaryScreenHeight
                )
                let runningApp = NSRunningApplication(processIdentifier: matched.pid)
                return DockTileItem(
                    pid: matched.pid,
                    bundleIdentifier: matched.bundleIdentifier,
                    bundleURL: runningApp?.bundleURL ?? snapshot.urlPath.map { URL(fileURLWithPath: $0) },
                    appName: matched.localizedName.isEmpty ? (snapshot.title ?? "应用") : matched.localizedName,
                    axFrame: axRect,
                    appKitFrame: appKitRect,
                    isRunning: true,
                    appIcon: runningApp?.icon
                )
            }
        }

        return nil
    }

    // MARK: - Private AX Helpers

    private func copySystemWideElement(atAXPoint axPoint: CGPoint) -> (element: AXUIElement, pid: pid_t)? {
        let systemWide = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWide, Self.axMessagingTimeout)
        var element: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(axPoint.x),
            Float(axPoint.y),
            &element
        )
        guard status == .success, let element else {
            return nil
        }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid > 0 else {
            return nil
        }
        return (element, pid)
    }

    private func readDockTileSnapshot(from element: AXUIElement) -> RawDockTileSnapshot? {
        AXUIElementSetMessagingTimeout(element, Self.axMessagingTimeout)
        let role = AXAttributeReader.copyString(element, attribute: kAXRoleAttribute as String)
        let subrole = AXAttributeReader.copyString(element, attribute: kAXSubroleAttribute as String)

        guard role == "AXDockItem" || subrole == "AXApplicationDockItem" else {
            return nil
        }

        guard let position = AXAttributeReader.copyPoint(element, attribute: kAXPositionAttribute as String),
              let size = AXAttributeReader.copySize(element, attribute: kAXSizeAttribute as String),
              size.width > 4,
              size.height > 4
        else {
            return nil
        }

        let title = AXAttributeReader.copyString(element, attribute: kAXTitleAttribute as String)
            ?? AXAttributeReader.copyString(element, attribute: kAXDescriptionAttribute as String)
        let url = AXAttributeReader.copyURL(element, attribute: kAXURLAttribute as String)
        let isRunning = AXAttributeReader.copyIsApplicationRunning(element)

        return RawDockTileSnapshot(
            role: role,
            subrole: subrole,
            title: title,
            urlPath: url?.standardizedFileURL.path,
            isApplicationRunning: isRunning,
            axPosition: position,
            axSize: size
        )
    }

    private func computeOccurrenceIndex(for tileElement: AXUIElement, bundleURLPath: String?) -> Int {
        guard let normalizedTarget = Self.normalizePath(bundleURLPath),
              let parent = AXAttributeReader.copyElement(tileElement, attribute: kAXParentAttribute as String),
              AXAttributeReader.copyString(parent, attribute: kAXRoleAttribute as String) == "AXList",
              let siblings = AXAttributeReader.copyElementArray(parent, attribute: kAXChildrenAttribute as String)
        else {
            return 0
        }

        var index = 0
        for sibling in siblings {
            if CFEqual(sibling, tileElement) {
                return index
            }
            if let url = AXAttributeReader.copyURL(sibling, attribute: kAXURLAttribute as String),
               Self.normalizePath(url.path) == normalizedTarget,
               AXAttributeReader.copyIsApplicationRunning(sibling) {
                index += 1
            }
        }
        return 0
    }

    private func elementAndParents(from element: AXUIElement, expectedPID: pid_t) -> [AXUIElement] {
        var result: [AXUIElement] = []
        var current: AXUIElement? = element
        for _ in 0..<8 {
            guard let item = current else { break }
            var pid: pid_t = 0
            if AXUIElementGetPid(item, &pid) == .success, pid == expectedPID {
                result.append(item)
            }
            current = AXAttributeReader.copyElement(item, attribute: kAXParentAttribute as String)
        }
        return result
    }

    private static func captureLiveRunningAppCandidates() -> [RunningAppCandidate] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated else { return nil }
            return RunningAppCandidate(
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                bundleURLPath: app.bundleURL?.standardizedFileURL.path,
                localizedName: app.localizedName ?? app.bundleIdentifier ?? "应用",
                isRegular: app.activationPolicy == .regular,
                isTerminated: app.isTerminated
            )
        }
    }
}
