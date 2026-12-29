import AppKit
import CoreGraphics
import Foundation
@testable import almost

func makeIsolatedDefaults(_ tag: String = "test") -> (suiteName: String, defaults: UserDefaults) {
    let suiteName = "com.sisyphus731.almost.\(tag).\(UUID().uuidString)"
    return (suiteName, UserDefaults(suiteName: suiteName)!)
}

func simulatePureCommandTap(
    on detector: CommandSequenceDetector,
    keyCode: UInt16 = CommandSequenceDetector.leftCommandKeyCode,
    at timestamp: TimeInterval,
    releaseDelay: TimeInterval = 0.04,
    source: CommandSequenceDetector.EventSource = .eventTap
) -> Bool {
    let unlocked = detector.handleFlagsChanged(
        keyCode: keyCode,
        flags: .maskCommand,
        timestamp: timestamp,
        source: source
    )
    _ = detector.handleFlagsChanged(
        keyCode: keyCode,
        flags: [],
        timestamp: timestamp + releaseDelay,
        source: source
    )
    return unlocked
}


func makeSampleTile(
    pid: pid_t = 1001,
    bundleID: String = "com.apple.Finder",
    name: String = "访达",
    axFrame: CGRect = CGRect(x: 400, y: 820, width: 64, height: 64),
    primaryScreenHeight: CGFloat = 900,
    isRunning: Bool = true
) -> DockTileItem {
    let appKitFrame = DockPreviewLayoutCalculator.appKitRect(
        fromAX: axFrame,
        primaryScreenHeight: primaryScreenHeight
    )
    return DockTileItem(
        pid: pid,
        bundleIdentifier: bundleID,
        bundleURL: URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"),
        appName: name,
        axFrame: axFrame,
        appKitFrame: appKitFrame,
        isRunning: isRunning
    )
}

func makeSampleWindow(
    windowID: CGWindowID,
    pid: pid_t = 1001,
    appName: String = "访达",
    title: String,
    axFrame: CGRect = CGRect(x: 120, y: 100, width: 1200, height: 760),
    isMinimized: Bool = false,
    isFullscreen: Bool = false,
    isMaximized: Bool = false,
    isOnScreen: Bool = true
) -> DockWindowItem {
    let appKitFrame = DockPreviewLayoutCalculator.appKitRect(fromAX: axFrame, primaryScreenHeight: 900)
    return DockWindowItem(
        windowID: windowID,
        pid: pid,
        appName: appName,
        bundleIdentifier: "com.apple.Finder",
        title: title,
        axFrame: axFrame,
        appKitFrame: appKitFrame,
        isMinimized: isMinimized,
        isFullscreen: isFullscreen,
        isMaximized: isMaximized,
        isOnScreen: isOnScreen
    )
}


/// Creates a synthetic RGBA `CGImage` where the top-left quadrant has a high-contrast black/white
/// 2x2 pixel checkerboard (for verifying mosaic averaging) and the rest is uniform dark blue.
func makeTestImage(width: Int = 200, height: Int = 120) -> CGImage {
    let ctx = ScreenshotRenderer.makeBitmapContext(width: width, height: height)!
    let ptr = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let bytesPerRow = ctx.bytesPerRow

    for y in 0..<height {
        for x in 0..<width {
            let offset = y * bytesPerRow + x * 4
            if x < 80 && y < 60 {
                // High-contrast 2x2 checkerboard: alternates pure white (255) and pure black (0)
                let isWhite = ((x / 2) + (y / 2)).isMultiple(of: 2)
                let val: UInt8 = isWhite ? 250 : 10
                ptr[offset] = val
                ptr[offset + 1] = val
                ptr[offset + 2] = val
                ptr[offset + 3] = 255
            } else {
                // Uniform bright sky blue background
                ptr[offset] = 40
                ptr[offset + 1] = 160
                ptr[offset + 2] = 240
                ptr[offset + 3] = 255
            }
        }
    }
    return ctx.makeImage()!
}

func readPixel(_ image: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8) {
    let ctx = ScreenshotRenderer.makeBitmapContext(width: image.width, height: image.height)!
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height)))
    let ptr = ctx.data!.assumingMemoryBound(to: UInt8.self)
    let offset = y * ctx.bytesPerRow + x * 4
    return (ptr[offset], ptr[offset + 1], ptr[offset + 2], ptr[offset + 3])
}
