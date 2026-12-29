import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import almost
@Suite("Clean Mode 6x Command Sequence Detector Tests")
struct CommandSequenceDetectorTests {

    // MARK: - 1. 6x Left Command Unlock

    @Test("6 consecutive Left Command taps within 1.8s threshold unlock and report progress 1...6")
    func sixLeftCommandTapsUnlock() {
        var progressHistory: [Int] = []
        var unlockCallbackCount = 0

        let detector = CommandSequenceDetector(
            targetCount: 6,
            maxInterval: 1.8,
            onProgressChanged: { progressHistory.append($0) },
            onUnlock: { unlockCallbackCount += 1 }
        )

        for i in 0..<5 {
            let unlocked = simulatePureCommandTap(
                on: detector,
                keyCode: CommandSequenceDetector.leftCommandKeyCode,
                at: Double(i) * 0.25
            )
            #expect(unlocked == false)
            #expect(detector.currentCount == i + 1)
        }

        let finalUnlocked = simulatePureCommandTap(
            on: detector,
            keyCode: CommandSequenceDetector.leftCommandKeyCode,
            at: 5 * 0.25
        )
        #expect(finalUnlocked == true)
        #expect(detector.currentCount == 6)
        #expect(unlockCallbackCount == 1)
        #expect(progressHistory == [1, 2, 3, 4, 5, 6])
    }

    // MARK: - 2. 6x Right Command Unlock

    @Test("6 consecutive Right Command taps unlock reliably")
    func sixRightCommandTapsUnlock() {
        var didUnlock = false
        let detector = CommandSequenceDetector(
            targetCount: 6,
            maxInterval: 1.8,
            onUnlock: { didUnlock = true }
        )

        for i in 0..<6 {
            let unlocked = simulatePureCommandTap(
                on: detector,
                keyCode: CommandSequenceDetector.rightCommandKeyCode,
                at: 10.0 + Double(i) * 0.3
            )
            #expect(unlocked == (i == 5))
        }
        #expect(didUnlock == true)
    }

    // MARK: - 3. Mixed Left and Right Command Taps

    @Test("Alternating Left Command (55) and Right Command (54) taps accumulate to 6 and unlock")
    func alternatingLeftAndRightCommandTapsUnlock() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)
        let keyCodes: [UInt16] = [55, 54, 55, 54, 55, 54]

        for (index, code) in keyCodes.enumerated() {
            let unlocked = simulatePureCommandTap(
                on: detector,
                keyCode: code,
                at: 50.0 + Double(index) * 0.2
            )
            #expect(unlocked == (index == 5))
        }
        #expect(detector.currentCount == 6)
    }

    // MARK: - 4. Timeout Reset Between Taps

    @Test("Command tap arriving after maxInterval (1.8s) restarts count at 1 instead of unlocking")
    func interTapTimeoutRestartsSequence() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)

        // Tap 5 times within window
        for i in 0..<5 {
            let unlocked = simulatePureCommandTap(on: detector, at: Double(i) * 0.2)
            #expect(unlocked == false)
        }
        #expect(detector.currentCount == 5)

        // Wait 2.0s (> 1.8s) before the next tap: must reset and count as 1, NOT 6!
        let unlockedAfterPause = simulatePureCommandTap(on: detector, at: 0.8 + 2.0)
        #expect(unlockedAfterPause == false)
        #expect(detector.currentCount == 1)
    }

    // MARK: - 5. Explicit Timeout Expiration (`expireIfNeeded`)

    @Test("expireIfNeeded resets partial Command progress to 0 when idle beyond maxInterval")
    func explicitTimeoutExpirationResetsToZero() {
        var latestProgress = -1
        let detector = CommandSequenceDetector(
            targetCount: 6,
            maxInterval: 1.8,
            onProgressChanged: { latestProgress = $0 }
        )

        _ = simulatePureCommandTap(on: detector, at: 100.0)
        _ = simulatePureCommandTap(on: detector, at: 100.3)
        #expect(detector.currentCount == 2)
        #expect(latestProgress == 2)

        // Within 1.8s window: should not expire
        let expiredEarly = detector.expireIfNeeded(now: 101.5)
        #expect(expiredEarly == false)
        #expect(detector.currentCount == 2)

        // Past 1.8s window (100.3 + 1.9 = 102.2): must expire and notify 0
        let expiredLate = detector.expireIfNeeded(now: 102.2)
        #expect(expiredLate == true)
        #expect(detector.currentCount == 0)
        #expect(latestProgress == 0)
    }

    // MARK: - 6. Chord Modifier: Command + Shift Resets Count

    @Test("Pressing Command + Shift chord resets count to 0 and never unlocks")
    func commandPlusShiftChordResetsCount() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)

        for i in 0..<4 {
            _ = simulatePureCommandTap(on: detector, at: Double(i) * 0.2)
        }
        #expect(detector.currentCount == 4)

        // Simultaneous Command + Shift
        let unlocked = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.leftCommandKeyCode,
            flags: [.maskCommand, .maskShift],
            timestamp: 1.0
        )
        #expect(unlocked == false)
        #expect(detector.currentCount == 0)
    }

    // MARK: - 7. Chord Modifiers: Command + Option & Command + Control Reset Count

    @Test("Pressing Command + Option or Command + Control resets count to 0")
    func commandPlusOptionOrControlResetsCount() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)

        _ = simulatePureCommandTap(on: detector, at: 0.1)
        _ = simulatePureCommandTap(on: detector, at: 0.3)
        #expect(detector.currentCount == 2)

        // Command + Option (.maskAlternate)
        _ = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.leftCommandKeyCode,
            flags: [.maskCommand, .maskAlternate],
            timestamp: 0.5
        )
        #expect(detector.currentCount == 0)

        _ = simulatePureCommandTap(on: detector, at: 0.7)
        _ = simulatePureCommandTap(on: detector, at: 0.9)
        #expect(detector.currentCount == 2)

        // Command + Control (.maskControl)
        _ = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.rightCommandKeyCode,
            flags: [.maskCommand, .maskControl],
            timestamp: 1.1
        )
        #expect(detector.currentCount == 0)
    }

    // MARK: - 8. Non-Command Modifier Keys Reset Count

    @Test("Pressing Shift, Control, Option, CapsLock, or Fn alone resets count to 0")
    func nonCommandModifiersResetCount() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)
        let nonCommandModifiers: [(UInt16, CGEventFlags)] = [
            (56, .maskShift),     // Left Shift
            (59, .maskControl),   // Left Control
            (58, .maskAlternate), // Left Option
            (57, .maskAlphaShift),// Caps Lock
            (63, [])              // Fn key
        ]

        var time = 1.0
        for (modKeyCode, modFlags) in nonCommandModifiers {
            _ = simulatePureCommandTap(on: detector, at: time)
            _ = simulatePureCommandTap(on: detector, at: time + 0.2)
            #expect(detector.currentCount == 2)

            _ = detector.handleFlagsChanged(
                keyCode: modKeyCode,
                flags: modFlags,
                timestamp: time + 0.35
            )
            #expect(detector.currentCount == 0)
            time += 1.0
        }
    }

    // MARK: - 9. Interleaved Ordinary Key Resets Count

    @Test("Interleaved regular keyDown or media key immediately resets Command count to 0")
    func ordinaryKeyPressResetsCount() {
        var progressHistory: [Int] = []
        let detector = CommandSequenceDetector(
            targetCount: 6,
            maxInterval: 1.8,
            onProgressChanged: { progressHistory.append($0) }
        )

        for i in 0..<5 {
            _ = simulatePureCommandTap(on: detector, at: Double(i) * 0.2)
        }
        #expect(detector.currentCount == 5)

        // User accidentally hits a regular key before the 6th Command tap
        detector.handleNonCommandKey(timestamp: 1.1)
        #expect(detector.currentCount == 0)
        #expect(progressHistory.last == 0)

        // Must tap a full 6 times again to unlock
        let sixthAttempt = simulatePureCommandTap(on: detector, at: 1.2)
        #expect(sixthAttempt == false)
        #expect(detector.currentCount == 1)
    }

    // MARK: - 10. Holding Left Command While Pressing Right Command

    @Test("Holding Left Command and pressing Right Command without releasing does not increment count")
    func holdingLeftCommandAndPressingRightCommandIsIgnored() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)

        // Press Left Command down (and keep holding it)
        _ = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.leftCommandKeyCode,
            flags: .maskCommand,
            timestamp: 10.0
        )
        #expect(detector.currentCount == 1)
        #expect(detector.isCommandPressed == true)

        // While Left Command is still held, press Right Command
        let unlocked = detector.handleFlagsChanged(
            keyCode: CommandSequenceDetector.rightCommandKeyCode,
            flags: .maskCommand,
            timestamp: 10.2
        )
        #expect(unlocked == false)
        #expect(detector.currentCount == 1)
    }

    // MARK: - 11. Safety Fuse 2 Redundant Monitor Deduplication & Fallback

    @Test("Redundant NSEvent monitor deduplicates events handled by CGEventTap and takes over if tap misses")
    func redundantMonitorDeduplicationAndFallback() {
        let detector = CommandSequenceDetector(
            targetCount: 6,
            maxInterval: 1.8,
            deduplicationWindow: 0.045
        )

        // Primary eventTap processes tap #1 at t = 1.000
        _ = detector.handleFlagsChanged(
            keyCode: 55,
            flags: .maskCommand,
            timestamp: 1.000,
            source: .eventTap
        )
        // Redundant monitor sees the same event 5ms later at t = 1.005 -> must be deduplicated!
        _ = detector.handleFlagsChanged(
            keyCode: 55,
            flags: .maskCommand,
            timestamp: 1.005,
            source: .redundantMonitor
        )
        _ = detector.handleFlagsChanged(
            keyCode: 55,
            flags: [],
            timestamp: 1.030,
            source: .eventTap
        )
        #expect(detector.currentCount == 1)

        // Now simulate 5 more taps arriving ONLY via .redundantMonitor (e.g. if eventTap didn't catch them)
        for i in 1..<6 {
            let t = 1.0 + Double(i) * 0.25
            let unlocked = simulatePureCommandTap(
                on: detector,
                keyCode: 55,
                at: t,
                source: .redundantMonitor
            )
            #expect(unlocked == (i == 5))
        }
        #expect(detector.currentCount == 6)
    }

    // MARK: - 12. Concurrency & NSLock Thread Safety

    @Test("CommandSequenceDetector is thread-safe under high contention across 64 concurrent operations")
    func concurrentAccessSafety() {
        let detector = CommandSequenceDetector(targetCount: 6, maxInterval: 1.8)

        DispatchQueue.concurrentPerform(iterations: 64) { index in
            let timestamp = Double(index) * 0.05
            if index.isMultiple(of: 7) {
                detector.handleNonCommandKey(timestamp: timestamp)
            } else if index.isMultiple(of: 11) {
                _ = detector.expireIfNeeded(now: timestamp)
            } else {
                _ = detector.handleFlagsChanged(
                    keyCode: index.isMultiple(of: 2) ? 55 : 54,
                    flags: index.isMultiple(of: 3) ? .maskCommand : [],
                    timestamp: timestamp,
                    source: index.isMultiple(of: 4) ? .redundantMonitor : .eventTap
                )
            }
            _ = detector.currentCount
            _ = detector.maxInterval
        }

        detector.reset()
        #expect(detector.currentCount == 0)
        #expect(detector.isCommandPressed == false)
    }

}
