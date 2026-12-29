import AppKit
import Combine
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Screenshot Editor Window Controller

public final class ScreenshotEditorWindowController: NSObject, NSWindowDelegate, ObservableObject {
    public static let shared = ScreenshotEditorWindowController()

    public private(set) var window: NSWindow?
    @Published public private(set) var captureResult: ScreenshotCaptureResult?
    @Published public private(set) var editorModel = ScreenshotEditorModel()

    private let featureToggles: FeatureToggles
    private var keyEventMonitor: Any?

    public init(featureToggles: FeatureToggles = .shared) {
        self.featureToggles = featureToggles
        super.init()
    }

    deinit {
        removeKeyMonitor()
    }

    public func openEditor(
        with result: ScreenshotCaptureResult,
        initialTool: ScreenshotAnnotationTool = .rectangle
    ) {
        self.captureResult = result
        let resolvedBackdrop: ScreenshotBackdropStyle = {
            if featureToggles.screenshotDefaultBackdrop != .none {
                return featureToggles.screenshotDefaultBackdrop
            }
            return featureToggles.screenshotIncludeBackdropByDefault ? .oceanGlass : .none
        }()
        let model = ScreenshotEditorModel(
            initialTool: initialTool,
            initialColor: .emeraldGreen,
            initialStrokePreset: .regular,
            initialBackdrop: resolvedBackdrop
        )
        self.editorModel = model

        let rootView = ScreenshotEditorView(
            captureResult: result,
            model: model,
            onCopyAndClose: { [weak self] compositeImage, pointSize in
                self?.recordExportedTools()
                ScreenshotRenderer.copyToPasteboard(compositeImage, pointSize: pointSize)
                self?.closeEditor()
            },
            onSaveToDesktop: { [weak self, weak model] compositeImage in
                do {
                    let savedURL = try ScreenshotRenderer.saveToDisk(compositeImage)
                    self?.recordExportedTools()
                    model?.statusBannerMessage = "✓ 已保存至桌面：\(savedURL.lastPathComponent)"
                } catch {
                    model?.statusBannerMessage = "保存失败：\(error.localizedDescription)"
                }
            },
            onPinToDesktop: { [weak self] compositeImage, pointSize in
                self?.recordExportedTools()
                let pinnedResult = ScreenshotCaptureResult(
                    cgImage: compositeImage,
                    pointSize: pointSize,
                    scaleFactor: max(1.0, CGFloat(compositeImage.width) / max(1.0, pointSize.width)),
                    sourceMode: result.sourceMode
                )
                _ = ScreenshotPinController.shared.pinImage(pinnedResult)
                self?.closeEditor()
            }
        )

        let targetWindow = ensureWindow(with: rootView)
        positionEditorWindow(targetWindow, for: result.pointSize)

        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        targetWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installKeyMonitor()
    }

    public func closeEditor() {
        removeKeyMonitor()
        window?.close()
    }

    private func recordExportedTools() {
        featureToggles.recordScreenshotExportedWithTools(editorModel.items.map(\.tool))
    }

    public func renderCurrentComposite() -> (cgImage: CGImage, pointSize: CGSize)? {
        guard let result = captureResult else { return nil }
        return ScreenshotRenderer.renderComposite(for: result, items: editorModel.items, backdrop: editorModel.backdropStyle)
    }

    // MARK: - Window Creation & Sizing

    private func ensureWindow(with rootView: ScreenshotEditorView) -> NSWindow {
        if let existing = window {
            let hosting = NSHostingController(rootView: rootView)
            hosting.sizingOptions = []
            existing.contentViewController = hosting
            return existing
        }

        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []

        let newWindow = NSWindow(contentViewController: hosting)
        newWindow.title = "almost 截图标注工作台"
        newWindow.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        newWindow.titlebarAppearsTransparent = true
        newWindow.toolbarStyle = .unified
        newWindow.minSize = NSSize(width: 820, height: 560)
        newWindow.contentMinSize = NSSize(width: 820, height: 560)
        newWindow.isReleasedWhenClosed = false
        newWindow.isRestorable = false
        newWindow.hidesOnDeactivate = false
        newWindow.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        newWindow.delegate = self

        self.window = newWindow
        return newWindow
    }

    private func positionEditorWindow(_ targetWindow: NSWindow, for imagePointSize: CGSize) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let desiredW = min(max(900, imagePointSize.width + 160), visible.width * 0.88)
        let desiredH = min(max(620, imagePointSize.height + 240), visible.height * 0.88)
        let originX = (visible.midX - desiredW * 0.5).rounded()
        let originY = (visible.midY - desiredH * 0.5).rounded()

        targetWindow.setFrame(
            CGRect(x: originX, y: originY, width: desiredW.rounded(), height: desiredH.rounded()),
            display: true
        )
    }

    // MARK: - Local Keyboard Shortcuts (1~9/0, ⌘Z, ⌘⇧Z, Delete, ⌘S, ⌘C, Return, ESC)

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let editorWindow = self.window,
                  editorWindow.isKeyWindow
            else {
                return event
            }
            if self.handleEditorKeyDown(event) {
                return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyEventMonitor {
            NSEvent.removeMonitor(keyEventMonitor)
            self.keyEventMonitor = nil
        }
    }

    private func handleEditorKeyDown(_ event: NSEvent) -> Bool {
        // When typing inside the text annotation popover, let the TextField handle typing
        if editorModel.pendingTextAnchor != nil {
            if event.keyCode == 53 { // ESC cancels text entry
                editorModel.pendingTextAnchor = nil
                editorModel.pendingTextDraft = ""
                return true
            }
            return false
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers ?? ""

        if flags.contains(.command) {
            if chars.lowercased() == "z" {
                if flags.contains(.shift) {
                    editorModel.redo()
                } else {
                    editorModel.undo()
                }
                return true
            }
            if chars.lowercased() == "s" {
                if let rendered = renderCurrentComposite() {
                    if let savedURL = try? ScreenshotRenderer.saveToDisk(rendered.cgImage) {
                        recordExportedTools()
                        editorModel.statusBannerMessage = "✓ 已保存至桌面：\(savedURL.lastPathComponent)"
                    }
                }
                return true
            }
            if chars.lowercased() == "c" {
                if let rendered = renderCurrentComposite() {
                    recordExportedTools()
                    ScreenshotRenderer.copyToPasteboard(rendered.cgImage, pointSize: rendered.pointSize)
                    closeEditor()
                }
                return true
            }
            return false
        }

        if flags.isEmpty, editorModel.selectTool(forDigitKey: chars) {
            return true
        }

        // Delete / Backspace removes selected annotation item
        if event.keyCode == 51 || event.keyCode == 117 {
            if editorModel.deleteSelectedItem() {
                return true
            }
        }

        // Return / Enter copies composite image and closes editor
        if event.keyCode == 36 || event.keyCode == 76 {
            if let rendered = renderCurrentComposite() {
                recordExportedTools()
                ScreenshotRenderer.copyToPasteboard(rendered.cgImage, pointSize: rendered.pointSize)
                closeEditor()
                return true
            }
        }

        // Escape deselects item or closes editor
        if event.keyCode == 53 {
            if editorModel.selectedItemID != nil {
                editorModel.selectedItemID = nil
            } else {
                closeEditor()
            }
            return true
        }

        return false
    }

    // MARK: - NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
        // Release the full-resolution Retina CGImage, SwiftUI canvas hosting hierarchy, and NSWindow
        // immediately on close so closed screenshots never linger in RSS or leave stale 500x500 frames.
        // Reopening constructs a pristine fresh NSWindow cleanly on the active Space.
        captureResult = nil
        editorModel = ScreenshotEditorModel()
        if let closedWindow = window {
            closedWindow.delegate = nil
            closedWindow.contentViewController = nil
            self.window = nil
        }
        DispatchQueue.main.async {
            let settingsVisible = SettingsWindowController.shared.window?.isVisible == true
            if !settingsVisible && NSApp.activationPolicy() != .accessory {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
