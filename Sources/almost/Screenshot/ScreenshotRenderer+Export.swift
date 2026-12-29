import AppKit
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension ScreenshotRenderer {
    // MARK: - 4. Image Encoding, Clipboard & Disk Export

    public static func makeBitmapContext(width: Int, height: Int) -> CGContext? {
        CGContext(
            data: nil,
            width: max(1, width),
            height: max(1, height),
            bitsPerComponent: 8,
            bytesPerRow: max(1, width) * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    public static func makeNSImage(from cgImage: CGImage, pointSize: CGSize? = nil) -> NSImage {
        let size = pointSize ?? CGSize(width: CGFloat(cgImage.width) * 0.5, height: CGFloat(cgImage.height) * 0.5)
        return NSImage(
            cgImage: cgImage,
            size: NSSize(width: max(1, size.width), height: max(1, size.height))
        )
    }

    public static func pngData(from cgImage: CGImage) -> Data? {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }

    @discardableResult
    public static func copyToPasteboard(
        _ cgImage: CGImage,
        pointSize: CGSize? = nil,
        pasteboard: NSPasteboard = .general
    ) -> Bool {
        pasteboard.clearContents()
        var wroteAny = false
        if let png = pngData(from: cgImage) {
            wroteAny = pasteboard.setData(png, forType: .png) || wroteAny
        }
        let nsImage = makeNSImage(from: cgImage, pointSize: pointSize)
        if !wroteAny {
            wroteAny = pasteboard.writeObjects([nsImage])
        } else if let tiff = nsImage.tiffRepresentation {
            _ = pasteboard.setData(tiff, forType: .tiff)
        }
        return wroteAny
    }

    public static func readFromPasteboard(pasteboard: NSPasteboard = .general) -> ScreenshotCaptureResult? {
        if let pngData = pasteboard.data(forType: .png),
           let source = CGImageSourceCreateWithData(pngData as CFData, nil),
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            let owned = createOwnedBitmapCopy(of: cgImage)
            return ScreenshotCaptureResult(
                cgImage: owned,
                pointSize: CGSize(width: CGFloat(owned.width), height: CGFloat(owned.height)),
                scaleFactor: 1.0,
                sourceMode: .clipboard
            )
        }

        if let nsImage = NSImage(pasteboard: pasteboard) {
            var rect = CGRect(origin: .zero, size: nsImage.size)
            if let cgImage = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
                let owned = createOwnedBitmapCopy(of: cgImage)
                return ScreenshotCaptureResult(
                    cgImage: owned,
                    pointSize: nsImage.size.width > 1 ? nsImage.size : nil,
                    scaleFactor: nsImage.size.width > 1 ? CGFloat(owned.width) / nsImage.size.width : 1.0,
                    sourceMode: .clipboard
                )
            }
        }
        return nil
    }

    @discardableResult
    public static func saveToDisk(
        _ cgImage: CGImage,
        directory: URL? = nil,
        filename: String? = nil,
        date: Date = Date()
    ) throws -> URL {
        guard let data = pngData(from: cgImage) else {
            throw NSError(
                domain: "com.sisyphus731.almost.screenshot",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "无法编码 PNG 图像数据"]
            )
        }

        let targetDir = directory
            ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory

        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let baseName = filename ?? ScreenshotSelectionGeometry.formattedFilename(date: date)
        var targetURL = targetDir.appendingPathComponent(baseName)

        // Avoid overwriting if two screenshots are saved within the same second
        if filename == nil && FileManager.default.fileExists(atPath: targetURL.path) {
            let stem = (baseName as NSString).deletingPathExtension
            for suffix in 2...99 {
                let candidate = targetDir.appendingPathComponent("\(stem) (\(suffix)).png")
                if !FileManager.default.fileExists(atPath: candidate.path) {
                    targetURL = candidate
                    break
                }
            }
        }

        try data.write(to: targetURL, options: .atomic)
        tagFileAsScreenCapture(at: targetURL)
        return targetURL
    }

    public static func tagFileAsScreenCapture(at url: URL) {
        guard let plistData = try? PropertyListSerialization.data(
            fromPropertyList: true,
            format: .binary,
            options: 0
        ) else {
            return
        }
        plistData.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            _ = setxattr(
                url.path,
                "com.apple.metadata:kMDItemIsScreenCapture",
                baseAddress,
                rawBuffer.count,
                0,
                0
            )
        }
    }
}
