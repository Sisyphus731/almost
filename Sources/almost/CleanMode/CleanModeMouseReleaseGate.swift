import CoreGraphics
import Foundation

/// Gate that safely manages mouse button press/release boundaries when entering and exiting Clean Mode.
///
/// Key responsibilities:
/// 1. **Entry Mouse-Up Pass-Through**: When the user activates Clean Mode by clicking a button,
///    the physical `leftMouseUp` of that activating click may arrive slightly after the `CGEventTap`
///    is installed. Passing through that single initial unmatched `leftMouseUp` prevents macOS from
///    believing the left mouse button is stuck down.
/// 2. **Tracked Press Lifecycle**: Tracks any mouse buttons pressed and supports safe invalidation
///    if a tap is temporarily disabled by timeout.
public struct CleanModeMouseReleaseGate: Sendable {
    public private(set) var allowInitialLeftMouseUp: Bool = false

    public private(set) var pressedButtons: Set<Int64> = []

    public private(set) var deactivationPending: Bool = false

    public init(allowInitialLeftMouseUp: Bool = true) {
        self.allowInitialLeftMouseUp = allowInitialLeftMouseUp
    }

    public mutating func armForActivation(allowInitialLeftMouseUp: Bool = true) {
        self.allowInitialLeftMouseUp = allowInitialLeftMouseUp
        self.pressedButtons.removeAll()
        self.deactivationPending = false
    }

    public mutating func shouldPassThrough(type: CGEventType, buttonNumber: Int64 = 0) -> Bool {
        switch type {
        case .leftMouseDown:
            // A fresh left click started after Clean Mode was already active:
            // cancel the initial release pass-through and block it.
            allowInitialLeftMouseUp = false
            return false

        case .leftMouseUp:
            if allowInitialLeftMouseUp {
                allowInitialLeftMouseUp = false
                return true
            }
            return false

        default:
            return false
        }
    }

    public mutating func buttonDown(_ button: Int64) {
        if button == 0 {
            allowInitialLeftMouseUp = false
        }
        pressedButtons.insert(button)
    }

    @discardableResult
    public mutating func buttonUp(_ button: Int64) -> Bool {
        let wasTracked = pressedButtons.remove(button) != nil
        return wasTracked && deactivationPending && pressedButtons.isEmpty
    }

    public mutating func requestDeactivation() -> Bool {
        deactivationPending = true
        return pressedButtons.isEmpty
    }

    public mutating func invalidateTrackedPresses() {
        pressedButtons.removeAll()
    }

    /// Forces expiration of the release wait so the user is never stranded.
    public mutating func releaseWaitExpired() -> Bool {
        guard deactivationPending else { return false }
        pressedButtons.removeAll()
        return true
    }

    public mutating func reset() {
        allowInitialLeftMouseUp = false
        pressedButtons.removeAll()
        deactivationPending = false
    }
}
