import AppKit
import Darwin
import Foundation
import SwiftUI

// MARK: - Memory Pressure Level

public enum MemoryPressureLevel: Int, CaseIterable, Equatable, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4

    public var label: String {
        switch self {
        case .normal:
            return "正常"
        case .warning:
            return "警告"
        case .critical:
            return "危急"
        }
    }

    public var badgeText: String {
        "内存压力：\(label)"
    }

    public var semanticColor: Color {
        switch self {
        case .normal:
            return DesignTokens.SemanticColor.normal
        case .warning:
            return DesignTokens.SemanticColor.warning
        case .critical:
            return DesignTokens.SemanticColor.danger
        }
    }

    public static func evaluate(kernelLevel: Int32, usagePercent: Double) -> MemoryPressureLevel {
        let clampedUsage = usagePercent.isFinite ? min(max(usagePercent, 0.0), 100.0) : 0.0

        if kernelLevel >= 4 || clampedUsage >= 90.0 {
            return .critical
        }

        if kernelLevel == 2 || clampedUsage >= 78.0 {
            return .warning
        }

        return .normal
    }
}

// MARK: - GPU Temperature Source & Engine Kind

public enum GPUTemperatureSource: String, Equatable, Sendable {
    case dedicated = "GPU 独立"
    case socShared = "SoC 同源"
    case unavailable = "未就绪"
}

public enum TemperatureEngineKind: String, Equatable, Sendable {
    case smc = "AppleSMC"
    case iohid = "IOHID"
    case hybrid = "SMC + IOHID"
    case none = "未就绪"
}

// MARK: - CPU Load Ticks & Differential Calculation

public struct CPULoadTicks: Equatable, Sendable {
    public let user: UInt64
    public let system: UInt64
    public let idle: UInt64
    public let nice: UInt64

    public init(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64) {
        self.user = user
        self.system = system
        self.idle = idle
        self.nice = nice
    }

    public var busy: UInt64 {
        user &+ system &+ nice
    }

    public var total: UInt64 {
        busy &+ idle
    }

    /// Cumulative active percentage since boot (used only as an emergency fallback if a zero-delta interval occurs).
    public var cumulativeBusyPercent: Double {
        let t = total
        guard t > 0 else { return 0.0 }
        return min(100.0, max(0.0, Double(busy) / Double(t) * 100.0))
    }

    public func deltaUsage(since previous: CPULoadTicks) -> CPULoadDelta? {
        guard let dUser = Self.counterDelta(current: user, previous: previous.user),
              let dSystem = Self.counterDelta(current: system, previous: previous.system),
              let dIdle = Self.counterDelta(current: idle, previous: previous.idle),
              let dNice = Self.counterDelta(current: nice, previous: previous.nice) else {
            return nil
        }

        let totalDelta = dUser &+ dSystem &+ dIdle &+ dNice
        guard totalDelta > 0 else { return nil }

        let activeUser = dUser &+ dNice
        let activeBusy = activeUser &+ dSystem

        let userPct = min(100.0, max(0.0, Double(activeUser) / Double(totalDelta) * 100.0))
        let sysPct = min(100.0, max(0.0, Double(dSystem) / Double(totalDelta) * 100.0))
        let totalPct = min(100.0, max(0.0, Double(activeBusy) / Double(totalDelta) * 100.0))

        return CPULoadDelta(
            totalPercent: totalPct,
            userPercent: userPct,
            systemPercent: sysPct
        )
    }

    public static func aggregateDelta(
        currentCores: [CPULoadTicks],
        previousCores: [CPULoadTicks]
    ) -> (overall: CPULoadDelta, perCorePercents: [Double])? {
        guard !currentCores.isEmpty, currentCores.count == previousCores.count else {
            return nil
        }

        var sumUser: UInt64 = 0
        var sumSystem: UInt64 = 0
        var sumIdle: UInt64 = 0
        var sumNice: UInt64 = 0
        var corePercents: [Double] = []
        corePercents.reserveCapacity(currentCores.count)

        for (curr, prev) in zip(currentCores, previousCores) {
            guard let delta = curr.deltaUsage(since: prev),
                  let dUser = counterDelta(current: curr.user, previous: prev.user),
                  let dSystem = counterDelta(current: curr.system, previous: prev.system),
                  let dIdle = counterDelta(current: curr.idle, previous: prev.idle),
                  let dNice = counterDelta(current: curr.nice, previous: prev.nice) else {
                return nil
            }
            sumUser &+= dUser
            sumSystem &+= dSystem
            sumIdle &+= dIdle
            sumNice &+= dNice
            corePercents.append(delta.totalPercent)
        }

        let totalDelta = sumUser &+ sumSystem &+ sumIdle &+ sumNice
        guard totalDelta > 0 else { return nil }

        let activeUser = sumUser &+ sumNice
        let activeBusy = activeUser &+ sumSystem

        let overall = CPULoadDelta(
            totalPercent: min(100.0, max(0.0, Double(activeBusy) / Double(totalDelta) * 100.0)),
            userPercent: min(100.0, max(0.0, Double(activeUser) / Double(totalDelta) * 100.0)),
            systemPercent: min(100.0, max(0.0, Double(sumSystem) / Double(totalDelta) * 100.0))
        )

        return (overall, corePercents)
    }

    private static func counterDelta(current: UInt64, previous: UInt64) -> UInt64? {
        if current >= previous {
            return current - previous
        }
        // Handle 32-bit unsigned rollover from Mach integer_t counters
        let max32 = UInt64(UInt32.max)
        if previous <= max32, current <= max32, (previous - current) > (max32 / 2) {
            return (max32 - previous) + current + 1
        }
        return nil
    }
}

public struct CPULoadDelta: Equatable, Sendable {
    public let totalPercent: Double
    public let userPercent: Double
    public let systemPercent: Double

    public init(totalPercent: Double, userPercent: Double, systemPercent: Double) {
        self.totalPercent = totalPercent
        self.userPercent = userPercent
        self.systemPercent = systemPercent
    }
}

// MARK: - Ring Buffer (30-Sample History Queue)

public struct MetricRingBuffer<Element: Sendable>: Equatable, Sendable where Element: Equatable {
    public static var defaultCapacity: Int { 30 }

    public let capacity: Int
    private var storage: [Element] = []

    public init(capacity: Int = MetricRingBuffer.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public mutating func append(_ element: Element) {
        storage.append(element)
        if storage.count > capacity {
            storage.removeFirst(storage.count - capacity)
        }
    }

    public mutating func clear() {
        storage.removeAll(keepingCapacity: false)
    }

    public var values: [Element] {
        storage
    }

    public var count: Int {
        storage.count
    }

    public var isEmpty: Bool {
        storage.isEmpty
    }

    public var latest: Element? {
        storage.last
    }
}

public extension MetricRingBuffer where Element == Double {
    var minimum: Double? {
        storage.min()
    }

    var peak: Double? {
        storage.max()
    }
}

// MARK: - Top Process Items (CPU & Memory)

public struct TopProcessItem: Identifiable, Equatable, Sendable {
    public let pid: pid_t
    public let name: String
    public let cpuPercent: Double

    public var id: pid_t { pid }

    public init(pid: pid_t, name: String, cpuPercent: Double) {
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
    }
}

public struct TopMemoryProcessItem: Identifiable, Equatable, Sendable {
    public let name: String
    public let memoryBytes: UInt64

    public var id: String { name }

    public init(name: String, memoryBytes: UInt64) {
        self.name = name
        self.memoryBytes = memoryBytes
    }
}

// MARK: - System Metrics Snapshot

public struct SystemMetricsSnapshot: Equatable, Sendable {
    private static let bytesPerGB: Double = 1_073_741_824.0

    public var cpuUsagePercent: Double = 0.0
    public var cpuUserPercent: Double = 0.0
    public var cpuSystemPercent: Double = 0.0
    public var cpuCoreUsages: [Double] = []
    public var performanceCoreCount: Int = 0
    public var efficiencyCoreCount: Int = 0
    public var topProcesses: [TopProcessItem] = []
    public var topMemoryProcesses: [TopMemoryProcessItem] = []

    public var gpuModelName: String = "Apple GPU"
    public var gpuUsagePercent: Double = 0.0
    public var gpuRendererPercent: Double? = nil
    public var gpuTilerPercent: Double? = nil

    public var cpuTemperatureCelsius: Double? = nil
    public var gpuTemperatureCelsius: Double? = nil
    public var gpuTemperatureSource: GPUTemperatureSource = .unavailable
    public var temperatureEngine: TemperatureEngineKind = .none

    public var memoryUsedBytes: UInt64 = 0
    public var memoryAppBytes: UInt64 = 0
    public var memoryWiredBytes: UInt64 = 0
    public var memoryCompressedBytes: UInt64 = 0
    public var memoryCachedBytes: UInt64 = 0
    public var memoryTotalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    public var memoryUsagePercent: Double = 0.0
    public var memoryPressure: MemoryPressureLevel = .normal

    public var cpuHistory: [Double] = []
    public var gpuHistory: [Double] = []
    public var memoryHistory: [Double] = []
    public var temperatureHistory: [Double] = []

    public var sampledAt: Date = Date()

    public var memoryUsedGB: Double { Double(memoryUsedBytes) / Self.bytesPerGB }
    public var memoryTotalGB: Double { Double(memoryTotalBytes) / Self.bytesPerGB }
    public var memoryAppGB: Double { Double(memoryAppBytes) / Self.bytesPerGB }
    public var memoryWiredGB: Double { Double(memoryWiredBytes) / Self.bytesPerGB }
    public var memoryCompressedGB: Double { Double(memoryCompressedBytes) / Self.bytesPerGB }

    public func toMenuBarSnapshot() -> MenuBarMetricsSnapshot {
        MenuBarMetricsSnapshot(
            cpuUsagePercent: cpuUsagePercent,
            gpuUsagePercent: gpuUsagePercent,
            socTemperatureCelsius: cpuTemperatureCelsius ?? gpuTemperatureCelsius,
            memoryUsagePercent: memoryUsagePercent,
            memoryUsedGB: memoryUsedGB,
            memoryTotalGB: memoryTotalGB,
            memoryPressureLevel: memoryPressure
        )
    }
}

// MARK: - Formatting Utilities

public enum SystemMonitorFormatter {
    public static func formatPercentage(_ percent: Double) -> String {
        guard percent.isFinite else { return "0%" }
        let clamped = min(100.0, max(0.0, percent))
        return String(format: "%d%%", Int(clamped.rounded()))
    }

    public static func formatPrecisePercentage(_ percent: Double) -> String {
        guard percent.isFinite else { return "0.0%" }
        let clamped = min(100.0, max(0.0, percent))
        return String(format: "%.1f%%", clamped)
    }

    public static func formatTemperature(_ celsius: Double?) -> String {
        guard let celsius, celsius.isFinite, celsius >= 10.0, celsius <= 130.0 else {
            return "--°C"
        }
        return String(format: "%d°C", Int(celsius.rounded()))
    }

    public static func formatGPUTemperatureBadge(
        celsius: Double?,
        source: GPUTemperatureSource
    ) -> String {
        let tempText = formatTemperature(celsius)
        guard celsius != nil else { return "SoC 未就绪" }
        switch source {
        case .dedicated:
            return tempText
        case .socShared:
            return "\(tempText) · SoC 同源"
        case .unavailable:
            return tempText
        }
    }

    public static func formatMemoryPair(usedBytes: UInt64, totalBytes: UInt64) -> String {
        let usedGB = Double(usedBytes) / 1_073_741_824.0
        let totalGB = Double(totalBytes) / 1_073_741_824.0
        return String(format: "%.1f / %.1f GB", usedGB, totalGB)
    }

    public static func formatMemoryFootprint(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824.0
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = max(1, Int((Double(bytes) / 1_048_576.0).rounded()))
        return "\(mb) MB"
    }

    public static func formatCoreTopology(totalCores: Int, performanceCores: Int, efficiencyCores: Int) -> String {
        if performanceCores > 0 && efficiencyCores > 0 {
            return "\(totalCores) 核 (\(performanceCores)P + \(efficiencyCores)E)"
        }
        return "\(max(1, totalCores)) 核心"
    }
}
