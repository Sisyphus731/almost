import AppKit
import os

enum ScreenshotLatencyTrace {
    private static let logger = Logger(subsystem: "com.sisyphus731.almost", category: "screenshot-latency")
    private static let lock = NSLock()
    private static var origin: CFTimeInterval?
    private static var marks: [(String, CFTimeInterval)] = []

    static func begin(eventTime: CFTimeInterval) {
        lock.lock()
        origin = eventTime
        marks = [("handler", CACurrentMediaTime())]
        lock.unlock()
    }

    static func mark(_ name: String) {
        let now = CACurrentMediaTime()
        lock.lock()
        if origin != nil { marks.append((name, now)) }
        lock.unlock()
    }

    static func finish(_ name: String) {
        mark(name)
        lock.lock()
        guard let start = origin else {
            lock.unlock()
            return
        }
        let line = marks.map { "\($0.0)=\(String(format: "%.1f", ($0.1 - start) * 1000))" }.joined(separator: " ")
        origin = nil
        marks = []
        lock.unlock()
        logger.notice("latency_ms \(line, privacy: .public)")
    }
}

final class ScreenshotFirstFrameProbe: NSObject {
    private var link: CADisplayLink?

    func arm(on view: NSView) {
        link?.invalidate()
        let link = view.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        link.invalidate()
        self.link = nil
        ScreenshotLatencyTrace.finish("vsync")
    }
}
