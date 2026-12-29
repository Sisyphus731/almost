import AppKit
import CoreGraphics
import Darwin
import Foundation
import SwiftUI
import Testing
@testable import almost
@Suite("Screenshot Models, Geometry, Editor State & Offscreen Renderer Tests")
struct ScreenshotModelRenderTests {

    // MARK: - 1. Enums, 10 Tools Digit Shortcuts (1~9, 0), Colors & FeatureToggles

    @Test("10 annotation tools map 1:1 to digit keys 1...9 and 0, and FeatureToggles persists screenshot preferences")
    func annotationToolsAndFeatureTogglesPersistence() {
        #expect(ScreenshotCaptureMode.allCases.count == 4)
        #expect(ScreenshotAfterCaptureAction.allCases.count == 3)
        #expect(ScreenshotAnnotationTool.allCases.count == 10)
        #expect(ScreenshotBackdropStyle.allCases.count == 5)
        #expect(ScreenshotPaletteColor.allCases.count == 7)
        #expect(ScreenshotStrokeWidthPreset.allCases.count == 3)

        let expectedShortcutMap: [(String, ScreenshotAnnotationTool)] = [
            ("1", .select),
            ("2", .rectangle),
            ("3", .arrow),
            ("4", .ellipse),
            ("5", .line),
            ("6", .freehand),
            ("7", .text),
            ("8", .counter),
            ("9", .mosaic),
            ("0", .spotlight)
        ]

        for (digit, expectedTool) in expectedShortcutMap {
            #expect(ScreenshotAnnotationTool.tool(forDigitKey: digit) == expectedTool)
            #expect(expectedTool.shortcutKey == digit)
        }
        #expect(ScreenshotAnnotationTool.tool(forDigitKey: "x") == nil)

        // Verify FeatureToggles persistence for Screenshot settings
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        #expect(toggles.isScreenshotEnabled == true)
        #expect(toggles.screenshotAfterCaptureAction == .quickPreviewAndCopy)
        #expect(toggles.screenshotAutoCopyToClipboard == true)
        #expect(toggles.screenshotIncludeBackdropByDefault == false)
        #expect(toggles.screenshotDefaultBackdrop == .none)
        #expect(toggles.screenshotPlayShutterSound == true)
        #expect(toggles.screenshotShowMagnifierLoupe == true)
        #expect(toggles.screenshotCount == 0)
        #expect(toggles.screenshotCaptureCount == 0)

        toggles.screenshotAfterCaptureAction = .openEditorDirectly
        toggles.screenshotAutoCopyToClipboard = false
        toggles.screenshotIncludeBackdropByDefault = true
        #expect(toggles.screenshotDefaultBackdrop == .oceanGlass)
        toggles.screenshotPlayShutterSound = false
        toggles.screenshotShowMagnifierLoupe = false
        toggles.recordScreenshotCompleted()
        toggles.recordScreenshotCapture()

        let reloaded = FeatureToggles(defaults: defaults)
        #expect(reloaded.screenshotAfterCaptureAction == .openEditorDirectly)
        #expect(reloaded.screenshotAutoCopyToClipboard == false)
        #expect(reloaded.screenshotIncludeBackdropByDefault == true)
        #expect(reloaded.screenshotDefaultBackdrop == .oceanGlass)
        #expect(reloaded.screenshotPlayShutterSound == false)
        #expect(reloaded.screenshotShowMagnifierLoupe == false)
        #expect(reloaded.screenshotCount == 2)
        #expect(reloaded.screenshotCaptureCount == 2)
    }

    // MARK: - 2. Selection Geometry, Window Hit-Testing, Retina Pixel Cropping & Filename Formatting

    @Test("ScreenshotSelectionGeometry computes normal, Shift-square, Option-center, and bounds-clamped rectangles")
    func selectionRectGeometryAndModifiers() {
        // 1. Standard bottom-right to top-left drag normalizes origin and size
        let r1 = ScreenshotSelectionGeometry.normalizedSelectionRect(
            from: CGPoint(x: 300, y: 250),
            to: CGPoint(x: 100, y: 120)
        )
        #expect(r1 == CGRect(x: 100, y: 120, width: 200, height: 130))

        // 2. Shift constrains to 1:1 square using max(abs(dx), abs(dy))
        let square = ScreenshotSelectionGeometry.normalizedSelectionRect(
            from: CGPoint(x: 100, y: 100),
            to: CGPoint(x: 240, y: 180),
            shiftConstrainSquare: true
        )
        #expect(square == CGRect(x: 100, y: 100, width: 140, height: 140))

        // 3. Option expands symmetrically from center
        let centered = ScreenshotSelectionGeometry.normalizedSelectionRect(
            from: CGPoint(x: 200, y: 200),
            to: CGPoint(x: 260, y: 240),
            optionFromCenter: true
        )
        #expect(centered == CGRect(x: 140, y: 160, width: 120, height: 80))

        // 4. Bounds clamping keeps rect inside screen frame
        let bounds = CGRect(x: 0, y: 0, width: 500, height: 400)
        let clamped = ScreenshotSelectionGeometry.normalizedSelectionRect(
            from: CGPoint(x: 420, y: 350),
            to: CGPoint(x: 620, y: 520),
            within: bounds
        )
        #expect(clamped == CGRect(x: 420, y: 350, width: 80, height: 50))
    }

    @Test("ScreenshotSelectionGeometry hit-tests windows front-to-back, converts Retina crop rects, and formats filenames")
    func windowHitTestPixelCropAndFilenameFormatting() {
        let frontWin = ScreenshotCapturableWindow(
            windowID: 101,
            ownerPID: 10,
            ownerName: "Xcode",
            title: "Package.swift",
            appKitFrame: CGRect(x: 100, y: 100, width: 400, height: 300),
            cgBounds: CGRect(x: 100, y: 500, width: 400, height: 300)
        )
        let backWin = ScreenshotCapturableWindow(
            windowID: 102,
            ownerPID: 20,
            ownerName: "Safari",
            title: "Apple",
            appKitFrame: CGRect(x: 80, y: 80, width: 700, height: 500),
            cgBounds: CGRect(x: 80, y: 320, width: 700, height: 500)
        )

        // Point inside both windows hits frontWin first
        let hitFront = ScreenshotSelectionGeometry.hitTestWindow(
            at: CGPoint(x: 200, y: 200),
            in: [frontWin, backWin]
        )
        #expect(hitFront?.windowID == 101)
        #expect(frontWin.displayLabel == "Xcode — Package.swift · 400 × 300")

        // Point outside frontWin but inside backWin hits backWin
        let hitBack = ScreenshotSelectionGeometry.hitTestWindow(
            at: CGPoint(x: 600, y: 450),
            in: [frontWin, backWin]
        )
        #expect(hitBack?.windowID == 102)

        // Retina @2x crop rect conversion:
        // Screen is 1440 x 900 in AppKit points (bottom-left origin), image is 2880 x 1800 px (top-left origin).
        // Selection in AppKit: x=100, y=700, w=200, h=100 (so top edge is at AppKit y=800, 100pt below screen top 900).
        // Expected CGImage pixel rect: x = 200, y = 200, w = 400, h = 200.
        let screenFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let selectionInAppKit = CGRect(x: 100, y: 700, width: 200, height: 100)
        let pxRect = ScreenshotSelectionGeometry.cropPixelRect(
            for: selectionInAppKit,
            screenFrameInAppKit: screenFrame,
            imagePixelWidth: 2880,
            imagePixelHeight: 1800
        )
        #expect(pxRect == CGRect(x: 200, y: 200, width: 400, height: 200))

        // Arrowhead geometry sanity check
        let arrow = ScreenshotSelectionGeometry.arrowHeadPoints(
            from: CGPoint(x: 10, y: 10),
            to: CGPoint(x: 110, y: 10),
            lineWidth: 4.5
        )
        #expect(arrow.tip == CGPoint(x: 110, y: 10))
        #expect(arrow.neck.x < arrow.tip.x && arrow.neck.x > 10)
        #expect(arrow.leftWing.y < 10 && arrow.rightWing.y > 10)

        // Filename formatting check: "almost 2026-11-21 at 22.15.00.png"
        var calendar = Calendar(identifier: .gregorian)
        let tz = TimeZone(secondsFromGMT: 8 * 3600)!
        calendar.timeZone = tz
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 21, hour: 22, minute: 15, second: 0))!
        let filename = ScreenshotSelectionGeometry.formattedFilename(date: date, prefix: "almost", timeZone: tz)
        #expect(filename == "almost 2026-11-21 at 22.15.00.png")
    }

    // MARK: - 3. Annotation Editor State Machine (10 Tools, Undo/Redo, Auto-Increment Counter, Selection & Move)

    @Test("ScreenshotEditorModel supports adding 10 tools, auto-incrementing counters, selection, translation, undo, and redo")
    func editorModelUndoRedoCounterAndManipulation() {
        let model = ScreenshotEditorModel()
        #expect(model.items.isEmpty)
        #expect(model.canUndo == false)
        #expect(model.canRedo == false)
        #expect(model.nextCounterValue == 1)

        // 1. Digit shortcut switching
        #expect(model.selectTool(forDigitKey: "3") == true)
        #expect(model.selectedTool == .arrow)
        #expect(model.selectTool(forDigitKey: "8") == true)
        #expect(model.selectedTool == .counter)

        // 2. Add 3 step counters -> auto-increments 1, 2, 3
        let c1 = model.addCounter(at: CGPoint(x: 20, y: 20))
        let c2 = model.addCounter(at: CGPoint(x: 60, y: 20))
        let c3 = model.addCounter(at: CGPoint(x: 100, y: 20))
        #expect(c1.counterNumber == 1)
        #expect(c2.counterNumber == 2)
        #expect(c3.counterNumber == 3)
        #expect(model.nextCounterValue == 4)
        #expect(model.items.count == 3)

        // 3. Undo last counter -> count returns to 2 and nextCounterValue recalculates to 3!
        model.undo()
        #expect(model.items.count == 2)
        #expect(model.nextCounterValue == 3)
        #expect(model.canRedo == true)

        // Redo restores c3 and nextCounterValue = 4
        model.redo()
        #expect(model.items.count == 3)
        #expect(model.nextCounterValue == 4)

        // 4. Add rectangle, arrow, text, mosaic, and spotlight
        let rectItem = ScreenshotAnnotationItem(
            tool: .rectangle,
            startPoint: CGPoint(x: 10, y: 80),
            endPoint: CGPoint(x: 90, y: 120),
            color: .emeraldGreen
        )
        model.addItem(rectItem)
        #expect(model.items.count == 4)
        #expect(model.selectedItemID == rectItem.id)

        // Changing selectedColor while rectItem is selected updates rectItem's color
        model.selectedColor = .coralRed
        #expect(model.selectedItem?.color == .coralRed)

        // 5. Hit-test & translate item
        let hit = model.selectItem(at: CGPoint(x: 20, y: 20))
        #expect(hit?.id == c1.id)
        model.translateItem(id: c1.id, by: CGSize(width: 15, height: 25), recordUndo: true)
        #expect(model.selectedItem?.startPoint == CGPoint(x: 35, y: 45))

        // 6. Add text annotation
        let textItem = model.addText("重点 Bug 区域", at: CGPoint(x: 40, y: 40))
        #expect(textItem != nil)
        #expect(model.items.count == 5)

        // 7. Delete selected item & undo restoration
        #expect(model.deleteSelectedItem() == true)
        #expect(model.items.count == 4)
        model.undo()
        #expect(model.items.count == 5)

        // 8. Clear all & undo restoration
        model.clearAll()
        #expect(model.items.isEmpty)
        model.undo()
        #expect(model.items.count == 5)
    }

    // MARK: - 4. CoreGraphics Offscreen Rendering (Mosaic Desensitization, Spotlight, 10 Annotations & Backdrops)

    @Test("ScreenshotRenderer pixelates mosaic regions, darkens spotlight surroundings, renders annotations, and applies backdrops")
    func offscreenRendererMosaicSpotlightAnnotationsAndBackdrop() throws {
        // 200x120 px image representing 100x60 pt @2x Retina
        let baseImage = makeTestImage(width: 200, height: 120)
        let pointSize = CGSize(width: 100, height: 60)

        // Verify original checkerboard in top-left has high contrast between adjacent 2px cells:
        // (0, 0) is white (250), (2, 0) is black (10)
        let origP0 = readPixel(baseImage, x: 0, y: 0)
        let origP2 = readPixel(baseImage, x: 2, y: 0)
        #expect(origP0.r == 250)
        #expect(origP2.r == 10)

        // 1. Apply Mosaic over top-left (0, 0) -> (40, 30) pt (which is 0..80 x 0..60 px)
        let mosaicItem = ScreenshotAnnotationItem(
            tool: .mosaic,
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 40, y: 30),
            mosaicBlockSize: 8.0
        )
        let mosaicRendered = ScreenshotRenderer.renderCompositeImage(
            baseImage: baseImage,
            pointSize: pointSize,
            items: [mosaicItem],
            backdrop: .none
        )
        #expect(mosaicRendered.width == 200)
        #expect(mosaicRendered.height == 120)

        // Inside the mosaic block, (0, 0) and (2, 0) must now be averaged to the exact same gray (~130)!
        let mosP0 = readPixel(mosaicRendered, x: 0, y: 0)
        let mosP2 = readPixel(mosaicRendered, x: 2, y: 0)
        #expect(mosP0.r == mosP2.r)
        #expect(mosP0.r > 100 && mosP0.r < 160)

        // Outside the mosaic region (e.g. x=150, y=90), sky blue (40, 160, 240) is untouched
        let untouched = readPixel(mosaicRendered, x: 150, y: 90)
        #expect(untouched.r == 40 && untouched.g == 160 && untouched.b == 240)

        // 2. Apply Spotlight over (50, 10) -> (90, 50) pt:
        // Pixels inside the spotlight aperture stay bright sky blue, while pixels outside are darkened
        let spotlightItem = ScreenshotAnnotationItem(
            tool: .spotlight,
            startPoint: CGPoint(x: 50, y: 10),
            endPoint: CGPoint(x: 90, y: 50),
            color: .emeraldGreen
        )
        let spotlightRendered = ScreenshotRenderer.renderCompositeImage(
            baseImage: baseImage,
            pointSize: pointSize,
            items: [spotlightItem],
            backdrop: .none
        )
        let insideSpot = readPixel(spotlightRendered, x: 140, y: 60) // (70pt, 30pt) -> inside spotlight
        let outsideSpot = readPixel(spotlightRendered, x: 140, y: 6) // (70pt, 3pt) -> outside spotlight
        #expect(insideSpot.b == 240)
        #expect(outsideSpot.b < 140) // Darkened by ~58% black veil

        // 3. Render all remaining vector & text tools + Ocean Glass backdrop
        let allItems: [ScreenshotAnnotationItem] = [
            mosaicItem,
            ScreenshotAnnotationItem(tool: .rectangle, startPoint: CGPoint(x: 8, y: 8), endPoint: CGPoint(x: 45, y: 28), color: .emeraldGreen),
            ScreenshotAnnotationItem(tool: .arrow, startPoint: CGPoint(x: 15, y: 45), endPoint: CGPoint(x: 75, y: 25), color: .coralRed),
            ScreenshotAnnotationItem(tool: .ellipse, startPoint: CGPoint(x: 50, y: 15), endPoint: CGPoint(x: 85, y: 45), color: .amberOrange),
            ScreenshotAnnotationItem(tool: .line, startPoint: CGPoint(x: 10, y: 52), endPoint: CGPoint(x: 90, y: 52), color: .electricCyan),
            ScreenshotAnnotationItem(
                tool: .freehand,
                startPoint: CGPoint(x: 20, y: 20),
                endPoint: CGPoint(x: 40, y: 35),
                points: [CGPoint(x: 20, y: 20), CGPoint(x: 28, y: 26), CGPoint(x: 35, y: 30), CGPoint(x: 40, y: 35)],
                color: .nebulaViolet
            ),
            ScreenshotAnnotationItem(tool: .counter, startPoint: CGPoint(x: 70, y: 30), endPoint: CGPoint(x: 70, y: 30), counterNumber: 1, color: .coralRed),
            ScreenshotAnnotationItem(tool: .text, startPoint: CGPoint(x: 12, y: 38), endPoint: CGPoint(x: 60, y: 38), text: "almost 截图", color: .emeraldGreen)
        ]

        let backdropRendered = ScreenshotRenderer.renderCompositeImage(
            baseImage: baseImage,
            pointSize: pointSize,
            items: allItems,
            backdrop: .oceanGlass
        )
        let padPt = ScreenshotBackdropStyle.oceanGlass.paddingInPoints(for: pointSize)
        #expect(padPt >= 28)
        #expect(backdropRendered.width == Int(((pointSize.width + padPt * 2) * 2.0).rounded()))
        #expect(backdropRendered.height == Int(((pointSize.height + padPt * 2) * 2.0).rounded()))

        // 4. Verify PNG encoding, private Pasteboard round-trip, and Disk Export with xattr
        let png = ScreenshotRenderer.pngData(from: backdropRendered)
        #expect(png != nil && (png?.count ?? 0) > 256)

        let customPB = NSPasteboard.withUniqueName()
        #expect(ScreenshotRenderer.copyToPasteboard(backdropRendered, pasteboard: customPB) == true)
        let readBack = ScreenshotRenderer.readFromPasteboard(pasteboard: customPB)
        #expect(readBack != nil)
        #expect(readBack?.pixelWidth == backdropRendered.width)
        #expect(readBack?.pixelHeight == backdropRendered.height)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("almost-shot-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let savedURL = try ScreenshotRenderer.saveToDisk(backdropRendered, directory: tempDir)
        #expect(FileManager.default.fileExists(atPath: savedURL.path))
        #expect(savedURL.lastPathComponent.hasPrefix("almost "))
        #expect(savedURL.pathExtension == "png")

        // Verify com.apple.metadata:kMDItemIsScreenCapture extended attribute was written
        let xattrSize = getxattr(savedURL.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0)
        #expect(xattrSize > 0)
    }

}
