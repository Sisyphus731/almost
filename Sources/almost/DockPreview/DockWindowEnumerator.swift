import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - DockWindowEnumerator & Window Actions

public final class DockWindowEnumerator {
    public static let shared = DockWindowEnumerator()

    static let axMessagingTimeout: Float = 0.30
    static let syntheticWindowIDBase: CGWindowID = 0x7000_0000

    public init() {}

    // MARK: - Pure Testable Window Merging & Filtering

    /// Merges raw `CGWindowListCopyWindowInfo` descriptors and Accessibility `kAXWindowsAttribute` descriptors
    /// for a target application (`pid`) into a deduplicated, ordered `[DockWindowItem]` list.
    ///
    /// Includes:
    /// - Current Space standard windows (`isOnScreen == true`)
    /// - Other Space standard windows (present in `CGWindowListCopyWindowInfo(.optionAll)` with `isOnScreen == false`)
    /// - Minimized windows (`ax.isMinimized == true`)
    /// - Fullscreen windows (`ax.isFullscreen == true` or screen-sized frame)
    public static func mergeWindows(
        for pid: pid_t,
        appName: String,
        bundleIdentifier: String?,
        appIcon: NSImage? = nil,
        cgWindows: [RawCGWindowDescriptor],
        axWindows: [RawAXWindowDescriptor],
        primaryScreenHeight: CGFloat,
        screenVisibleAXFrame: CGRect? = nil,
        appIsHidden: Bool = false
    ) -> [DockWindowItem] {
        let appCGWindows = cgWindows.filter {
            $0.ownerPID == pid && RawCGWindowDescriptor.isStandardCandidate($0)
        }
        let validAXWindows = axWindows.filter {
            $0.pid == pid && $0.isStandardUserWindow
        }
        let invalidAXWindowIDs = Set(
            axWindows
                .filter { $0.pid == pid && !$0.isStandardUserWindow }
                .compactMap(\.windowID)
        )
        let hasLiveOrderedOrMinimizedWindow = !validAXWindows.isEmpty || appCGWindows.contains {
            $0.isOnScreen || $0.isOrderedIn || $0.hasMinimizedWindowTag
        }

        var axByWindowID: [CGWindowID: RawAXWindowDescriptor] = [:]
        var unmatchedAXWindows: [RawAXWindowDescriptor] = []

        for axWin in validAXWindows {
            if let id = axWin.windowID, id != 0 {
                axByWindowID[id] = axWin
            } else {
                unmatchedAXWindows.append(axWin)
            }
        }

        var consumedAXIndices = Set<Int>()
        var seenWindowIDs = Set<CGWindowID>()
        var result: [DockWindowItem] = []

        for cgWin in appCGWindows {
            if seenWindowIDs.contains(cgWin.windowID) || invalidAXWindowIDs.contains(cgWin.windowID) {
                continue
            }

            var matchedAX = axByWindowID[cgWin.windowID]
            if matchedAX == nil {
                if let matchIndex = findBestMatchingAXWindowIndex(
                    for: cgWin,
                    in: unmatchedAXWindows,
                    excluding: consumedAXIndices
                ) {
                    consumedAXIndices.insert(matchIndex)
                    matchedAX = unmatchedAXWindows[matchIndex]
                }
            }

            if let matchedAX {
                seenWindowIDs.insert(cgWin.windowID)
                let isMinimized = matchedAX.isMinimized || cgWin.hasMinimizedWindowTag
                let isFullscreen = matchedAX.isFullscreen

                // 1. Must be on screen, minimized, fullscreen, or assigned to at least one Mission Control Space
                if !cgWin.isOnScreen && !isMinimized && !isFullscreen && !cgWin.isOnAnySpace {
                    continue
                }
                // 2. Offscreen windows must carry the WindowServer standard presentation/Dock tag bitmask
                // (eliminates WeChat's 280x380 login ghost and Chrome's fullscreen toolbar helper strips)
                if !cgWin.isOnScreen && !isMinimized && !isFullscreen && !cgWin.hasStandardWindowTag {
                    continue
                }
                // 3. When the app is not hidden (⌘H), any offscreen, non-minimized, non-fullscreen window
                // that WindowServer reports as ordered-out (`!isOrderedIn`) has been closed/hidden via `orderOut:`
                if !cgWin.isOnScreen && !isMinimized && !isFullscreen && !cgWin.isOrderedIn && !appIsHidden {
                    continue
                }
                // 4. Offscreen non-minimized windows on the current active Space with an empty title are internal backing windows
                let trimmedCGTitle = cgWin.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedAXTitle = matchedAX.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !cgWin.isOnScreen && !isMinimized && !isFullscreen && cgWin.isOnActiveSpace && trimmedCGTitle.isEmpty && trimmedAXTitle.isEmpty {
                    continue
                }

                let resolvedTitle = nonEmptyTitle(matchedAX.title, fallback: cgWin.title, appName: appName)
                let resolvedAXFrame = matchedAX.axFrame.width >= 80 && matchedAX.axFrame.height >= 60
                    ? matchedAX.axFrame
                    : cgWin.bounds
                let appKitFrame = DockPreviewLayoutCalculator.appKitRect(
                    fromAX: resolvedAXFrame,
                    primaryScreenHeight: primaryScreenHeight
                )
                let isMax = screenVisibleAXFrame.map {
                    DockWindowFrameRestorationStore.isFrameMaximized(
                        currentAXFrame: resolvedAXFrame,
                        screenVisibleAXFrame: $0
                    )
                } ?? false

                result.append(
                    DockWindowItem(
                        windowID: cgWin.windowID,
                        pid: pid,
                        appName: appName,
                        bundleIdentifier: bundleIdentifier,
                        title: resolvedTitle,
                        axFrame: resolvedAXFrame,
                        appKitFrame: appKitFrame,
                        isMinimized: isMinimized,
                        isFullscreen: isFullscreen,
                        isMaximized: isMax && !isFullscreen && !isMinimized,
                        isOnScreen: (cgWin.isOnScreen || cgWin.isOnActiveSpace) && !isMinimized,
                        appIcon: appIcon,
                        axElement: matchedAX.axElement
                    )
                )
            } else {
                // CGWindow has no AX counterpart:
                // Closed/pooled document windows (e.g. Microsoft Excel closing "工作簿1" via `orderOut:` while keeping
                // the NSWindow cached in memory) are removed from `kAXWindowsAttribute`, have `isOrderedIn == false`,
                // and do NOT carry `hasMinimizedWindowTag`. They must NEVER be treated as open windows!
                seenWindowIDs.insert(cgWin.windowID)
                let isMinimized = cgWin.hasMinimizedWindowTag
                let trimmedTitle = cgWin.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let trimmedAppName = appName.trimmingCharacters(in: .whitespacesAndNewlines)

                let isOtherSpaceOrderedInWindow = !cgWin.isOnScreen
                    && cgWin.isOrderedIn
                    && !cgWin.isOnActiveSpace
                    && cgWin.isOnAnySpace
                    && cgWin.hasStandardWindowTag
                    && cgWin.sharingState != 0
                    && cgWin.bounds.width >= 160
                    && cgWin.bounds.height >= 100

                let isMinimizedStandardWindow = !cgWin.isOnScreen
                    && isMinimized
                    && cgWin.isOnAnySpace
                    && cgWin.hasStandardWindowTag

                // Single-window tray/chat apps (such as WeChat) whose sole main window (`title == appName`) is hidden
                // when zero AX/ordered-in/minimized windows exist; never matches document windows like "工作簿1".
                let isSoleMainAppTrayWindow = !cgWin.isOnScreen
                    && !hasLiveOrderedOrMinimizedWindow
                    && cgWin.isOnAnySpace
                    && cgWin.hasStandardWindowTag
                    && cgWin.sharingState != 0
                    && !trimmedTitle.isEmpty
                    && trimmedTitle == trimmedAppName
                    && cgWin.bounds.width >= 160
                    && cgWin.bounds.height >= 100

                guard cgWin.isOnScreen || isOtherSpaceOrderedInWindow || isMinimizedStandardWindow || isSoleMainAppTrayWindow else {
                    continue
                }

                let resolvedTitle = nonEmptyTitle(cgWin.title, fallback: cgWin.ownerName, appName: appName)
                let appKitFrame = DockPreviewLayoutCalculator.appKitRect(
                    fromAX: cgWin.bounds,
                    primaryScreenHeight: primaryScreenHeight
                )
                let isMax = screenVisibleAXFrame.map {
                    DockWindowFrameRestorationStore.isFrameMaximized(
                        currentAXFrame: cgWin.bounds,
                        screenVisibleAXFrame: $0
                    )
                } ?? false

                result.append(
                    DockWindowItem(
                        windowID: cgWin.windowID,
                        pid: pid,
                        appName: appName,
                        bundleIdentifier: bundleIdentifier,
                        title: resolvedTitle,
                        axFrame: cgWin.bounds,
                        appKitFrame: appKitFrame,
                        isMinimized: isMinimized,
                        isFullscreen: false,
                        isMaximized: isMax && !isMinimized,
                        isOnScreen: (cgWin.isOnScreen || isSoleMainAppTrayWindow) && !isMinimized,
                        appIcon: appIcon,
                        axElement: nil
                    )
                )
            }
        }

        for axWin in validAXWindows {
            if let id = axWin.windowID, id != 0 {
                guard !seenWindowIDs.contains(id) else { continue }
                if !appCGWindows.isEmpty && !axWin.isMinimized && !axWin.isFullscreen {
                    continue
                }
                seenWindowIDs.insert(id)
                let resolvedTitle = nonEmptyTitle(axWin.title, fallback: "", appName: appName)
                let appKitFrame = DockPreviewLayoutCalculator.appKitRect(
                    fromAX: axWin.axFrame,
                    primaryScreenHeight: primaryScreenHeight
                )
                let isMax = screenVisibleAXFrame.map {
                    DockWindowFrameRestorationStore.isFrameMaximized(
                        currentAXFrame: axWin.axFrame,
                        screenVisibleAXFrame: $0
                    )
                } ?? false

                result.append(
                    DockWindowItem(
                        windowID: id,
                        pid: pid,
                        appName: appName,
                        bundleIdentifier: bundleIdentifier,
                        title: resolvedTitle,
                        axFrame: axWin.axFrame,
                        appKitFrame: appKitFrame,
                        isMinimized: axWin.isMinimized,
                        isFullscreen: axWin.isFullscreen,
                        isMaximized: isMax && !axWin.isFullscreen && !axWin.isMinimized,
                        isOnScreen: !axWin.isMinimized,
                        appIcon: appIcon,
                        axElement: axWin.axElement
                    )
                )
            }
        }

        for (idx, axWin) in unmatchedAXWindows.enumerated() where !consumedAXIndices.contains(idx) {
            if !appCGWindows.isEmpty && !axWin.isMinimized && !axWin.isFullscreen {
                continue
            }
            let syntheticID = CGWindowID(Self.syntheticWindowIDBase + UInt32(pid % 10_000) * 100 + UInt32(idx + 1))
            guard !seenWindowIDs.contains(syntheticID) else { continue }
            seenWindowIDs.insert(syntheticID)

            let resolvedTitle = nonEmptyTitle(axWin.title, fallback: "", appName: appName)
            let appKitFrame = DockPreviewLayoutCalculator.appKitRect(
                fromAX: axWin.axFrame,
                primaryScreenHeight: primaryScreenHeight
            )
            result.append(
                DockWindowItem(
                    windowID: syntheticID,
                    pid: pid,
                    appName: appName,
                    bundleIdentifier: bundleIdentifier,
                    title: resolvedTitle,
                    axFrame: axWin.axFrame,
                    appKitFrame: appKitFrame,
                    isMinimized: axWin.isMinimized,
                    isFullscreen: axWin.isFullscreen,
                    isMaximized: false,
                    isOnScreen: !axWin.isMinimized,
                    appIcon: appIcon,
                    axElement: axWin.axElement
                )
            )
        }

        return result
    }

    private static func findBestMatchingAXWindowIndex(
        for cgWin: RawCGWindowDescriptor,
        in candidates: [RawAXWindowDescriptor],
        excluding consumed: Set<Int>
    ) -> Int? {
        let cgTitle = cgWin.title.trimmingCharacters(in: .whitespacesAndNewlines)

        if !cgTitle.isEmpty {
            for (idx, candidate) in candidates.enumerated() where !consumed.contains(idx) {
                let axTitle = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if axTitle == cgTitle && frameDistance(cgWin.bounds, candidate.axFrame) < 120 {
                    return idx
                }
            }
        }

        var bestIndex: Int?
        var bestDistance: CGFloat = 60.0
        for (idx, candidate) in candidates.enumerated() where !consumed.contains(idx) {
            let dist = frameDistance(cgWin.bounds, candidate.axFrame)
            if dist < bestDistance {
                bestDistance = dist
                bestIndex = idx
            }
        }
        return bestIndex
    }

    static func frameDistance(_ a: CGRect, _ b: CGRect) -> CGFloat {
        abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height)
    }

    private static func nonEmptyTitle(_ primary: String, fallback: String, appName: String) -> String {
        let p = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !p.isEmpty { return p }
        let f = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !f.isEmpty { return f }
        return appName
    }

    // MARK: - Live Window Enumeration

    public func enumerateWindows(
        for pid: pid_t,
        appName: String? = nil,
        bundleIdentifier: String? = nil,
        appIcon: NSImage? = nil
    ) -> [DockWindowItem] {
        let runningApp = NSRunningApplication(processIdentifier: pid)
        let resolvedName = appName ?? runningApp?.localizedName ?? runningApp?.bundleIdentifier ?? "应用"
        let resolvedBundleID = bundleIdentifier ?? runningApp?.bundleIdentifier
        let resolvedIcon = appIcon ?? runningApp?.icon

        let primaryHeight = DockPreviewLayoutCalculator.primaryScreenHeight()
        let visibleAppKitFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleAXFrame = DockPreviewLayoutCalculator.axRect(
            fromAppKit: visibleAppKitFrame,
            primaryScreenHeight: primaryHeight
        )

        let cgDescriptors = Self.captureCGWindowDescriptors(filteringPID: pid)
        let axDescriptors = Self.captureAXWindowDescriptors(for: pid)

        return Self.mergeWindows(
            for: pid,
            appName: resolvedName,
            bundleIdentifier: resolvedBundleID,
            appIcon: resolvedIcon,
            cgWindows: cgDescriptors,
            axWindows: axDescriptors,
            primaryScreenHeight: primaryHeight,
            screenVisibleAXFrame: visibleAXFrame,
            appIsHidden: runningApp?.isHidden ?? false
        )
    }

    public func enumerateAllRunningAppWindowGroups() -> [DockAppWindowGroup] {
        let primaryHeight = DockPreviewLayoutCalculator.primaryScreenHeight()
        let visibleAppKitFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let visibleAXFrame = DockPreviewLayoutCalculator.axRect(
            fromAppKit: visibleAppKitFrame,
            primaryScreenHeight: primaryHeight
        )

        let allCGDescriptors = Self.captureCGWindowDescriptors(filteringPID: nil)
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }

        var groups: [DockAppWindowGroup] = []
        for app in runningApps {
            let pid = app.processIdentifier
            let name = app.localizedName ?? app.bundleIdentifier ?? "应用"
            let axDescriptors = Self.captureAXWindowDescriptors(for: pid)
            let windows = Self.mergeWindows(
                for: pid,
                appName: name,
                bundleIdentifier: app.bundleIdentifier,
                appIcon: app.icon,
                cgWindows: allCGDescriptors,
                axWindows: axDescriptors,
                primaryScreenHeight: primaryHeight,
                screenVisibleAXFrame: visibleAXFrame,
                appIsHidden: app.isHidden
            )
            if !windows.isEmpty {
                groups.append(
                    DockAppWindowGroup(
                        pid: pid,
                        appName: name,
                        bundleIdentifier: app.bundleIdentifier,
                        appIcon: app.icon,
                        windows: windows
                    )
                )
            }
        }
        return groups
    }

    // MARK: - Live CGWindow & AXWindow Capture Helpers

    public static func captureCGWindowDescriptors(filteringPID: pid_t? = nil) -> [RawCGWindowDescriptor] {
        guard let rawList = CGWindowListCopyWindowInfo(
            [.optionAll, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return rawList.compactMap { dict in
            guard let desc = RawCGWindowDescriptor.from(dictionary: dict) else { return nil }
            if let filteringPID, desc.ownerPID != filteringPID {
                return nil
            }
            return desc
        }
    }

    public static func captureAXWindowDescriptors(for pid: pid_t) -> [RawAXWindowDescriptor] {
        guard AXIsProcessTrusted(), pid > 0 else { return [] }

        // If querying our own process, read from NSApp.windows directly to avoid main-thread AX self-lock
        if pid == ProcessInfo.processInfo.processIdentifier {
            let primaryHeight = DockPreviewLayoutCalculator.primaryScreenHeight()
            return NSApp.windows.compactMap { window in
                guard window.windowNumber > 0,
                      window.styleMask.contains(.titled),
                      window.isVisible || window.isMiniaturized
                else {
                    return nil
                }
                let axFrame = DockPreviewLayoutCalculator.axRect(
                    fromAppKit: window.frame,
                    primaryScreenHeight: primaryHeight
                )
                return RawAXWindowDescriptor(
                    windowID: CGWindowID(window.windowNumber),
                    pid: pid,
                    role: kAXWindowRole as String,
                    subrole: kAXStandardWindowSubrole as String,
                    title: window.title,
                    axFrame: axFrame,
                    isMinimized: window.isMiniaturized,
                    isFullscreen: window.styleMask.contains(.fullScreen),
                    hasCloseButton: window.styleMask.contains(.closable),
                    axElement: nil
                )
            }
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axMessagingTimeout)

        let candidates = AXAttributeReader.windowCandidates(for: appElement)

        var descriptors: [RawAXWindowDescriptor] = []
        for axWin in candidates {
            AXUIElementSetMessagingTimeout(axWin, axMessagingTimeout)
            let role = AXAttributeReader.copyString(axWin, attribute: kAXRoleAttribute as String) ?? (kAXWindowRole as String)
            let subrole = AXAttributeReader.copyString(axWin, attribute: kAXSubroleAttribute as String)
            let title = AXAttributeReader.copyString(axWin, attribute: kAXTitleAttribute as String) ?? ""
            let pos = AXAttributeReader.copyPoint(axWin, attribute: kAXPositionAttribute as String) ?? .zero
            let size = AXAttributeReader.copySize(axWin, attribute: kAXSizeAttribute as String) ?? .zero
            let isMinimized = AXAttributeReader.copyBool(axWin, attribute: kAXMinimizedAttribute as String) ?? false
            let isFullscreen = AXAttributeReader.copyBool(axWin, attribute: "AXFullScreen") ?? false
            let hasClose = AXAttributeReader.copyElement(axWin, attribute: kAXCloseButtonAttribute as String) != nil

            var winID: CGWindowID = 0
            let resolvedID: CGWindowID? = (_AXUIElementGetWindow(axWin, &winID) == .success && winID != 0)
                ? winID
                : nil

            descriptors.append(
                RawAXWindowDescriptor(
                    windowID: resolvedID,
                    pid: pid,
                    role: role,
                    subrole: subrole,
                    title: title,
                    axFrame: CGRect(origin: pos, size: size),
                    isMinimized: isMinimized,
                    isFullscreen: isFullscreen,
                    hasCloseButton: hasClose,
                    axElement: axWin
                )
            )
        }

        return descriptors
    }
}
