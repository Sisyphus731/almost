import CoreGraphics
import Foundation

// MARK: - Pure Hover State Machine

/// Pure, deterministic state machine governing Dock icon hover detection,
/// panel enter/keep-alive corridor, anti-flicker hide grace period, and `⌥⌘D` overview mode.
public final class DockHoverStateMachine {
    public enum State: Equatable {
        case idle
        case pendingHover(tile: DockTileItem, startedAt: TimeInterval)
        case showingHover(tile: DockTileItem, hasEnteredPanel: Bool)
        case pendingSwitch(currentTile: DockTileItem, nextTile: DockTileItem, hasEnteredPanel: Bool, startedAt: TimeInterval)
        case pendingHide(tile: DockTileItem, hasEnteredPanel: Bool, startedAt: TimeInterval)
        case showingOverview
    }

    public enum Action: Equatable {
        case none
        case openHoverPanel(tile: DockTileItem)
        case switchHoverPanel(tile: DockTileItem)
        case closePanel
        case openOverviewPanel
    }

    public enum PointerZone: Equatable {
        case insidePanel
        case insideCorridor
        case onSameDockTile(DockTileItem)
        case onOtherDockTile(DockTileItem)
        case outside
    }

    public private(set) var state: State = .idle
    public var hoverDelay: TimeInterval
    public var switchDelay: TimeInterval
    public var hideGracePeriod: TimeInterval
    public var panelStayMargin: CGFloat

    public init(
        hoverDelay: TimeInterval = FeatureToggles.Defaults.dockPreviewHoverDelay,
        switchDelay: TimeInterval = 0.08,
        hideGracePeriod: TimeInterval = 0.22,
        panelStayMargin: CGFloat = DockPreviewLayoutCalculator.panelStayMargin
    ) {
        self.hoverDelay = FeatureToggles.sanitizeHoverDelay(hoverDelay)
        self.switchDelay = max(0.02, switchDelay)
        self.hideGracePeriod = max(0.05, hideGracePeriod)
        self.panelStayMargin = panelStayMargin
    }

    public func classifyZone(
        appKitPoint: CGPoint,
        activeTile: DockTileItem,
        hoveredTile: DockTileItem?,
        panelFrame: CGRect?,
        corridor: DockHoverCorridor?,
        hasEnteredPanel: Bool
    ) -> PointerZone {
        if let panelFrame {
            let effectivePanelRect = hasEnteredPanel
                ? panelFrame.insetBy(dx: -panelStayMargin, dy: -panelStayMargin)
                : panelFrame
            if effectivePanelRect.contains(appKitPoint) {
                return .insidePanel
            }
        }

        if let hoveredTile, hoveredTile.isRunning {
            if hoveredTile.pid == activeTile.pid {
                return .onSameDockTile(hoveredTile)
            } else {
                return .onOtherDockTile(hoveredTile)
            }
        }

        if !hasEnteredPanel, let corridor, corridor.contains(appKitPoint) {
            return .insideCorridor
        }

        return .outside
    }

    @discardableResult
    public func evaluate(
        appKitPoint: CGPoint,
        hoveredTile: DockTileItem?,
        panelFrame: CGRect?,
        corridor: DockHoverCorridor?,
        timestamp: TimeInterval
    ) -> Action {
        switch state {
        case .idle:
            guard let tile = hoveredTile, tile.isRunning else {
                return .none
            }
            if hoverDelay <= 0.001 {
                state = .showingHover(tile: tile, hasEnteredPanel: false)
                return .openHoverPanel(tile: tile)
            }
            state = .pendingHover(tile: tile, startedAt: timestamp)
            return .none

        case let .pendingHover(pendingTile, startedAt):
            guard let tile = hoveredTile, tile.isRunning else {
                state = .idle
                return .none
            }
            if tile.pid != pendingTile.pid {
                state = .pendingHover(tile: tile, startedAt: timestamp)
                return .none
            }
            if timestamp - startedAt >= hoverDelay {
                state = .showingHover(tile: tile, hasEnteredPanel: false)
                return .openHoverPanel(tile: tile)
            }
            return .none

        case let .showingHover(activeTile, hasEnteredPanel):
            let zone = classifyZone(
                appKitPoint: appKitPoint,
                activeTile: activeTile,
                hoveredTile: hoveredTile,
                panelFrame: panelFrame,
                corridor: corridor,
                hasEnteredPanel: hasEnteredPanel
            )
            switch zone {
            case .insidePanel:
                state = .showingHover(tile: activeTile, hasEnteredPanel: true)
                return .none
            case .insideCorridor, .onSameDockTile:
                state = .showingHover(tile: activeTile, hasEnteredPanel: hasEnteredPanel)
                return .none
            case let .onOtherDockTile(otherTile):
                if switchDelay <= 0.001 {
                    state = .showingHover(tile: otherTile, hasEnteredPanel: false)
                    return .switchHoverPanel(tile: otherTile)
                }
                state = .pendingSwitch(
                    currentTile: activeTile,
                    nextTile: otherTile,
                    hasEnteredPanel: hasEnteredPanel,
                    startedAt: timestamp
                )
                return .none
            case .outside:
                state = .pendingHide(
                    tile: activeTile,
                    hasEnteredPanel: hasEnteredPanel,
                    startedAt: timestamp
                )
                return .none
            }

        case let .pendingSwitch(currentTile, nextTile, hasEnteredPanel, startedAt):
            let zone = classifyZone(
                appKitPoint: appKitPoint,
                activeTile: currentTile,
                hoveredTile: hoveredTile,
                panelFrame: panelFrame,
                corridor: corridor,
                hasEnteredPanel: hasEnteredPanel
            )
            switch zone {
            case .insidePanel:
                state = .showingHover(tile: currentTile, hasEnteredPanel: true)
                return .none
            case .insideCorridor, .onSameDockTile:
                state = .showingHover(tile: currentTile, hasEnteredPanel: hasEnteredPanel)
                return .none
            case let .onOtherDockTile(otherTile):
                if otherTile.pid != nextTile.pid {
                    state = .pendingSwitch(
                        currentTile: currentTile,
                        nextTile: otherTile,
                        hasEnteredPanel: hasEnteredPanel,
                        startedAt: timestamp
                    )
                    return .none
                }
                if timestamp - startedAt >= switchDelay {
                    state = .showingHover(tile: otherTile, hasEnteredPanel: false)
                    return .switchHoverPanel(tile: otherTile)
                }
                return .none
            case .outside:
                state = .pendingHide(
                    tile: currentTile,
                    hasEnteredPanel: hasEnteredPanel,
                    startedAt: timestamp
                )
                return .none
            }

        case let .pendingHide(activeTile, hasEnteredPanel, startedAt):
            let zone = classifyZone(
                appKitPoint: appKitPoint,
                activeTile: activeTile,
                hoveredTile: hoveredTile,
                panelFrame: panelFrame,
                corridor: corridor,
                hasEnteredPanel: hasEnteredPanel
            )
            switch zone {
            case .insidePanel:
                // Pointer re-entered the preview panel within the grace period: cancel hide!
                state = .showingHover(tile: activeTile, hasEnteredPanel: true)
                return .none
            case .insideCorridor, .onSameDockTile:
                // Pointer returned to the Dock icon or corridor within the grace period: cancel hide!
                state = .showingHover(tile: activeTile, hasEnteredPanel: hasEnteredPanel)
                return .none
            case let .onOtherDockTile(otherTile):
                state = .pendingSwitch(
                    currentTile: activeTile,
                    nextTile: otherTile,
                    hasEnteredPanel: hasEnteredPanel,
                    startedAt: timestamp
                )
                return .none
            case .outside:
                if timestamp - startedAt >= hideGracePeriod {
                    state = .idle
                    return .closePanel
                }
                return .none
            }

        case .showingOverview:
            // Overview mode remains open until user clicks a window, clicks outside, or presses ⌥⌘D / ESC.
            return .none
        }
    }

    @discardableResult
    public func handleMouseDown(appKitPoint: CGPoint, panelFrame: CGRect?) -> Action {
        switch state {
        case .idle:
            return .none
        case .pendingHover:
            state = .idle
            return .none
        case .showingHover, .pendingSwitch, .pendingHide, .showingOverview:
            if let panelFrame,
               panelFrame.insetBy(dx: -2, dy: -2).contains(appKitPoint) {
                return .none
            }
            state = .idle
            return .closePanel
        }
    }

    @discardableResult
    public func toggleOverview() -> Action {
        if case .showingOverview = state {
            state = .idle
            return .closePanel
        } else {
            state = .showingOverview
            return .openOverviewPanel
        }
    }

    @discardableResult
    public func openOverview() -> Action {
        state = .showingOverview
        return .openOverviewPanel
    }

    /// If the state machine recently entered `.pendingHide` (e.g. cursor nudged while user pressed a screenshot hotkey),
    /// restores `.showingHover` so the preview panel stays open for the screenshot.
    public func cancelPendingHideForScreenshot() {
        if case let .pendingHide(tile, hasEnteredPanel, _) = state {
            state = .showingHover(tile: tile, hasEnteredPanel: hasEnteredPanel)
        }
    }

    public var isPanelActiveState: Bool {
        switch state {
        case .showingHover, .pendingSwitch, .pendingHide, .showingOverview:
            return true
        case .idle, .pendingHover:
            return false
        }
    }

    @discardableResult
    public func reset() -> Action {
        let wasShowing: Bool
        switch state {
        case .showingHover, .pendingSwitch, .pendingHide, .showingOverview:
            wasShowing = true
        case .idle, .pendingHover:
            wasShowing = false
        }
        state = .idle
        return wasShowing ? .closePanel : .none
    }
}
