import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import almost
@Suite("Clean Mode Input Blocker, IME Guard & Controller Lifecycle Tests")
struct CleanModeLockTests {

    // MARK: - 13. InputEventBlocker Complete Event Mask

    @Test("InputEventBlocker mask covers all keyboard, mouse, scroll, media-key (14), and trackpad gestures (29...33)")
    func inputEventBlockerMaskCompleteness() {
        let expectedTypes: [CGEventType] = [
            .keyDown,
            .keyUp,
            .flagsChanged,
            .leftMouseDown,
            .leftMouseUp,
            .rightMouseDown,
            .rightMouseUp,
            .otherMouseDown,
            .otherMouseUp,
            .mouseMoved,
            .leftMouseDragged,
            .rightMouseDragged,
            .otherMouseDragged,
            .scrollWheel,
            CGEventType(rawValue: 14)!, // systemDefined (media/brightness/volume)
            CGEventType(rawValue: 29)!, // NSEvent.EventType.gesture
            CGEventType(rawValue: 30)!, // magnify
            CGEventType(rawValue: 31)!, // swipe
            CGEventType(rawValue: 32)!, // rotate
            CGEventType(rawValue: 33)!  // smartMagnify
        ]

        for eventType in expectedTypes {
            #expect(
                InputEventBlocker.isEventTypeIntercepted(eventType) == true,
                "Expected event type rawValue \(eventType.rawValue) to be intercepted"
            )
        }
        #expect(InputEventBlocker.interceptedEventTypes.count == expectedTypes.count)
    }

    // MARK: - 14. CleanModeMouseReleaseGate Initial LeftMouseUp Pass-Through

    @Test("CleanModeMouseReleaseGate allows the single initial leftMouseUp on entry and blocks subsequent events")
    func mouseReleaseGateAllowsSingleInitialLeftMouseUp() {
        var gate = CleanModeMouseReleaseGate()
        gate.armForActivation(allowInitialLeftMouseUp: true)
        #expect(gate.allowInitialLeftMouseUp == true)

        // First unmatched leftMouseUp (from clicking "立即开启清洁模式") passes through
        let firstReleasePassed = gate.shouldPassThrough(type: .leftMouseUp)
        #expect(firstReleasePassed == true)
        #expect(gate.allowInitialLeftMouseUp == false)

        // Any subsequent leftMouseUp or other mouse event is blocked
        #expect(gate.shouldPassThrough(type: .leftMouseUp) == false)
        #expect(gate.shouldPassThrough(type: .leftMouseDown) == false)
        #expect(gate.shouldPassThrough(type: .rightMouseUp) == false)
        #expect(gate.shouldPassThrough(type: .mouseMoved) == false)
    }

    // MARK: - 15. CleanModeMouseReleaseGate Blocks Clicks Started During Clean Mode & Tracks Lifecycle

    @Test("CleanModeMouseReleaseGate blocks leftMouseUp if leftMouseDown occurred after activation and tracks button lifecycle")
    func mouseReleaseGateBlocksFreshClickDuringCleanMode() {
        var gate = CleanModeMouseReleaseGate()
        gate.armForActivation(allowInitialLeftMouseUp: true)

        // A new leftMouseDown occurs while in Clean Mode: cancels initial pass-through and blocks both down & up
        #expect(gate.shouldPassThrough(type: .leftMouseDown) == false)
        #expect(gate.allowInitialLeftMouseUp == false)
        #expect(gate.shouldPassThrough(type: .leftMouseUp) == false)

        // Tracked press & deactivation lifecycle
        gate.buttonDown(0)
        #expect(gate.pressedButtons.contains(0))
        #expect(gate.requestDeactivation() == false)
        #expect(gate.deactivationPending == true)
        #expect(gate.buttonUp(0) == true)
        #expect(gate.pressedButtons.isEmpty)

        // Timeout / invalidation safety
        gate.reset()
        gate.buttonDown(1)
        _ = gate.requestDeactivation()
        #expect(gate.releaseWaitExpired() == true)
        #expect(gate.pressedButtons.isEmpty)
    }

    // MARK: - 16. CleanModeController Strict Separation of Feature Toggle vs Active State

    @Test("CleanModeController never auto-activates on init or toggle, and immediately exits when feature is disabled")
    func controllerStrictToggleAndStateSeparation() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)

        var tapStartCount = 0
        var tapStopCount = 0

        let controller = CleanModeController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false,
            eventTapStarter: {
                tapStartCount += 1
                return true
            },
            eventTapStopper: {
                tapStopCount += 1
            }
        )

        // 1. Must be inactive at launch even though isCleanModeFeatureEnabled defaults to true
        #expect(toggles.isCleanModeFeatureEnabled == true)
        #expect(controller.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)
        #expect(tapStartCount == 0)

        // 2. Toggling isCleanModeFeatureEnabled off and on must NEVER activate Clean Mode
        toggles.isCleanModeFeatureEnabled = false
        #expect(controller.isActive == false)
        toggles.isCleanModeFeatureEnabled = true
        #expect(controller.isActive == false)
        #expect(tapStartCount == 0)

        // 3. Explicit engage() activates Clean Mode
        let engaged = controller.engage()
        #expect(engaged == true)
        #expect(controller.isActive == true)
        #expect(toggles.isCleanModeEngaged == true)
        #expect(tapStartCount == 1)

        // 4. Turning off isCleanModeFeatureEnabled while active must immediately exit Clean Mode
        toggles.isCleanModeFeatureEnabled = false
        #expect(controller.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)
        #expect(tapStopCount == 1)

        // 5. Attempting to engage while feature is disabled must be rejected
        let engagedWhileDisabled = controller.engage()
        #expect(engagedWhileDisabled == false)
        #expect(controller.isActive == false)
    }

    // MARK: - 17. CleanModeController Safety Fuse 2: Tap Creation Failure Never Shows Black Screen

    @Test("CleanModeController never enters black screen when tapCreate fails and triggers permission guide")
    func controllerNeverActivatesWhenTapCreateFails() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)
        var didPromptPermissions = false

        let controller = CleanModeController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false,
            eventTapStarter: { false }, // Simulate tapCreate failure (missing permission)
            permissionPromptHandler: { didPromptPermissions = true }
        )

        let engaged = controller.engage()
        #expect(engaged == false)
        #expect(controller.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)
        #expect(controller.overlayWindowCount == 0)
        #expect(didPromptPermissions == true)
    }

    // MARK: - 18. CleanModeController End-to-End 6x Command Unlock & Safety Fuse 1 Tap Failure Exit

    @Test("CleanModeController unlocks after 6x Command taps and auto-exits on abnormal tap failure")
    func controllerEndToEndUnlockAndAbnormalTapFailureExit() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)

        let controller = CleanModeController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false,
            eventTapStarter: { true }
        )

        // Engage Clean Mode
        #expect(controller.engage() == true)
        #expect(controller.isActive == true)

        // Tap Command 5 times: progress updates 1...5, still active
        for i in 0..<5 {
            _ = simulatePureCommandTap(
                on: controller.commandDetector,
                at: 200.0 + Double(i) * 0.2
            )
            #expect(controller.currentUnlockCount == i + 1)
            #expect(controller.isActive == true)
        }

        // 6th Command tap: immediately disengages Clean Mode!
        _ = simulatePureCommandTap(
            on: controller.commandDetector,
            at: 201.0
        )
        #expect(controller.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)
        #expect(controller.currentUnlockCount == 0)

        //Re-engage and test Safety Fuse 1 (onTapAbnormalFailure immediately exits Clean Mode)
        #expect(controller.engage() == true)
        #expect(controller.isActive == true)
        controller.inputBlocker.onTapAbnormalFailure?()
        #expect(controller.isActive == false)
        #expect(toggles.isCleanModeEngaged == false)
    }

    // MARK: - 19. Physical Globe / Fn Key (`地球键`, keyCode 63, `.maskSecondaryFn`) & Typeless Secure Input Lock

    @Test("Globe / Fn key (keyCode 63, .maskSecondaryFn) and Fn+Command chords are blocked and reset unlock progress")
    func globeFnKeyAndChordAreBlockedAndResetCount() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)

        // 1. Standalone Globe / Fn key press (with .maskSecondaryFn) after 4 Command taps must reset count to 0
        for i in 0..<4 {
            _ = simulatePureCommandTap(on: detector, at: 300.0 + Double(i) * 0.2)
        }
        #expect(detector.currentCount == 4)

        let globePressUnlocked = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.functionGlobeKeyCode,
            flags: .maskSecondaryFn,
            timestamp: 300.9
        )
        #expect(globePressUnlocked == false)
        #expect(detector.currentCount == 0)

        // 2. Holding Globe / Fn (.maskSecondaryFn) while pressing Left or Right Command must also reject and reset
        for i in 0..<3 {
            _ = simulatePureCommandTap(on: detector, at: 302.0 + Double(i) * 0.2)
        }
        #expect(detector.currentCount == 3)

        let fnPlusCommandUnlocked = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.leftCommandKeyCode,
            flags: [.maskCommand, .maskSecondaryFn],
            timestamp: 302.7
        )
        #expect(fnPlusCommandUnlocked == false)
        #expect(detector.currentCount == 0)

        // 3. NSEvent.ModifierFlags.function maps cleanly to CGEventFlags.maskSecondaryFn for Secure Event Input local monitors
        let convertedFlags = CommandSequenceDetector.cgEventFlags(from: [.command, .function])
        #expect(convertedFlags.contains(.maskCommand) == true)
        #expect(convertedFlags.contains(.maskSecondaryFn) == true)
    }

    @Test("InputEventBlocker intercepts supplemental hardware events while preserving AppKitDefined (13) activation lifecycle")
    func inputEventBlockerHardwareMaskPreservesAppKitActivation() {
        // Supplemental hardware events (Force Touch pressure=34, Touch Bar=37, begin/endGesture=19/20, tablet=23/24) are blocked
        for raw: UInt32 in [18, 19, 20, 23, 24, 34, 37, 38] {
            let type = CGEventType(rawValue: raw)!
            #expect(
                InputEventBlocker.isEventTypeIntercepted(type) == true,
                "Expected supplemental hardware CGEventType(\(raw)) to be intercepted"
            )
        }

        // AppKitDefined (13) MUST NOT be intercepted so NSApp.activate & CleanModeOverlayWindow key focus work under Secure Event Input
        let appKitDefined = CGEventType(rawValue: 13)!
        #expect(InputEventBlocker.isEventTypeIntercepted(appKitDefined) == false)

        // Idle InputEventBlocker never holds Secure Event Input or Symbolic HotKey suppression
        let blocker = InputEventBlocker(commandDetector: CommandSequenceDetector())
        #expect(blocker.isSecureInputEnabled == false)
        #expect(blocker.isSymbolicHotKeysSuppressed == false)
        blocker.stop()
        #expect(blocker.isSecureInputEnabled == false)
        #expect(blocker.isSymbolicHotKeysSuppressed == false)
    }

    // MARK: - 20. WeType / Third-Party IME ASCII Isolation & 1:1 Input Source Restoration Across All Exit Paths

    @Test("CleanModeInputSourceGuard switches non-ASCII IME (WeType) to ABC during Clean Mode and restores 1:1 on every exit path")
    func inputSourceGuardSwitchesToASCIIAndRestoresAcrossAllExitPaths() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var activeInputSource = "com.tencent.inputmethod.wetype.pinyin"
        var selectionHistory: [String] = []

        let guardObj = CleanModeInputSourceGuard(
            currentInputSourceIDProvider: { activeInputSource },
            asciiInputSourceIDProvider: { "com.apple.keylayout.ABC" },
            selectInputSourceByID: { target in
                selectionHistory.append(target)
                activeInputSource = target
                return true
            }
        )

        let toggles = FeatureToggles(defaults: defaults)
        let permissions = PermissionsManager(observeAppActivation: false)
        let controller = CleanModeController(
            featureToggles: toggles,
            permissionsManager: permissions,
            enableSystemSideEffects: false,
            eventTapStarter: { true },
            inputSourceGuard: guardObj
        )

        // Path A: Engage switches WeType -> ABC; mid-lock IME switch attempt snaps back to ABC without losing original ID;
        // normal 6x Right Command (keyCode 54) unlock restores WeType 1:1.
        #expect(controller.engage() == true)
        #expect(activeInputSource == "com.apple.keylayout.ABC")
        #expect(guardObj.isSwitchedToASCII == true)
        #expect(guardObj.previousInputSourceID == "com.tencent.inputmethod.wetype.pinyin")

        // Simulate external IME trying to hijack back while locked
        activeInputSource = "com.tencent.inputmethod.wetype.pinyin"
        guardObj.enforceASCIIIfNeeded()
        #expect(activeInputSource == "com.apple.keylayout.ABC")
        #expect(guardObj.previousInputSourceID == "com.tencent.inputmethod.wetype.pinyin")

        for i in 0..<6 {
            _ = simulatePureCommandTap(
                on: controller.commandDetector,
                keyCode: CommandSequenceDetector.rightCommandKeyCode,
                at: 400.0 + Double(i) * 0.2
            )
        }
        #expect(controller.isActive == false)
        #expect(activeInputSource == "com.tencent.inputmethod.wetype.pinyin")
        #expect(guardObj.isSwitchedToASCII == false)

        // Calling restoreIfNeeded again must be a safe idempotent no-op
        let countBeforeExtraRestore = selectionHistory.count
        #expect(guardObj.restoreIfNeeded() == false)
        #expect(selectionHistory.count == countBeforeExtraRestore)

        // Path B: Abnormal tap failure fuse restores WeType 1:1
        #expect(controller.engage() == true)
        #expect(activeInputSource == "com.apple.keylayout.ABC")
        controller.inputBlocker.onTapAbnormalFailure?()
        #expect(controller.isActive == false)
        #expect(activeInputSource == "com.tencent.inputmethod.wetype.pinyin")

        // Path C: Disabling Clean Mode module toggle mid-lock restores WeType 1:1
        #expect(controller.engage() == true)
        #expect(activeInputSource == "com.apple.keylayout.ABC")
        toggles.isCleanModeFeatureEnabled = false
        #expect(controller.isActive == false)
        #expect(activeInputSource == "com.tencent.inputmethod.wetype.pinyin")

        // Path D: When user is ALREADY on ABC, engage/disengage performs zero redundant switches
        toggles.isCleanModeFeatureEnabled = true
        activeInputSource = "com.apple.keylayout.ABC"
        let countBeforeASCIIOnly = selectionHistory.count
        #expect(controller.engage() == true)
        #expect(guardObj.isSwitchedToASCII == false)
        controller.disengage()
        #expect(selectionHistory.count == countBeforeASCIIOnly)
        #expect(activeInputSource == "com.apple.keylayout.ABC")
    }

    // MARK: - 20. InputEventBlocker HID Head-Priority Displacement Detection & Zero Standby Residue

    @Test("InputEventBlocker detects HID head displacement by third-party IMEs (e.g. WeType) and leaves zero guard timer when stopped")
    func inputEventBlockerHeadDisplacementAndZeroResidue() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        var simulatedHeadPID: pid_t? = myPID

        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)
        let blocker = InputEventBlocker(
            commandDetector: detector,
            headGuardInterval: 0.010,
            hidHeadPIDProvider: { simulatedHeadPID }
        )

        #expect(blocker.headGuardInterval == 0.010)
        #expect(blocker.isHeadGuardActive == false)
        #expect(blocker.isDisplacedFromHIDHead(currentPID: myPID) == false)

        // Simulate WeType (different PID) jumping to index 0 of .cghidEventTap
        simulatedHeadPID = myPID + 999
        #expect(blocker.isDisplacedFromHIDHead(currentPID: myPID) == true)

        // Once almost reclaims index 0, displacement returns false
        simulatedHeadPID = myPID
        #expect(blocker.isDisplacedFromHIDHead(currentPID: myPID) == false)

        // Stopping blocker guarantees head-guard timer is completely torn down (0% standby CPU)
        blocker.stop()
        #expect(blocker.isHeadGuardActive == false)
    }
}
