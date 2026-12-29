import AppKit
import CoreGraphics
import Darwin
import Foundation
import ScreenCaptureKit

public final class WindowThumbnailCapture {
    public static let shared = WindowThumbnailCapture()

    public static let defaultMaxPixelSize: CGFloat = 560
    private static let cacheCapacity: Int = 48

    private let lock = NSLock()
    private var cache: [CGWindowID: CGImage] = [:]
    private var lastAccessed: [CGWindowID: TimeInterval] = [:]

    private var activeCaptureTask: Task<Void, Never>?
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    public private(set) var activeGeneration: UInt64 = 0
    public private(set) var cancelledTaskCount: Int = 0

    public var screenRecordingPermissionChecker: () -> Bool

    public var customImageCapturer: ((DockWindowItem, CGFloat) async -> CGImage?)?

    public init(
        screenRecordingPermissionChecker: @escaping () -> Bool = { PermissionsManager.checkScreenRecording() }
    ) {
        self.screenRecordingPermissionChecker = screenRecordingPermissionChecker
        installMemoryPressureObserver()
    }

    deinit {
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        cancelActiveCapture()
    }

    private func installMemoryPressureObserver() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: DispatchQueue.global(qos: .utility)
        )
        source.setEventHandler { [weak self] in
            self?.clearCache()
        }
        source.resume()
        memoryPressureSource = source
    }

    // MARK: - Task State Inspection

    public var isCaptureTaskRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeCaptureTask != nil
    }

    public var cachedThumbnailCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    // MARK: - Cache Lookup & Management

    public func cachedThumbnails(for windows: [DockWindowItem]) -> [CGWindowID: CGImage] {
        lock.lock()
        defer { lock.unlock() }
        let now = ProcessInfo.processInfo.systemUptime
        var result: [CGWindowID: CGImage] = [:]
        for item in windows {
            if let img = cache[item.windowID] {
                lastAccessed[item.windowID] = now
                result[item.windowID] = img
            }
        }
        return result
    }

    public func removeCachedThumbnail(for windowID: CGWindowID) {
        lock.lock()
        defer { lock.unlock() }
        cache.removeValue(forKey: windowID)
        lastAccessed.removeValue(forKey: windowID)
    }

    public func clearCache() {
        lock.lock()
        defer { lock.unlock() }
        cache.removeAll()
        lastAccessed.removeAll()
    }

    private func storeThumbnail(_ image: CGImage, for windowID: CGWindowID) {
        lock.lock()
        defer { lock.unlock() }
        cache[windowID] = image
        lastAccessed[windowID] = ProcessInfo.processInfo.systemUptime

        if cache.count > Self.cacheCapacity {
            let sortedByAge = lastAccessed.sorted { $0.value < $1.value }
            let excess = cache.count - Self.cacheCapacity
            for entry in sortedByAge.prefix(excess) {
                cache.removeValue(forKey: entry.key)
                lastAccessed.removeValue(forKey: entry.key)
            }
        }
    }

    // MARK: - Immediate Task Cancellation

    public func cancelActiveCapture() {
        lock.lock()
        activeGeneration &+= 1
        let existingTask = activeCaptureTask
        activeCaptureTask = nil
        if existingTask != nil {
            cancelledTaskCount += 1
        }
        lock.unlock()

        existingTask?.cancel()
    }

    // MARK: - Async ScreenCaptureKit Thumbnail Capture

    public func captureThumbnails(
        for windows: [DockWindowItem],
        maxPixelSize: CGFloat = defaultMaxPixelSize,
        onUpdate: @escaping @Sendable (CGWindowID, CGImage) -> Void
    ) {
        cancelActiveCapture()

        guard !windows.isEmpty, screenRecordingPermissionChecker() else {
            return
        }

        lock.lock()
        activeGeneration &+= 1
        let generation = activeGeneration
        let customCapturer = self.customImageCapturer
        let permissionChecker = self.screenRecordingPermissionChecker

        let task = Task(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            defer {
                self.finishTaskIfCurrent(generation: generation)
            }

            guard !Task.isCancelled, permissionChecker() else { return }

            if let customCapturer {
                for window in windows {
                    guard !Task.isCancelled, self.isGenerationCurrent(generation) else { return }
                    if let image = await customCapturer(window, maxPixelSize) {
                        guard !Task.isCancelled, self.isGenerationCurrent(generation) else { return }
                        let copied = Self.createOwnedBitmapCopy(of: image, maxPixelSize: maxPixelSize)
                        await self.deliverThumbnail(copied, for: window.windowID, generation: generation, onUpdate: onUpdate)
                    }
                }
                return
            }

            let shareableContent = try? await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: false
            )
            guard !Task.isCancelled, self.isGenerationCurrent(generation) else { return }

            let scWindowsByID: [CGWindowID: SCWindow] = Dictionary(
                (shareableContent?.windows ?? []).map { ($0.windowID, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let allSCWindows = shareableContent?.windows ?? []

            for window in windows {
                guard !Task.isCancelled, self.isGenerationCurrent(generation), permissionChecker() else {
                    return
                }

                var capturedImage: CGImage?

                if let matchedSCWindow = scWindowsByID[window.windowID]
                    ?? Self.findBestSCWindowMatch(for: window, in: allSCWindows) {
                    capturedImage = await Self.captureWithScreenCaptureKit(
                        scWindow: matchedSCWindow,
                        fallbackFrame: window.axFrame,
                        maxPixelSize: maxPixelSize
                    )
                }

                guard !Task.isCancelled, self.isGenerationCurrent(generation) else { return }

                if capturedImage == nil {
                    capturedImage = Self.captureViaWindowServerFallback(windowID: window.windowID)
                }

                guard !Task.isCancelled, self.isGenerationCurrent(generation) else { return }

                if let rawImage = capturedImage, rawImage.width > 1, rawImage.height > 1 {
                    let scaledCopy = Self.createOwnedBitmapCopy(of: rawImage, maxPixelSize: maxPixelSize)
                    await self.deliverThumbnail(scaledCopy, for: window.windowID, generation: generation, onUpdate: onUpdate)
                }
            }
        }

        activeCaptureTask = task
        lock.unlock()
    }

    private func deliverThumbnail(
        _ image: CGImage,
        for windowID: CGWindowID,
        generation: UInt64,
        onUpdate: @escaping @MainActor (CGWindowID, CGImage) -> Void
    ) async {
        storeThumbnail(image, for: windowID)
        await MainActor.run {
            guard !Task.isCancelled, self.isGenerationCurrent(generation) else { return }
            onUpdate(windowID, image)
        }
    }

    private func isGenerationCurrent(_ generation: UInt64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeGeneration == generation
    }

    private func finishTaskIfCurrent(generation: UInt64) {
        lock.lock()
        defer { lock.unlock() }
        if activeGeneration == generation {
            activeCaptureTask = nil
        }
    }

    // MARK: - ScreenCaptureKit Capture Implementation

    private static func captureWithScreenCaptureKit(
        scWindow: SCWindow,
        fallbackFrame: CGRect,
        maxPixelSize: CGFloat
    ) async -> CGImage? {
        let sourceFrame = (scWindow.frame.width > 4 && scWindow.frame.height > 4)
            ? scWindow.frame
            : fallbackFrame
        let maxEdge = max(sourceFrame.width, sourceFrame.height, 1)
        let scale = min(1.0, maxPixelSize / maxEdge)

        let config = SCStreamConfiguration()
        config.width = max(16, Int((sourceFrame.width * scale).rounded()))
        config.height = max(16, Int((sourceFrame.height * scale).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true

        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        return try? await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: config
        )
    }

    private static func findBestSCWindowMatch(
        for target: DockWindowItem,
        in scWindows: [SCWindow]
    ) -> SCWindow? {
        // Only fall back to heuristic title/frame matching for synthetic IDs (>= 0x7000_0000);
        // real CGWindowIDs already match via `scWindowsByID[target.windowID]` and must never steal another window's image.
        guard target.windowID >= DockWindowEnumerator.syntheticWindowIDBase else { return nil }

        let samePID = scWindows.filter { $0.owningApplication?.processID == target.pid }
        guard !samePID.isEmpty else { return nil }

        let targetTitle = target.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !targetTitle.isEmpty,
           let exactTitle = samePID.first(where: {
               ($0.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == targetTitle
           }) {
            return exactTitle
        }

        var bestWindow: SCWindow?
        var bestDistance: CGFloat = 80.0
        for win in samePID {
            let dist = scFrameDistance(win.frame, target.axFrame)
            if dist < bestDistance {
                bestDistance = dist
                bestWindow = win
            }
        }

        return bestWindow
    }

    private static func scFrameDistance(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let dx = abs(lhs.midX - rhs.midX)
        let dy = abs(lhs.midY - rhs.midY)
        let dw = abs(lhs.width - rhs.width)
        let dh = abs(lhs.height - rhs.height)
        return dx + dy + dw + dh
    }

    // MARK: - WindowServer Dynamic Fallback for Minimized Windows

    private typealias CGSConnectionID = UInt32
    private typealias CGSCaptureFunction = @convention(c) (
        CGSConnectionID,
        UnsafeMutablePointer<UInt32>,
        UInt32,
        UInt32
    ) -> Unmanaged<CFArray>?

    private static let cgsMainConnectionID: CGSConnectionID = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSMainConnectionID") else {
            return 0
        }
        typealias Fn = @convention(c) () -> CGSConnectionID
        return unsafeBitCast(sym, to: Fn.self)()
    }()

    private static let cgsCaptureWindowList: CGSCaptureFunction? = {
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSHWCaptureWindowList") else {
            return nil
        }
        return unsafeBitCast(sym, to: CGSCaptureFunction.self)
    }()

    private static func captureViaWindowServerFallback(windowID: CGWindowID) -> CGImage? {
        guard cgsMainConnectionID != 0, let captureFn = cgsCaptureWindowList else {
            return nil
        }
        var id = UInt32(windowID)
        let options: UInt32 = (1 << 8) | (1 << 11)
        guard let array = captureFn(cgsMainConnectionID, &id, 1, options)?.takeRetainedValue(),
              CFArrayGetCount(array) > 0,
              let rawPtr = CFArrayGetValueAtIndex(array, 0)
        else {
            return nil
        }
        let cfObj = unsafeBitCast(rawPtr, to: CFTypeRef.self)
        guard CFGetTypeID(cfObj) == CGImage.typeID else { return nil }
        let image = unsafeBitCast(rawPtr, to: CGImage.self)
        guard image.width > 1, image.height > 1 else { return nil }
        return image
    }

    // MARK: - Owned Bitmap Downscaling Copy

    /// Draws the captured surface into a process-owned bitmap buffer downscaled to `maxPixelSize`,
    /// avoiding holding IOSurface handles from `ScreenCaptureKit`.
    public static func createOwnedBitmapCopy(
        of image: CGImage,
        maxPixelSize: CGFloat = defaultMaxPixelSize
    ) -> CGImage {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let scale = min(1.0, maxPixelSize / max(width, height, 1.0))
        let targetW = max(1, Int((width * scale).rounded()))
        let targetH = max(1, Int((height * scale).rounded()))

        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }
        ctx.interpolationQuality = scale < 1.0 ? .high : .default
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(targetW), height: CGFloat(targetH)))
        return ctx.makeImage() ?? image
    }
}
