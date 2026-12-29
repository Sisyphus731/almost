import AppKit
import CoreGraphics
import Foundation

/// Thread-safe state machine that detects 6 consecutive pure `⌘ Command` key presses
/// within a configurable inter-press interval (default 1.8 seconds) to unlock Clean Mode.
///
/// Design invariants:
/// - Protected by an internal `NSLock` so both the `CGEventTap` callback and redundant
///   `NSEvent` monitors can safely feed events concurrently.
/// - Accepts both Left Command (`55`) and Right Command (`54`).
/// - Rejects and resets on any chord modifier (`Shift`, `Option`, `Control`), any other
///   modifier key (`Caps Lock`, `Fn`), or any regular/media key press.
/// - Deduplicates redundant monitor events that arrive within `deduplicationWindow` of a
///   primary event tap event.
public final class CommandSequenceDetector: @unchecked Sendable {
    public enum EventSource: Sendable {
        case eventTap
        case redundantMonitor
    }

    public static let leftCommandKeyCode: UInt16 = 55
    public static let rightCommandKeyCode: UInt16 = 54
    public static let functionGlobeKeyCode: UInt16 = 63
    public static let commandKeyCodes: Set<UInt16> = [leftCommandKeyCode, rightCommandKeyCode]

    public static let forbiddenModifierFlags: CGEventFlags = [
        .maskShift,
        .maskControl,
        .maskAlternate,
        .maskSecondaryFn
    ]

    private let lock = NSLock()

    private var _targetCount: Int
    private var _maxInterval: TimeInterval
    private var _currentCount: Int = 0
    private var _isCommandPressed: Bool = false
    private var _activeCommandKeyCode: UInt16?
    private var _firstCommandPressTime: TimeInterval?
    private var _lastCommandPressTime: TimeInterval?
    private var _lastEventTapTime: TimeInterval = -.greatestFiniteMagnitude
    private let deduplicationWindow: TimeInterval

    private var _onProgressChanged: ((Int) -> Void)?
    private var _onUnlock: (() -> Void)?
    private var _onUnlockWithDuration: ((TimeInterval) -> Void)?

    public init(
        targetCount: Int = FeatureToggles.Defaults.cleanModeUnlockTapCount,
        maxInterval: TimeInterval = FeatureToggles.Defaults.cleanModeUnlockTimeWindow,
        deduplicationWindow: TimeInterval = 0.045,
        onProgressChanged: ((Int) -> Void)? = nil,
        onUnlock: (() -> Void)? = nil
    ) {
        self._targetCount = max(1, targetCount)
        self._maxInterval = max(0.2, maxInterval)
        self.deduplicationWindow = max(0.0, deduplicationWindow)
        self._onProgressChanged = onProgressChanged
        self._onUnlock = onUnlock
    }

    // MARK: - Thread-Safe Accessors

    public var targetCount: Int { lock.withLock { _targetCount } }

    public var maxInterval: TimeInterval {
        get { lock.withLock { _maxInterval } }
        set { lock.withLock { _maxInterval = max(0.2, newValue) } }
    }

    public var currentCount: Int { lock.withLock { _currentCount } }
    public var isCommandPressed: Bool { lock.withLock { _isCommandPressed } }

    public var onProgressChanged: ((Int) -> Void)? {
        get { lock.withLock { _onProgressChanged } }
        set { lock.withLock { _onProgressChanged = newValue } }
    }

    public var onUnlock: (() -> Void)? {
        get { lock.withLock { _onUnlock } }
        set { lock.withLock { _onUnlock = newValue } }
    }

    public var onUnlockWithDuration: ((TimeInterval) -> Void)? {
        get { lock.withLock { _onUnlockWithDuration } }
        set { lock.withLock { _onUnlockWithDuration = newValue } }
    }

    // MARK: - Event Handling

    @discardableResult
    public func handleFlagsChanged(
        keyCode: UInt16,
        flags: CGEventFlags,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        source: EventSource = .eventTap
    ) -> Bool {
        var progressToNotify: Int?
        var shouldTriggerUnlock = false
        var unlockElapsedDuration: TimeInterval?
        var progressCallback: ((Int) -> Void)?
        var unlockCallback: (() -> Void)?
        var unlockDurationCallback: ((TimeInterval) -> Void)?

        lock.lock()

        // Deduplicate fallback NSEvent monitor if primary CGEventTap just handled an event.
        if source == .redundantMonitor {
            if abs(timestamp - _lastEventTapTime) <= deduplicationWindow {
                lock.unlock()
                return false
            }
        } else {
            _lastEventTapTime = timestamp
        }

        let hasForbiddenModifiers = !flags.intersection(Self.forbiddenModifierFlags).isEmpty
        let isCommandKey = Self.commandKeyCodes.contains(keyCode)
        let hasCommandFlag = flags.contains(.maskCommand)

        if hasForbiddenModifiers || !isCommandKey {
            let previousCount = _currentCount
            _currentCount = 0
            _isCommandPressed = false
            _activeCommandKeyCode = nil
            _firstCommandPressTime = nil
            _lastCommandPressTime = nil
            if previousCount != 0 {
                progressToNotify = 0
                progressCallback = _onProgressChanged
            }
            lock.unlock()
            if let progressToNotify {
                progressCallback?(progressToNotify)
            }
            return false
        }

        if hasCommandFlag {
            // If another Command key is already held down (e.g. holding Left Command and pressing Right Command),
            // ignore the chord press edge.
            if _isCommandPressed, let activeKey = _activeCommandKeyCode, activeKey != keyCode {
                lock.unlock()
                return false
            }

            // If already held down with the same key at the exact same timestamp (duplicate delivery), ignore.
            if _isCommandPressed, let lastTime = _lastCommandPressTime, abs(timestamp - lastTime) <= deduplicationWindow {
                lock.unlock()
                return false
            }

            _isCommandPressed = true
            _activeCommandKeyCode = keyCode

            if _currentCount >= _targetCount {
                _currentCount = 0
            }

            if let lastTime = _lastCommandPressTime,
               timestamp >= lastTime,
               (timestamp - lastTime) <= _maxInterval {
                _currentCount += 1
            } else {
                _currentCount = 1
                _firstCommandPressTime = timestamp
            }
            if _currentCount == 1 {
                _firstCommandPressTime = timestamp
            }

            _lastCommandPressTime = timestamp
            progressToNotify = _currentCount
            progressCallback = _onProgressChanged

            if _currentCount >= _targetCount {
                shouldTriggerUnlock = true
                if let firstTime = _firstCommandPressTime, timestamp >= firstTime {
                    unlockElapsedDuration = timestamp - firstTime
                }
                unlockCallback = _onUnlock
                unlockDurationCallback = _onUnlockWithDuration
            }
        } else {
            _isCommandPressed = false
            _activeCommandKeyCode = nil
        }

        lock.unlock()

        if let progressToNotify {
            progressCallback?(progressToNotify)
        }
        if shouldTriggerUnlock {
            if let unlockElapsedDuration {
                unlockDurationCallback?(unlockElapsedDuration)
            }
            unlockCallback?()
        }
        return shouldTriggerUnlock
    }

    public func handleNonCommandKey(
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        source: EventSource = .eventTap
    ) {
        var progressCallback: ((Int) -> Void)?
        var shouldNotifyReset = false

        lock.lock()
        if source == .redundantMonitor {
            if abs(timestamp - _lastEventTapTime) <= deduplicationWindow {
                lock.unlock()
                return
            }
        } else {
            _lastEventTapTime = timestamp
        }

        let previousCount = _currentCount
        _currentCount = 0
        _isCommandPressed = false
        _activeCommandKeyCode = nil
        _lastCommandPressTime = nil
        if previousCount != 0 {
            shouldNotifyReset = true
            progressCallback = _onProgressChanged
        }
        lock.unlock()

        if shouldNotifyReset {
            progressCallback?(0)
        }
    }

    @discardableResult
    public func handle(
        cgEvent: CGEvent,
        type: CGEventType,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        source: EventSource = .eventTap
    ) -> Bool {
        switch type {
        case .flagsChanged:
            let keyCode = UInt16(truncatingIfNeeded: cgEvent.getIntegerValueField(.keyboardEventKeycode))
            return handleFlagsChanged(
                keyCode: keyCode,
                flags: cgEvent.flags,
                timestamp: timestamp,
                source: source
            )
        case .keyDown:
            handleNonCommandKey(timestamp: timestamp, source: source)
            return false
        default:
            if type.rawValue == InputEventBlocker.systemDefinedEventTypeRawValue {
                handleNonCommandKey(timestamp: timestamp, source: source)
            }
            return false
        }
    }

    @discardableResult
    public func handle(
        nsEvent: NSEvent,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime,
        source: EventSource = .redundantMonitor
    ) -> Bool {
        switch nsEvent.type {
        case .flagsChanged:
            let cgFlags = Self.cgEventFlags(from: nsEvent.modifierFlags)
            return handleFlagsChanged(
                keyCode: nsEvent.keyCode,
                flags: cgFlags,
                timestamp: timestamp,
                source: source
            )
        case .keyDown, .systemDefined:
            handleNonCommandKey(timestamp: timestamp, source: source)
            return false
        default:
            return false
        }
    }

    @discardableResult
    public func expireIfNeeded(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        var progressCallback: ((Int) -> Void)?

        lock.lock()
        guard _currentCount > 0,
              _currentCount < _targetCount,
              let lastTime = _lastCommandPressTime,
              (now - lastTime) > _maxInterval else {
            lock.unlock()
            return false
        }

        _currentCount = 0
        _isCommandPressed = false
        _activeCommandKeyCode = nil
        _lastCommandPressTime = nil
        progressCallback = _onProgressChanged
        lock.unlock()

        progressCallback?(0)
        return true
    }

    public func reset(notify: Bool = false) {
        var progressCallback: ((Int) -> Void)?

        lock.lock()
        let wasNonZero = (_currentCount != 0)
        _currentCount = 0
        _isCommandPressed = false
        _activeCommandKeyCode = nil
        _firstCommandPressTime = nil
        _lastCommandPressTime = nil
        _lastEventTapTime = -.greatestFiniteMagnitude
        if notify && wasNonZero {
            progressCallback = _onProgressChanged
        }
        lock.unlock()

        progressCallback?(0)
    }

    private static let modifierFlagMap: [(NSEvent.ModifierFlags, CGEventFlags)] = [
        (.command, .maskCommand),
        (.shift, .maskShift),
        (.control, .maskControl),
        (.option, .maskAlternate),
        (.capsLock, .maskAlphaShift),
        (.function, .maskSecondaryFn)
    ]

    public static func cgEventFlags(from modifierFlags: NSEvent.ModifierFlags) -> CGEventFlags {
        var flags: CGEventFlags = []
        for (nsFlag, cgFlag) in modifierFlagMap where modifierFlags.contains(nsFlag) {
            flags.insert(cgFlag)
        }
        return flags
    }
}
