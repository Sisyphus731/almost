import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// System-level input interceptor for Clean Mode using `CGEvent.tapCreate` with redundant
/// `NSEvent` monitors (Safety Fuse 2) and automatic re-enable / fail-safe exit (Safety Fuse 1).
public final class InputEventBlocker {
    // MARK: - System & Gesture Raw Event Types

    /// `NSEvent.EventType.systemDefined` (media keys, brightness, volume, power key).
    public static let systemDefinedEventTypeRawValue: UInt32 = 14
    /// `NSEvent.EventType.gesture` (trackpad multi-touch container event).
    public static let gestureEventTypeRawValue: UInt32 = 29
    /// `NSEvent.EventType.magnify` (pinch-to-zoom gesture).
    public static let magnifyEventTypeRawValue: UInt32 = 30
    /// `NSEvent.EventType.swipe` (three/four-finger swipe gesture).
    public static let swipeEventTypeRawValue: UInt32 = 31
    /// `NSEvent.EventType.rotate` (two-finger rotate gesture).
    public static let rotateEventTypeRawValue: UInt32 = 32
    /// `NSEvent.EventType.smartMagnify` (two-finger double-tap zoom).
    public static let smartMagnifyEventTypeRawValue: UInt32 = 33

    public static let systemDefinedEventType = CGEventType(rawValue: systemDefinedEventTypeRawValue)!
    public static let gestureEventType = CGEventType(rawValue: gestureEventTypeRawValue)!
    public static let magnifyEventType = CGEventType(rawValue: magnifyEventTypeRawValue)!
    public static let swipeEventType = CGEventType(rawValue: swipeEventTypeRawValue)!
    public static let rotateEventType = CGEventType(rawValue: rotateEventTypeRawValue)!
    public static let smartMagnifyEventType = CGEventType(rawValue: smartMagnifyEventTypeRawValue)!

    public static let interceptedEventTypes: [CGEventType] = [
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
        systemDefinedEventType,
        gestureEventType,
        magnifyEventType,
        swipeEventType,
        rotateEventType,
        smartMagnifyEventType
    ]

    /// Additional hardware gesture, Force Touch, tablet, and Touch Bar raw `CGEventType` values
    /// intercepted alongside `interceptedEventTypes` (explicitly excluding `13` `AppKitDefined`
    /// so app activation, key-window transitions, and screen hotplug notifications are never disrupted).
    private static let supplementalHardwareEventRawValues: [UInt32] = [
        18, // NSEventTypeRotate
        19, // NSEventTypeBeginGesture
        20, // NSEventTypeEndGesture
        23, // kCGEventTabletPointer
        24, // kCGEventTabletProximity
        34, // NSEventTypePressure (Force Touch)
        37, // NSEventTypeDirectTouch (Touch Bar)
        38  // NSEventTypeChangeMode
    ]

    public static let interceptedEventMask: CGEventMask = interceptedEventTypes.reduce(CGEventMask(0)) { mask, type in
        mask | (CGEventMask(1) << UInt64(type.rawValue))
    }

    /// Complete hardware input `CGEventMask` installed on the live `CGEventTap` (covering keyboard, modifiers,
    /// Globe/Fn, media/systemDefined, mouse, scroll, tablet, Force Touch, Touch Bar, and trackpad gestures,
    /// while preserving AppKit activation/window lifecycle events such as `AppKitDefined = 13`).
    public static let allHardwareEventsMask: CGEventMask = supplementalHardwareEventRawValues.reduce(interceptedEventMask) { mask, raw in
        mask | (CGEventMask(1) << UInt64(raw))
    }

    public static func isEventTypeIntercepted(_ type: CGEventType) -> Bool {
        let raw = UInt64(type.rawValue)
        guard raw < 64 else { return false }
        let bit = CGEventMask(1) << raw
        return (allHardwareEventsMask & bit) != 0
    }

    // MARK: - Instance Properties

    public let commandDetector: CommandSequenceDetector
    public private(set) var mouseReleaseGate = CleanModeMouseReleaseGate()
    public private(set) var isRunning: Bool = false
    /// Whether macOS Secure Event Input (`EnableSecureEventInput`) is currently held by this blocker.
    /// When `true`, `IsSecureEventInputEnabled()` is `true` system-wide, silencing `IOHIDManager` Globe/Fn hooks
    /// (such as `Typeless.app`'s `PhysicalFnMonitor`) as well as background processes' keyboard monitors.
    public private(set) var isSecureInputEnabled: Bool = false
    public private(set) var isSymbolicHotKeysSuppressed: Bool = false

    /// Invoked on the main thread if the event tap cannot be re-enabled or becomes invalid (Safety Fuse 1).
    public var onTapAbnormalFailure: (() -> Void)?

    public var onUserActivity: (() -> Void)?

    private var eventTap: CFMachPort?
    private var activeTapLocation: CGEventTapLocation?
    private var runLoopSource: CFRunLoopSource?
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    private var symbolicHotKeyModeToken: UnsafeMutableRawPointer?

    // High-frequency (10ms) HID head-priority guard active ONLY during Clean Mode blackout
    // to beat third-party EventTap priority-watchers (e.g. WeType's 5s exclusive-mode watcher).
    // Torn down immediately in `stop()` for guaranteed 0.0% standby CPU.
    private let headGuardQueue = DispatchQueue(
        label: "com.sisyphus731.almost.cleanmode.headguard",
        qos: .userInteractive
    )
    private let headGuardLock = NSLock()
    private var headGuardTimer: DispatchSourceTimer?
    private var isHeadReclaimInFlight: Bool = false

    public let headGuardInterval: TimeInterval
    private let hidHeadPIDProvider: (() -> pid_t?)?

    public var isHeadGuardActive: Bool {
        headGuardLock.lock()
        defer { headGuardLock.unlock() }
        return headGuardTimer != nil
    }

    public init(
        commandDetector: CommandSequenceDetector,
        headGuardInterval: TimeInterval = 0.010,
        hidHeadPIDProvider: (() -> pid_t?)? = nil
    ) {
        self.commandDetector = commandDetector
        self.headGuardInterval = max(0.005, headGuardInterval)
        self.hidHeadPIDProvider = hidHeadPIDProvider
    }

    deinit {
        stop()
    }

    // MARK: - Lifecycle

    @discardableResult
    public func start(allowInitialLeftMouseUp: Bool = true) -> Bool {
        guard !isRunning else { return true }

        mouseReleaseGate.armForActivation(allowInitialLeftMouseUp: allowInitialLeftMouseUp)

        guard let (tap, location) = createEventTap() else {
            mouseReleaseGate.reset()
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            mouseReleaseGate.reset()
            return false
        }

        self.eventTap = tap
        self.activeTapLocation = location
        self.runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        guard CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) else {
            stop()
            return false
        }

        enableSecureEventInputAndSuppressSymbolicHotKeys()
        installRedundantNSEventMonitors()
        isRunning = true
        if location == .cghidEventTap {
            startHeadPriorityGuard()
        }
        return true
    }

    public func stop() {
        stopHeadPriorityGuard()
        removeRedundantNSEventMonitors()
        restoreSecureEventInputAndSymbolicHotKeys()

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        if let tap = eventTap {
            CFMachPortInvalidate(tap)
        }

        eventTap = nil
        activeTapLocation = nil
        runLoopSource = nil
        mouseReleaseGate.reset()
        isRunning = false
    }

    /// Health check (Safety Fuse 1): verifies that the underlying `CFMachPort` is still valid and enabled,
    /// re-asserts Secure Event Input if needed, and keeps `almost` at the head of the `.cghidEventTap` chain
    /// in case a third-party app (e.g. `Typeless`) periodically recreates its event tap.
    public func verifyTapHealth() -> Bool {
        guard isRunning, let tap = eventTap, CFMachPortIsValid(tap) else {
            return false
        }
        if !CGEvent.tapIsEnabled(tap: tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        guard CFMachPortIsValid(tap), CGEvent.tapIsEnabled(tap: tap) else {
            return false
        }

        if isSecureInputEnabled && !IsSecureEventInputEnabled() {
            // Re-balance if external system reset occurred while Clean Mode is still engaged.
            isSecureInputEnabled = false
            if EnableSecureEventInput() == noErr {
                isSecureInputEnabled = true
            }
        }

        reassertHeadHIDEventTapIfDisplaced()
        return eventTap.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false
    }

    /// Proactively reclaims index 0 of `.cghidEventTap` if another utility (e.g. WeType's
    /// `boostExclusivePriorityIfNeeded` on app activation) jumped ahead right after entering Clean Mode.
    public func reassertHeadEventTapIfNeeded() {
        guard isRunning else { return }
        reassertHeadHIDEventTapIfDisplaced()
    }

    // MARK: - Secure Event Input & Symbolic HotKey Suppression

    private func enableSecureEventInputAndSuppressSymbolicHotKeys() {
        let work = {
            if !self.isSecureInputEnabled {
                if EnableSecureEventInput() == noErr {
                    self.isSecureInputEnabled = true
                }
            }
            if !self.isSymbolicHotKeysSuppressed {
                self.symbolicHotKeyModeToken = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
                self.isSymbolicHotKeysSuppressed = true
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    private func restoreSecureEventInputAndSymbolicHotKeys() {
        let work = {
            if self.isSymbolicHotKeysSuppressed {
                PopSymbolicHotKeyMode(self.symbolicHotKeyModeToken)
                self.symbolicHotKeyModeToken = nil
                self.isSymbolicHotKeysSuppressed = false
            }
            if self.isSecureInputEnabled {
                _ = DisableSecureEventInput()
                self.isSecureInputEnabled = false
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.sync(execute: work)
        }
    }

    // MARK: - Private Event Tap Setup

    private func createEventTap(forceHIDOnly: Bool = false) -> (CFMachPort, CGEventTapLocation)? {
        let mask = Self.allHardwareEventsMask
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let blocker = Unmanaged<InputEventBlocker>.fromOpaque(userInfo).takeUnretainedValue()
            return blocker.handleTapEvent(type: type, event: event)
        }

        if let hidTap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        ) {
            return (hidTap, .cghidEventTap)
        }

        guard !forceHIDOnly else { return nil }

        if let sessionTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: userInfo
        ) {
            return (sessionTap, .cgSessionEventTap)
        }

        return nil
    }

    public func isDisplacedFromHIDHead(currentPID: pid_t = ProcessInfo.processInfo.processIdentifier) -> Bool {
        let headPID: pid_t?
        if let hidHeadPIDProvider {
            headPID = hidHeadPIDProvider()
        } else {
            headPID = Self.systemFirstEnabledHIDTapPID()
        }
        guard let headPID else { return false }
        return headPID != currentPID
    }

    private static func systemFirstEnabledHIDTapPID() -> pid_t? {
        var tapCount: UInt32 = 0
        guard CGGetEventTapList(0, nil, &tapCount) == .success, tapCount > 1 else { return nil }
        var infos = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(tapCount))
        guard CGGetEventTapList(tapCount, &infos, &tapCount) == .success else { return nil }
        return infos.prefix(Int(tapCount)).first(where: {
            $0.enabled && $0.tapPoint == .cghidEventTap
        })?.tappingProcess
    }

    private func startHeadPriorityGuard() {
        stopHeadPriorityGuard()
        let timer = DispatchSource.makeTimerSource(queue: headGuardQueue)
        let intervalMs = max(5, Int((headGuardInterval * 1000.0).rounded()))
        timer.schedule(
            deadline: .now() + .milliseconds(intervalMs),
            repeating: .milliseconds(intervalMs),
            leeway: .milliseconds(2)
        )
        timer.setEventHandler { [weak self] in
            self?.pollHeadPriorityFromGuardQueue()
        }
        headGuardLock.lock()
        headGuardTimer = timer
        isHeadReclaimInFlight = false
        headGuardLock.unlock()
        timer.resume()
    }

    private func stopHeadPriorityGuard() {
        headGuardLock.lock()
        let timer = headGuardTimer
        headGuardTimer = nil
        isHeadReclaimInFlight = false
        headGuardLock.unlock()
        timer?.cancel()
    }

    private func pollHeadPriorityFromGuardQueue() {
        guard isDisplacedFromHIDHead() else { return }

        headGuardLock.lock()
        if isHeadReclaimInFlight {
            headGuardLock.unlock()
            return
        }
        isHeadReclaimInFlight = true
        headGuardLock.unlock()

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer {
                self.headGuardLock.lock()
                self.isHeadReclaimInFlight = false
                self.headGuardLock.unlock()
            }
            guard self.isRunning else { return }
            self.reassertHeadHIDEventTapIfDisplaced()
        }
    }

    /// Ensures `almost` remains the very first active `.cghidEventTap` in WindowServer's tap list
    /// even if another background utility (e.g. WeType's 5s Exclusive Mode watcher) recreates a
    /// `.headInsertEventTap` while Clean Mode is active.
    private func reassertHeadHIDEventTapIfDisplaced() {
        guard activeTapLocation == .cghidEventTap else { return }
        guard isDisplacedFromHIDHead() else { return }

        // Another process jumped ahead at .cghidEventTap: hot-swap a fresh .headInsertEventTap before tearing down old tap.
        guard let (newTap, newLocation) = createEventTap(forceHIDOnly: true),
              let newSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0) else {
            return
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)

        guard CFMachPortIsValid(newTap), CGEvent.tapIsEnabled(tap: newTap) else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), newSource, .commonModes)
            CFMachPortInvalidate(newTap)
            return
        }

        let oldTap = self.eventTap
        let oldSource = self.runLoopSource
        self.eventTap = newTap
        self.activeTapLocation = newLocation
        self.runLoopSource = newSource

        if let oldTap {
            CGEvent.tapEnable(tap: oldTap, enable: false)
        }
        if let oldSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), oldSource, .commonModes)
        }
        if let oldTap {
            CFMachPortInvalidate(oldTap)
        }
    }

    private func handleTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Safety Fuse 1: Handle tapDisabledByTimeout or tapDisabledByUserInput immediately.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            mouseReleaseGate.invalidateTrackedPresses()
            if let tap = eventTap, CFMachPortIsValid(tap), AXIsProcessTrusted() {
                CGEvent.tapEnable(tap: tap, enable: true)
                if CGEvent.tapIsEnabled(tap: tap) {
                    return nil
                }
            }
            // If re-enabling failed or permission was revoked, immediately abort Clean Mode
            // so the user is never left with a zombie tap or unresponsive black screen!
            let failureHandler = onTapAbnormalFailure
            DispatchQueue.main.async {
                failureHandler?()
            }
            return Unmanaged.passUnretained(event)
        }

        if mouseReleaseGate.shouldPassThrough(type: type) {
            return Unmanaged.passUnretained(event)
        }

        if type == .keyDown
            || type == .flagsChanged
            || type == .leftMouseDown
            || type == .rightMouseDown
            || type == Self.systemDefinedEventType {
            let activityHandler = onUserActivity
            DispatchQueue.main.async {
                activityHandler?()
            }
        }

        // Zero-latency displacement defense: if a third-party app (e.g. WeType) jumped ahead right
        // before a modifier event arrived, immediately reclaim index 0 without waiting for the next tick.
        if type == .flagsChanged && activeTapLocation == .cghidEventTap && isDisplacedFromHIDHead() {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isRunning else { return }
                self.reassertHeadHIDEventTapIfDisplaced()
            }
        }

        if type == .flagsChanged || type == .keyDown || type == Self.systemDefinedEventType {
            _ = commandDetector.handle(
                cgEvent: event,
                type: type,
                timestamp: ProcessInfo.processInfo.systemUptime,
                source: .eventTap
            )
        }

        return nil
    }

    // MARK: - Safety Fuse 2: Redundant NSEvent Monitors

    private func installRedundantNSEventMonitors() {
        removeRedundantNSEventMonitors()

        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.flagsChanged, .keyDown, .keyUp, .systemDefined]
        ) { [weak self] event in
            guard let self, self.isRunning else { return event }
            if event.type != .keyUp {
                self.onUserActivity?()
                _ = self.commandDetector.handle(
                    nsEvent: event,
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    source: .redundantMonitor
                )
            }
            return nil
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.flagsChanged, .keyDown, .systemDefined]
        ) { [weak self] event in
            guard let self, self.isRunning else { return }
            self.onUserActivity?()
            _ = self.commandDetector.handle(
                nsEvent: event,
                timestamp: ProcessInfo.processInfo.systemUptime,
                source: .redundantMonitor
            )
        }
    }

    private func removeRedundantNSEventMonitors() {
        if let localEventMonitor {
            NSEvent.removeMonitor(localEventMonitor)
            self.localEventMonitor = nil
        }
        if let globalEventMonitor {
            NSEvent.removeMonitor(globalEventMonitor)
            self.globalEventMonitor = nil
        }
    }
}
