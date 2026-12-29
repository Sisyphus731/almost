import AppKit
import CoreGraphics
import SwiftUI

public final class CleanModeOverlayWindow: NSPanel {
    public static var shieldingLevel: NSWindow.Level {
        let shieldRaw = Int(CGShieldingWindowLevel())
        let saverRaw = NSWindow.Level.screenSaver.rawValue
        return NSWindow.Level(rawValue: max(shieldRaw, saverRaw))
    }

    public static let requiredCollectionBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces,
        .fullScreenAuxiliary,
        .stationary,
        .ignoresCycle
    ]

    private weak var controller: CleanModeController?
    private let secureInputField: CleanModeSecureInputField

    public init(frame: NSRect, controller: CleanModeController) {
        self.controller = controller
        self.secureInputField = CleanModeSecureInputField(
            frame: NSRect(x: -12, y: -12, width: 1, height: 1)
        )
        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        self.isFloatingPanel = true
        self.becomesKeyOnlyIfNeeded = false
        self.level = Self.shieldingLevel
        self.collectionBehavior = Self.requiredCollectionBehavior
        self.backgroundColor = .black
        self.isOpaque = true
        self.hasShadow = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.ignoresMouseEvents = false
        self.animationBehavior = .none

        let hostingView = FirstMouseHostingView(
            rootView: CleanModeOverlayView(controller: controller)
        )
        hostingView.frame = NSRect(origin: .zero, size: frame.size)
        hostingView.autoresizingMask = [.width, .height]
        hostingView.addSubview(secureInputField)
        self.contentView = hostingView
        self.makeFirstResponder(hostingView)
    }

    /// Focuses the invisible `NSSecureTextField` inside this overlay so macOS TSM engages authentic
    /// password-field ASCII-only Secure Input, blocking third-party IMEs (e.g. WeType / Sogou) from
    /// activating or switching back while Clean Mode is locked.
    public func engageSecureInputFocus() {
        if let activeEditor = fieldEditor(false, for: secureInputField) as? NSTextView,
           firstResponder === activeEditor {
            if activeEditor.inputContext?.allowedInputSourceLocales != [NSAllRomanInputSourcesLocaleIdentifier] {
                activeEditor.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
            }
            return
        }
        secureInputField.stringValue = ""
        if makeFirstResponder(secureInputField),
           let editor = fieldEditor(false, for: secureInputField) as? NSTextView {
            editor.inputContext?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        }
    }

    /// Explicitly resigns the invisible `NSSecureTextField` before closing so macOS TSM releases
    /// its Secure Input lock cleanly 1:1 before the user's previous input source is restored.
    public func prepareForDismissal() {
        secureInputField.stringValue = ""
        makeFirstResponder(nil)
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }

    private func forwardToDetector(_ event: NSEvent) {
        _ = controller?.commandDetector.handle(
            nsEvent: event,
            timestamp: ProcessInfo.processInfo.systemUptime,
            source: .redundantMonitor
        )
    }

    public override func keyDown(with event: NSEvent) {
        // Swallow silently without calling super to prevent NSBeep() under Secure Event Input.
        controller?.notifyUserActivity()
        forwardToDetector(event)
    }

    public override func keyUp(with event: NSEvent) {
        // Swallow silently without calling super.
    }

    public override func flagsChanged(with event: NSEvent) {
        controller?.notifyUserActivity()
        forwardToDetector(event)
    }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Prevent ⌘Q / ⌘W / ⌘H / ⌘, menu equivalents while Clean Mode owns Secure Event Input focus.
        controller?.notifyUserActivity()
        if event.type == .keyDown {
            forwardToDetector(event)
        }
        return true
    }

    public override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        .unknown
    }
}

private final class CleanModeSecureInputField: NSSecureTextField {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        isBezeled = false
        drawsBackground = false
        backgroundColor = .clear
        textColor = .clear
        focusRingType = .none
        isEditable = true
        isSelectable = false
        alphaValue = 0.001
        usesSingleLineMode = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override var acceptsFirstResponder: Bool { true }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override var acceptsFirstResponder: Bool {
        true
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
