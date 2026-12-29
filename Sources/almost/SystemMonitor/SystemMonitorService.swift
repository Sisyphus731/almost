import AppKit
import Combine
import Darwin
import Foundation
import IOKit
import Metal

public final class SystemMonitorService: ObservableObject {
    public static let shared = SystemMonitorService()

    @Published public private(set) var snapshot: SystemMetricsSnapshot
    @Published public private(set) var isRunning: Bool = false

    private let featureToggles: FeatureToggles
    private let samplingQueue = DispatchQueue(label: "com.sisyphus731.almost.system-monitor", qos: .utility)
    private let stateLock = NSLock()

    private var timer: DispatchSourceTimer?
    private var currentIntervalSeconds: Double = 2.0
    private var cancellables = Set<AnyCancellable>()

    // Sensor & delta state (protected by stateLock)
    private let temperatureSampler = TemperatureSampler()
    private var previousCoreTicks: [CPULoadTicks]?
    private var previousProcessTimes: (timestamp: TimeInterval, nanosecondsByPid: [pid_t: UInt64])?
    private var topProcessesDemandSources: Set<String> = []

    /// Whether at least one visible UI surface (expanded menu bar panel or Settings Monitor tab)
    /// currently displays Top CPU Processes. When `false`, background timer ticks skip the expensive
    /// 600+ process `proc_pid_rusage` enumeration to keep standby CPU near 0%.
    public var isTopProcessesSamplingEnabled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return !topProcessesDemandSources.isEmpty
    }

    public func setTopProcessesSamplingDemand(source: String, active: Bool) {
        stateLock.lock()
        let wasActive = !topProcessesDemandSources.isEmpty
        if active {
            topProcessesDemandSources.insert(source)
        } else {
            topProcessesDemandSources.remove(source)
            if topProcessesDemandSources.isEmpty {
                previousProcessTimes = nil
            }
        }
        let isNowActive = !topProcessesDemandSources.isEmpty
        let running = (timer != nil)
        stateLock.unlock()

        if !wasActive && isNowActive && running && featureToggles.isSystemMonitorEnabled {
            requestImmediateTopProcessesSample()
        }
    }

    public func requestImmediateTopProcessesSample() {
        guard featureToggles.isSystemMonitorEnabled else { return }
        samplingQueue.async { [weak self] in
            guard let self, self.featureToggles.isSystemMonitorEnabled else { return }
            _ = self.sampleNow(includeTopProcesses: true)
        }
    }

    private var cpuHistoryBuffer = MetricRingBuffer<Double>(capacity: 30)
    private var gpuHistoryBuffer = MetricRingBuffer<Double>(capacity: 30)
    private var memoryHistoryBuffer = MetricRingBuffer<Double>(capacity: 30)
    private var temperatureHistoryBuffer = MetricRingBuffer<Double>(capacity: 30)

    public let gpuModelName: String
    public let performanceCoreCount: Int
    public let efficiencyCoreCount: Int

    public init(
        featureToggles: FeatureToggles = .shared,
        autoBindLifecycle: Bool = true
    ) {
        self.featureToggles = featureToggles
        let detectedGPU = Self.detectGPUModelName()
        let topology = Self.detectCoreTopology()
        self.gpuModelName = detectedGPU
        self.performanceCoreCount = topology.performance
        self.efficiencyCoreCount = topology.efficiency
        self.currentIntervalSeconds = FeatureToggles.sanitizeMonitorRefreshInterval(featureToggles.monitorRefreshInterval)

        self.snapshot = SystemMetricsSnapshot(
            performanceCoreCount: topology.performance,
            efficiencyCoreCount: topology.efficiency,
            gpuModelName: detectedGPU
        )

        if autoBindLifecycle {
            bindFeatureToggles()
        }
    }

    deinit {
        stopMonitoring()
    }

    // MARK: - Lifecycle & Zero-Overhead Teardown

    private func bindFeatureToggles() {
        featureToggles.$isSystemMonitorEnabled
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    self.startMonitoring()
                } else {
                    self.stopMonitoring()
                }
            }
            .store(in: &cancellables)

        featureToggles.$monitorRefreshInterval
            .map { FeatureToggles.sanitizeMonitorRefreshInterval($0) }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newInterval in
                guard let self else { return }
                self.updateRefreshInterval(newInterval)
            }
            .store(in: &cancellables)
    }

    public func startMonitoring() {
        guard featureToggles.isSystemMonitorEnabled else {
            stopMonitoring()
            return
        }

        stateLock.lock()
        let alreadyRunning = (timer != nil)
        currentIntervalSeconds = FeatureToggles.sanitizeMonitorRefreshInterval(featureToggles.monitorRefreshInterval)
        stateLock.unlock()

        if alreadyRunning {
            return
        }

        rebuildTimer(interval: currentIntervalSeconds)
        isRunning = true
    }

    public func stopMonitoring() {
        stateLock.lock()
        timer?.cancel()
        timer = nil
        previousCoreTicks = nil
        previousProcessTimes = nil
        cpuHistoryBuffer.clear()
        gpuHistoryBuffer.clear()
        memoryHistoryBuffer.clear()
        temperatureHistoryBuffer.clear()
        stateLock.unlock()

        temperatureSampler.releaseResources()
        isRunning = false
        if Thread.isMainThread {
            featureToggles.resetCoolCalmStreak()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.featureToggles.resetCoolCalmStreak()
            }
        }
    }

    public func updateRefreshInterval(_ seconds: Double) {
        let clamped = min(max(seconds, 1.0), 10.0)
        stateLock.lock()
        let changed = abs(currentIntervalSeconds - clamped) > 0.01
        currentIntervalSeconds = clamped
        let hasTimer = (timer != nil)
        stateLock.unlock()

        if changed && hasTimer && featureToggles.isSystemMonitorEnabled {
            rebuildTimer(interval: clamped)
        }
    }

    private func rebuildTimer(interval: Double) {
        stateLock.lock()
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: samplingQueue)
        let clamped = min(max(interval, 1.0), 10.0)
        source.schedule(
            deadline: .now(),
            repeating: .milliseconds(Int(clamped * 1000.0)),
            leeway: .milliseconds(120)
        )
        source.setEventHandler { [weak self] in
            guard let self, self.featureToggles.isSystemMonitorEnabled else { return }
            _ = self.sampleNow(includeTopProcesses: self.isTopProcessesSamplingEnabled)
        }
        timer = source
        stateLock.unlock()
        source.resume()
    }

    // MARK: - Synchronous & Asynchronous Sampling

    @discardableResult
    public func sampleNow(includeTopProcesses: Bool = true) -> SystemMetricsSnapshot {
        stateLock.lock()
        let needsCorePriming = (previousCoreTicks == nil)
        let needsProcessPriming = includeTopProcesses && (previousProcessTimes == nil)
        if needsCorePriming {
            previousCoreTicks = Self.readProcessorCoreTicks()
        }
        if needsProcessPriming {
            previousProcessTimes = (
                timestamp: ProcessInfo.processInfo.systemUptime,
                nanosecondsByPid: Self.readProcessCPUNanoseconds()
            )
        }
        if !includeTopProcesses {
            previousProcessTimes = nil
        }
        stateLock.unlock()

        if needsCorePriming || needsProcessPriming {
            // Brief 45ms micro-window so the very first sample produces a true differential CPU reading.
            usleep(45_000)
        }

        let currentCoreTicks = Self.readProcessorCoreTicks()
        let nowUptime = ProcessInfo.processInfo.systemUptime
        let currentProcSamples: [pid_t: ProcessResourceSample]? = includeTopProcesses
            ? Self.readProcessResourceSamples()
            : nil

        let gpuSample = Self.readGPUUtilization()
        let tempSample = temperatureSampler.sample()
        let memSample = Self.readMemoryTelemetry()

        stateLock.lock()
        var cpuTotalPercent: Double = 0.0
        var cpuUserPercent: Double = 0.0
        var cpuSystemPercent: Double = 0.0
        var perCorePercents: [Double] = []

        if let prevTicks = previousCoreTicks,
           let delta = CPULoadTicks.aggregateDelta(currentCores: currentCoreTicks, previousCores: prevTicks),
           delta.overall.totalPercent > 0.0 {
            cpuTotalPercent = delta.overall.totalPercent
            cpuUserPercent = delta.overall.userPercent
            cpuSystemPercent = delta.overall.systemPercent
            perCorePercents = delta.perCorePercents
        } else if !currentCoreTicks.isEmpty {
            // Fallback if no ticks advanced during a sub-millisecond window: compute cumulative active ratio
            let sumUser = currentCoreTicks.reduce(UInt64(0)) { $0 &+ $1.user &+ $1.nice }
            let sumSys = currentCoreTicks.reduce(UInt64(0)) { $0 &+ $1.system }
            let sumTotal = currentCoreTicks.reduce(UInt64(0)) { $0 &+ $1.total }
            if sumTotal > 0 {
                cpuUserPercent = Double(sumUser) / Double(sumTotal) * 100.0
                cpuSystemPercent = Double(sumSys) / Double(sumTotal) * 100.0
                cpuTotalPercent = min(100.0, max(0.1, cpuUserPercent + cpuSystemPercent))
            }
            perCorePercents = currentCoreTicks.map { $0.cumulativeBusyPercent }
        }
        previousCoreTicks = currentCoreTicks

        var topProcs: [TopProcessItem] = []
        var topMemProcs: [TopMemoryProcessItem] = []
        if includeTopProcesses, let currentProcSamples {
            let currentProcTimes = currentProcSamples.mapValues(\.cpuNanoseconds)
            if let prevProc = previousProcessTimes, nowUptime > prevProc.timestamp {
                let elapsedSeconds = nowUptime - prevProc.timestamp
                topProcs = Self.computeTopProcesses(
                    currentNanoseconds: currentProcTimes,
                    previousNanoseconds: prevProc.nanosecondsByPid,
                    elapsedSeconds: elapsedSeconds,
                    limit: 3
                )
            }
            topMemProcs = Self.computeTopMemoryProcesses(samples: currentProcSamples, limit: 2)
            previousProcessTimes = (timestamp: nowUptime, nanosecondsByPid: currentProcTimes)
        } else {
            previousProcessTimes = nil
        }

        cpuHistoryBuffer.append(cpuTotalPercent)
        gpuHistoryBuffer.append(gpuSample.deviceUtilizationPercent)
        memoryHistoryBuffer.append(memSample.usagePercent)
        if let temp = tempSample.cpuCelsius ?? tempSample.gpuCelsius {
            temperatureHistoryBuffer.append(temp)
        }

        let cpuHist = cpuHistoryBuffer.values
        let gpuHist = gpuHistoryBuffer.values
        let memHist = memoryHistoryBuffer.values
        let tempHist = temperatureHistoryBuffer.values
        stateLock.unlock()

        let nextSnapshot = SystemMetricsSnapshot(
            cpuUsagePercent: cpuTotalPercent,
            cpuUserPercent: cpuUserPercent,
            cpuSystemPercent: cpuSystemPercent,
            cpuCoreUsages: perCorePercents,
            performanceCoreCount: performanceCoreCount,
            efficiencyCoreCount: efficiencyCoreCount,
            topProcesses: topProcs,
            topMemoryProcesses: topMemProcs,
            gpuModelName: gpuModelName,
            gpuUsagePercent: gpuSample.deviceUtilizationPercent,
            gpuRendererPercent: gpuSample.rendererUtilizationPercent,
            gpuTilerPercent: gpuSample.tilerUtilizationPercent,
            cpuTemperatureCelsius: tempSample.cpuCelsius,
            gpuTemperatureCelsius: tempSample.gpuCelsius,
            gpuTemperatureSource: tempSample.gpuSource,
            temperatureEngine: tempSample.engine,
            memoryUsedBytes: memSample.usedBytes,
            memoryAppBytes: memSample.appBytes,
            memoryWiredBytes: memSample.wiredBytes,
            memoryCompressedBytes: memSample.compressedBytes,
            memoryCachedBytes: memSample.cachedBytes,
            memoryTotalBytes: memSample.totalBytes,
            memoryUsagePercent: memSample.usagePercent,
            memoryPressure: memSample.pressure,
            cpuHistory: cpuHist,
            gpuHistory: gpuHist,
            memoryHistory: memHist,
            temperatureHistory: tempHist,
            sampledAt: Date()
        )

        let applySnapshotAndTelemetry: () -> Void = { [weak self] in
            guard let self else { return }
            self.snapshot = nextSnapshot
            self.featureToggles.processSystemMonitorTelemetry(
                temperatureCelsius: nextSnapshot.cpuTemperatureCelsius ?? nextSnapshot.gpuTemperatureCelsius,
                memoryPressure: nextSnapshot.memoryPressure
            )
        }
        if Thread.isMainThread {
            applySnapshotAndTelemetry()
        } else {
            DispatchQueue.main.async(execute: applySnapshotAndTelemetry)
        }

        return nextSnapshot
    }

}
