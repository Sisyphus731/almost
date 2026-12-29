import AppKit
import AVFoundation
import Foundation

// MARK: - Custom Shutter Sound Importer (.wav / .m4a)

public enum CustomShutterSoundStore {
    public static let maxFileSizeBytes: Int = 5 * 1024 * 1024 // 5 MB
    public static let maxDurationSeconds: TimeInterval = 5.0
    public static let allowedExtensions: Set<String> = ["wav", "m4a"]

    public static var defaultStorageDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("almost/custom-shutter-sounds", isDirectory: true)
    }

    public static func importSound(
        from sourceURL: URL,
        storageDirectory: URL = defaultStorageDirectory
    ) throws -> (fileName: String, displayName: String) {
        let ext = sourceURL.pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else {
            throw NSError(
                domain: "almost.CustomShutterSoundStore",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "仅支持导入 .wav 或 .m4a 格式的快门音效文件。"]
            )
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
        let fileSize = (attrs[.size] as? NSNumber)?.intValue ?? 0
        guard fileSize > 0 && fileSize <= maxFileSizeBytes else {
            throw NSError(
                domain: "almost.CustomShutterSoundStore",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "音频文件体积需在 5 MB 以内。"]
            )
        }

        let data = try Data(contentsOf: sourceURL)
        let validator: AVAudioPlayer
        do {
            validator = try AVAudioPlayer(data: data)
        } catch {
            throw NSError(
                domain: "almost.CustomShutterSoundStore",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "无法解码该音频文件，请选择有效的 .wav 或 .m4a 音效。"]
            )
        }

        guard validator.duration >= 0.01 && validator.duration <= maxDurationSeconds else {
            throw NSError(
                domain: "almost.CustomShutterSoundStore",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "快门音效时长需在 5 秒以内。"]
            )
        }

        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        let fileName = "custom-shutter-\(UUID().uuidString.prefix(8)).\(ext)"
        let destinationURL = storageDirectory.appendingPathComponent(fileName)
        try data.write(to: destinationURL, options: .atomic)
        pruneOldCustomSounds(in: storageDirectory, keepingFileName: fileName)

        let rawTitle = sourceURL.deletingPathExtension().lastPathComponent
        let displayName = rawTitle.isEmpty ? "自定义快门" : String(rawTitle.prefix(20))
        return (fileName, displayName)
    }

    public static func urlForCustomSound(
        fileName: String?,
        storageDirectory: URL = defaultStorageDirectory
    ) -> URL? {
        guard let fileName, !fileName.isEmpty else { return nil }
        let url = storageDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    private static func pruneOldCustomSounds(in directory: URL, keepingFileName: String) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        let others = files
            .filter { $0.lastPathComponent != keepingFileName }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
        for stale in others.dropFirst(1) {
            try? FileManager.default.removeItem(at: stale)
        }
    }
}

// MARK: - 0ms Hot-Path Pre-Decoded Shutter Sound Engine

/// Pre-decodes authentic CC0 camera shutter audio into RAM on a low-priority utility queue so
/// screenshot capture triggers audio with 0ms disk I/O and zero impact on first-frame latency.
/// Resolves bundled assets with `Bundle.main` first (`.app` bundle) and `Bundle.module` fallback (`swift test`).
public final class ShutterSoundEngine {
    public static let shared = ShutterSoundEngine()

    public static let maxCachedPlayers: Int = 13

    private struct CachedEntry {
        let player: AVAudioPlayer
        var lastUsedAt: TimeInterval
    }

    private let lock = NSLock()
    private let decodeQueue = DispatchQueue(
        label: "com.sisyphus731.almost.shutter-sound.decode",
        qos: .utility
    )
    private var cache: [String: CachedEntry] = [:]
    private let storageDirectory: URL

    public init(storageDirectory: URL = CustomShutterSoundStore.defaultStorageDirectory) {
        self.storageDirectory = storageDirectory
    }

    public var cachedCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return cache.count
    }

    // MARK: - Dual-Path Resource Resolution (Bundle.main -> Bundle.module)

    public static func resolveAudioURL(
        for effect: ScreenshotSoundEffect,
        customFileName: String? = nil,
        storageDirectory: URL = CustomShutterSoundStore.defaultStorageDirectory
    ) -> URL? {
        switch effect {
        case .screenCapture:
            let path = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Screen Capture.aif"
            return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil

        case .custom:
            return CustomShutterSoundStore.urlForCustomSound(
                fileName: customFileName,
                storageDirectory: storageDirectory
            )

        default:
            guard let name = effect.bundledResourceName else { return nil }
            // 1. Primary path: signed macOS .app bundle (Contents/Resources/ShutterSounds/<name>.wav)
            if let mainSub = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "ShutterSounds") {
                return mainSub
            }
            if let mainRoot = Bundle.main.url(forResource: name, withExtension: "wav") {
                return mainRoot
            }
            // 2. Fallback path: SwiftPM Bundle.module (used during `swift test` and `swift run`)
            if let modSub = Bundle.module.url(forResource: name, withExtension: "wav", subdirectory: "ShutterSounds") {
                return modSub
            }
            if let modRoot = Bundle.module.url(forResource: name, withExtension: "wav") {
                return modRoot
            }
            return nil
        }
    }

    // MARK: - Background Prewarm & Zero-I/O Playback

    public func prewarm(toggles: FeatureToggles) {
        prewarm(effect: toggles.screenshotSoundEffect, customFileName: toggles.customShutterSoundFileName)
    }

    public func prewarm(effect: ScreenshotSoundEffect, customFileName: String? = nil) {
        let storageDir = self.storageDirectory
        decodeQueue.async { [weak self] in
            guard let self else { return }
            _ = self.loadAndCachePlayer(
                for: effect,
                customFileName: customFileName,
                storageDirectory: storageDir
            )
        }
    }

    /// Synchronously decodes and prepares a sound player for verification/tests.
    @discardableResult
    public func prewarmSync(effect: ScreenshotSoundEffect, customFileName: String? = nil) -> Bool {
        loadAndCachePlayer(
            for: effect,
            customFileName: customFileName,
            storageDirectory: storageDirectory
        ) != nil
    }

    /// Triggers playback immediately from the pre-decoded RAM cache (`< 0.2ms` call time, 0 disk I/O).
    /// Falls back asynchronously to disk load + `.screenCapture` if not yet cached.
    public func play(toggles: FeatureToggles) {
        play(effect: toggles.screenshotSoundEffect, customFileName: toggles.customShutterSoundFileName)
    }

    public func play(effect: ScreenshotSoundEffect, customFileName: String? = nil) {
        let key = cacheKey(for: effect, customFileName: customFileName)
        if let player = cachedPlayer(forKey: key) {
            player.currentTime = 0
            player.play()
            return
        }

        // Cache miss (e.g., first click on a new card in Settings): decode off main thread and play.
        let storageDir = self.storageDirectory
        decodeQueue.async { [weak self] in
            guard let self else { return }
            if let player = self.loadAndCachePlayer(
                for: effect,
                customFileName: customFileName,
                storageDirectory: storageDir
            ) {
                player.currentTime = 0
                player.play()
                return
            }

            // Safe fallback to macOS native screen capture sound when custom/resource asset is unavailable.
            if effect != .screenCapture,
               let fallbackPlayer = self.loadAndCachePlayer(
                for: .screenCapture,
                customFileName: nil,
                storageDirectory: storageDir
               ) {
                fallbackPlayer.currentTime = 0
                fallbackPlayer.play()
                return
            }

            DispatchQueue.main.async {
                if let named = NSSound(named: NSSound.Name("Pop")) {
                    named.stop()
                    named.play()
                }
            }
        }
    }

    /// Evicts any stale custom audio players from RAM (e.g., after replacing custom file or resetting).
    public func invalidateCustomSoundCache() {
        lock.lock()
        let customKeys = cache.keys.filter { $0.hasPrefix("custom:") }
        for key in customKeys {
            cache[key]?.player.stop()
            cache.removeValue(forKey: key)
        }
        lock.unlock()
    }

    /// Releases all cached audio player handles cleanly (called on app shutdown or test teardown).
    public func clearCache() {
        lock.lock()
        for entry in cache.values {
            entry.player.stop()
        }
        cache.removeAll()
        lock.unlock()
    }

    // MARK: - Internal Helpers

    private func cacheKey(for effect: ScreenshotSoundEffect, customFileName: String?) -> String {
        if effect == .custom {
            return "custom:\(customFileName ?? "")"
        }
        return effect.rawValue
    }

    private func cachedPlayer(forKey key: String) -> AVAudioPlayer? {
        lock.lock()
        defer { lock.unlock() }
        guard var entry = cache[key] else { return nil }
        entry.lastUsedAt = ProcessInfo.processInfo.systemUptime
        cache[key] = entry
        return entry.player
    }

    @discardableResult
    private func loadAndCachePlayer(
        for effect: ScreenshotSoundEffect,
        customFileName: String?,
        storageDirectory: URL
    ) -> AVAudioPlayer? {
        let key = cacheKey(for: effect, customFileName: customFileName)
        if let existing = cachedPlayer(forKey: key) {
            return existing
        }

        guard let url = Self.resolveAudioURL(
            for: effect,
            customFileName: customFileName,
            storageDirectory: storageDirectory
        ),
              let data = try? Data(contentsOf: url),
              let player = try? AVAudioPlayer(data: data)
        else {
            return nil
        }

        player.volume = 0.85
        player.prepareToPlay()

        lock.lock()
        cache[key] = CachedEntry(player: player, lastUsedAt: ProcessInfo.processInfo.systemUptime)
        if cache.count > Self.maxCachedPlayers {
            let overflow = cache.count - Self.maxCachedPlayers
            let oldestKeys = cache
                .sorted { $0.value.lastUsedAt < $1.value.lastUsedAt }
                .prefix(overflow)
                .map(\.key)
            for oldKey in oldestKeys where oldKey != key {
                cache[oldKey]?.player.stop()
                cache.removeValue(forKey: oldKey)
            }
        }
        lock.unlock()

        return player
    }
}
