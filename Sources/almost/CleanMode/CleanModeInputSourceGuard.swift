import Carbon.HIToolbox
import Foundation

/// Manages temporary switching from a third-party IME (such as WeType / 微信输入法) to macOS's
/// built-in ASCII-capable keyboard layout (`ABC`) while Clean Mode is active, and guarantees
/// 1:1 restoration of the user's original input source across every exit path (normal 6x Command
/// unlock, watchdog fuse, session switch, system sleep, toggle off, or app termination).
public final class CleanModeInputSourceGuard {
    private let lock = NSLock()
    private let currentInputSourceIDProvider: () -> String?
    private let asciiInputSourceIDProvider: () -> String?
    private let selectInputSourceByID: (String) -> Bool

    private var savedPreviousInputSourceID: String?
    private var activeASCIIInputSourceID: String?
    private var didSwitchToASCII: Bool = false

    public var previousInputSourceID: String? {
        lock.lock()
        defer { lock.unlock() }
        return savedPreviousInputSourceID
    }

    public var isSwitchedToASCII: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didSwitchToASCII
    }

    public init(
        currentInputSourceIDProvider: (() -> String?)? = nil,
        asciiInputSourceIDProvider: (() -> String?)? = nil,
        selectInputSourceByID: ((String) -> Bool)? = nil
    ) {
        self.currentInputSourceIDProvider = currentInputSourceIDProvider ?? Self.systemCurrentInputSourceID
        self.asciiInputSourceIDProvider = asciiInputSourceIDProvider ?? Self.systemASCIICapableInputSourceID
        self.selectInputSourceByID = selectInputSourceByID ?? Self.systemSelectInputSource(byID:)
    }

    public static func noOp() -> CleanModeInputSourceGuard {
        CleanModeInputSourceGuard(
            currentInputSourceIDProvider: { nil },
            asciiInputSourceIDProvider: { nil },
            selectInputSourceByID: { _ in false }
        )
    }

    @discardableResult
    public func engageAndSwitchToASCII() -> Bool {
        lock.lock()
        if didSwitchToASCII {
            let asciiID = activeASCIIInputSourceID
            lock.unlock()
            if let asciiID {
                _ = Self.runOnMainThread { self.selectInputSourceByID(asciiID) }
            }
            return true
        }
        lock.unlock()

        return Self.runOnMainThread {
            guard let currentID = self.currentInputSourceIDProvider(),
                  let asciiID = self.asciiInputSourceIDProvider(),
                  !currentID.isEmpty,
                  !asciiID.isEmpty else {
                return false
            }

            guard currentID != asciiID else {
                self.lock.lock()
                self.savedPreviousInputSourceID = nil
                self.activeASCIIInputSourceID = asciiID
                self.didSwitchToASCII = false
                self.lock.unlock()
                return false
            }

            let switched = self.selectInputSourceByID(asciiID)
            if switched {
                self.lock.lock()
                self.savedPreviousInputSourceID = currentID
                self.activeASCIIInputSourceID = asciiID
                self.didSwitchToASCII = true
                self.lock.unlock()
            }
            return switched
        }
    }

    /// Re-asserts the ASCII layout during Clean Mode if an external IME attempted to switch back,
    /// without ever overwriting `savedPreviousInputSourceID`.
    public func enforceASCIIIfNeeded() {
        lock.lock()
        let targetASCII = activeASCIIInputSourceID
        lock.unlock()

        guard let targetASCII, !targetASCII.isEmpty else { return }

        Self.runOnMainThread {
            guard let currentID = self.currentInputSourceIDProvider(),
                  currentID != targetASCII else {
                return
            }
            _ = self.selectInputSourceByID(targetASCII)
        }
    }

    /// Restores the user's original input source 1:1 (if Clean Mode switched it) and resets internal state.
    /// Idempotent and safe to call from any exit path.
    @discardableResult
    public func restoreIfNeeded() -> Bool {
        lock.lock()
        let shouldRestore = didSwitchToASCII
        let previousID = savedPreviousInputSourceID
        didSwitchToASCII = false
        savedPreviousInputSourceID = nil
        activeASCIIInputSourceID = nil
        lock.unlock()

        guard shouldRestore, let previousID, !previousID.isEmpty else {
            return false
        }

        return Self.runOnMainThread {
            self.selectInputSourceByID(previousID)
        }
    }

    // MARK: - Live Carbon TIS Bridge

    private static func runOnMainThread<T>(_ work: () -> T) -> T {
        if Thread.isMainThread {
            return work()
        }
        return DispatchQueue.main.sync(execute: work)
    }

    private static func inputSourceID(of source: TISInputSource) -> String? {
        guard let rawPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
            return nil
        }
        return Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue() as String
    }

    private static func systemCurrentInputSourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return nil
        }
        return inputSourceID(of: source)
    }

    private static func systemASCIICapableInputSourceID() -> String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() else {
            return nil
        }
        return inputSourceID(of: source)
    }

    private static func systemSelectInputSource(byID sourceID: String) -> Bool {
        let filter = [kTISPropertyInputSourceID as String: sourceID] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
              let target = list.first else {
            return false
        }
        return TISSelectInputSource(target) == noErr
    }
}
