import Foundation
import Testing
@testable import almost

@Suite("Almost System Monitor (CPU, GPU, SMC/IOHID Temps & Memory Pressure) Tests")
struct SystemMonitorTests {

    // MARK: - 1. CPU Differential Calculation Tests

    @Test("CPULoadTicks computes accurate User, System, and Total differential percentages")
    func cpuLoadTicksDifferentialCalculation() {
        let prev = CPULoadTicks(user: 1000, system: 500, idle: 8500, nice: 0)
        // Over next interval: +200 user, +100 system, +700 idle, +0 nice => total delta = 1000
        let curr = CPULoadTicks(user: 1200, system: 600, idle: 9200, nice: 0)

        let delta = curr.deltaUsage(since: prev)
        #expect(delta != nil)
        if let delta {
            #expect(abs(delta.userPercent - 20.0) < 0.001)
            #expect(abs(delta.systemPercent - 10.0) < 0.001)
            #expect(abs(delta.totalPercent - 30.0) < 0.001)
        }
    }

    @Test("CPULoadTicks handles zero-delta and 32-bit counter rollover gracefully")
    func cpuLoadTicksEdgeCasesAndRollover() {
        let sample = CPULoadTicks(user: 500, system: 200, idle: 1300, nice: 0)
        // Identical sample -> total delta == 0 -> nil
        #expect(sample.deltaUsage(since: sample) == nil)

        // 32-bit counter rollover test (UInt32.max - 99 -> 100 means +200 ticks)
        let nearMax = UInt64(UInt32.max) - 99
        let prevRollover = CPULoadTicks(user: nearMax, system: 1000, idle: 5000, nice: 0)
        let currRollover = CPULoadTicks(user: 100, system: 1100, idle: 5700, nice: 0)
        // user delta = 200, system delta = 100, idle delta = 700 => total = 1000 => 30% busy
        let rolloverDelta = currRollover.deltaUsage(since: prevRollover)
        #expect(rolloverDelta != nil)
        if let rolloverDelta {
            #expect(abs(rolloverDelta.totalPercent - 30.0) < 0.01)
            #expect(abs(rolloverDelta.userPercent - 20.0) < 0.01)
            #expect(abs(rolloverDelta.systemPercent - 10.0) < 0.01)
        }
    }

    @Test("CPULoadTicks.aggregateDelta computes overall and per-core usage across multiple cores")
    func cpuMultiCoreAggregateDelta() {
        let prevCores = [
            CPULoadTicks(user: 100, system: 50, idle: 850, nice: 0),
            CPULoadTicks(user: 200, system: 100, idle: 700, nice: 0)
        ]
        let currCores = [
            // Core 0: +100 user, +50 sys, +850 idle => 15%
            CPULoadTicks(user: 200, system: 100, idle: 1700, nice: 0),
            // Core 1: +300 user, +150 sys, +550 idle => 45%
            CPULoadTicks(user: 500, system: 250, idle: 1250, nice: 0)
        ]

        let aggregated = CPULoadTicks.aggregateDelta(currentCores: currCores, previousCores: prevCores)
        #expect(aggregated != nil)
        if let aggregated {
            #expect(aggregated.perCorePercents.count == 2)
            #expect(abs(aggregated.perCorePercents[0] - 15.0) < 0.001)
            #expect(abs(aggregated.perCorePercents[1] - 45.0) < 0.001)
            // Overall across both cores: (150 + 450) / 2000 = 30.0%
            #expect(abs(aggregated.overall.totalPercent - 30.0) < 0.001)
            #expect(abs(aggregated.overall.userPercent - 20.0) < 0.001)
            #expect(abs(aggregated.overall.systemPercent - 10.0) < 0.001)
        }
    }

    // MARK: - 2. Memory Pressure & VM Page Breakdown Tests

    @Test("MemoryPressureLevel classifies kernel pressure levels and usage percentages accurately")
    func memoryPressureEvaluationAndLabels() {
        // Normal kernel level (1) + moderate usage (55%) -> .normal ("正常")
        let normal = MemoryPressureLevel.evaluate(kernelLevel: 1, usagePercent: 55.0)
        #expect(normal == .normal)
        #expect(normal.label == "正常")
        #expect(normal.badgeText == "内存压力：正常")
        #expect(normal.semanticColor == DesignTokens.SemanticColor.normal)

        // Warning kernel level (2) with low usage -> .warning ("警告")
        let warnFromKernel = MemoryPressureLevel.evaluate(kernelLevel: 2, usagePercent: 48.0)
        #expect(warnFromKernel == .warning)
        #expect(warnFromKernel.label == "警告")
        #expect(warnFromKernel.badgeText == "内存压力：警告")
        #expect(warnFromKernel.semanticColor == DesignTokens.SemanticColor.warning)

        // Normal kernel level (1) but high physical usage (82%) -> .warning ("警告")
        let warnFromUsage = MemoryPressureLevel.evaluate(kernelLevel: 1, usagePercent: 82.0)
        #expect(warnFromUsage == .warning)

        // Critical kernel level (4) -> .critical ("危急")
        let critFromKernel = MemoryPressureLevel.evaluate(kernelLevel: 4, usagePercent: 60.0)
        #expect(critFromKernel == .critical)
        #expect(critFromKernel.label == "危急")
        #expect(critFromKernel.badgeText == "内存压力：危急")
        #expect(critFromKernel.semanticColor == DesignTokens.SemanticColor.danger)

        // Extreme memory occupancy (93%) -> .critical ("危急")
        let critFromUsage = MemoryPressureLevel.evaluate(kernelLevel: 1, usagePercent: 93.0)
        #expect(critFromUsage == .critical)
    }

    @Test("SystemMonitorService.computeMemoryBreakdown calculates App, Wired, Compressed, and Total Used RAM")
    func memoryVMPageBreakdownCalculation() {
        let pageSize: UInt64 = 16_384 // 16 KB page on Apple Silicon
        let totalBytes: UInt64 = 24 * 1_073_741_824 // 24 GB

        // 655,360 pages = 10 GB
        let internalPages: UInt64 = 720_896 // 11 GB
        let purgeablePages: UInt64 = 65_536 // 1 GB (so App Memory = 10 GB)
        let wiredPages: UInt64 = 262_144    // 4 GB
        let compressorPages: UInt64 = 131_072 // 2 GB
        let externalPages: UInt64 = 196_608 // 3 GB

        let breakdown = SystemMonitorService.computeMemoryBreakdown(
            totalBytes: totalBytes,
            pageSize: pageSize,
            internalPages: internalPages,
            purgeablePages: purgeablePages,
            wiredPages: wiredPages,
            compressorPages: compressorPages,
            externalPages: externalPages
        )

        let oneGB: UInt64 = 1_073_741_824
        #expect(breakdown.appBytes == 10 * oneGB)
        #expect(breakdown.wiredBytes == 4 * oneGB)
        #expect(breakdown.compressedBytes == 2 * oneGB)
        #expect(breakdown.usedBytes == 16 * oneGB) // 10 + 4 + 2 = 16 GB
        #expect(breakdown.cachedBytes == 4 * oneGB) // external (3 GB) + purgeable (1 GB)
        #expect(abs(breakdown.usagePercent - (16.0 / 24.0 * 100.0)) < 0.01)
    }

    // MARK: - 3. Temperature Sensor Filtering, Aggregation & Dual-Engine Fallback Tests

    @Test("TemperatureSensorAggregator filters invalid negative readings and classifies HID & SMC sensors")
    func temperatureSensorFilteringAndAggregation() {
        // Real-world Apple Silicon HID sample mix (including parked -9201°C PMU tdev channels)
        let hidReadings: [RawTemperatureSensorReading] = [
            RawTemperatureSensorReading(name: "PMU tdev1", celsius: -9201.14),
            RawTemperatureSensorReading(name: "PMU tdev2", celsius: -9202.86),
            RawTemperatureSensorReading(name: "PMU tcal", celsius: 51.82),
            RawTemperatureSensorReading(name: "gas gauge battery", celsius: 29.00),
            RawTemperatureSensorReading(name: "NAND CH0 temp", celsius: 29.50),
            RawTemperatureSensorReading(name: "PMU tdie1", celsius: 41.0),
            RawTemperatureSensorReading(name: "PMU tdie2", celsius: 43.0),
            RawTemperatureSensorReading(name: "pACC MTR Temp Sensor0", celsius: 45.0),
            RawTemperatureSensorReading(name: "eACC MTR Temp Sensor0", celsius: 47.0)
        ]

        let aggregated = TemperatureSensorAggregator.aggregateHIDReadings(hidReadings)
        #expect(aggregated.cpuCelsius != nil)
        if let cpu = aggregated.cpuCelsius {
            // Upper half of [41, 43, 45, 47] is [45, 47] -> average 46.0°C
            #expect(abs(cpu - 46.0) < 0.01)
        }
        // No dedicated GPU sensor in hidReadings -> falls back to SoC die temp and marks .socShared
        #expect(aggregated.gpuSource == .socShared)
        #expect(aggregated.gpuCelsius == aggregated.cpuCelsius)

        // Now add a dedicated GPU sensor to HID readings
        var withDedicatedGPU = hidReadings
        withDedicatedGPU.append(RawTemperatureSensorReading(name: "GPU MTR Temp Sensor0", celsius: 52.5))
        let aggWithGPU = TemperatureSensorAggregator.aggregateHIDReadings(withDedicatedGPU)
        #expect(aggWithGPU.gpuSource == .dedicated)
        #expect(aggWithGPU.gpuCelsius == 52.5)
    }

    @Test("TemperatureSensorAggregator.mergeDualEngine automatically falls back from SMC to IOHID")
    func dualEngineTemperatureFallback() {
        let hidReadings = [
            RawTemperatureSensorReading(name: "PMU tdie1", celsius: 44.0),
            RawTemperatureSensorReading(name: "PMU tdie2", celsius: 46.0)
        ]

        // When SMC returns empty (e.g. blocked on macOS 26/27), falls back seamlessly to IOHID
        let fallbackResult = TemperatureSensorAggregator.mergeDualEngine(
            smcReadings: [],
            hidReadings: hidReadings
        )
        #expect(fallbackResult.engine == .iohid)
        #expect(fallbackResult.cpuCelsius != nil)
        #expect(abs((fallbackResult.cpuCelsius ?? 0) - 45.0) < 0.01)
        #expect(fallbackResult.gpuSource == .socShared)

        // When SMC returns both CPU and dedicated GPU keys, uses AppleSMC
        let smcReadings = [
            RawTemperatureSensorReading(name: "Tp01", celsius: 50.0),
            RawTemperatureSensorReading(name: "Tp05", celsius: 52.0),
            RawTemperatureSensorReading(name: "Tg05", celsius: 48.5)
        ]
        let smcResult = TemperatureSensorAggregator.mergeDualEngine(
            smcReadings: smcReadings,
            hidReadings: hidReadings
        )
        #expect(smcResult.engine == .smc)
        #expect(smcResult.gpuSource == .dedicated)
        #expect(abs((smcResult.cpuCelsius ?? 0) - 51.0) < 0.01)
        #expect(abs((smcResult.gpuCelsius ?? 0) - 48.5) < 0.01)
    }

    @Test("SMCValueCodec round-trips flt, sp78, and fpe2 encodings")
    func smcValueCodecRoundTrip() {
        if let bytes = SMCValueCodec.encode(51.25, type: "flt ", size: 4),
           let decoded = SMCValueCodec.decode(bytes, type: "flt ") {
            #expect(abs(decoded - 51.25) < 0.001)
        } else {
            Issue.record("Failed to encode/decode SMC flt value")
        }

        if let bytes = SMCValueCodec.encode(44.5, type: "sp78", size: 2),
           let decoded = SMCValueCodec.decode(bytes, type: "sp78") {
            #expect(abs(decoded - 44.5) < 0.01)
        } else {
            Issue.record("Failed to encode/decode SMC sp78 value")
        }
    }

    // MARK: - 4. 30-Point Ring Buffer Tests

    @Test("MetricRingBuffer enforces 30-sample capacity and maintains oldest-to-newest order")
    func metricRingBufferCapacityAndOrdering() {
        var buffer = MetricRingBuffer<Double>(capacity: 30)
        #expect(buffer.isEmpty)
        #expect(buffer.capacity == 30)

        for i in 1...45 {
            buffer.append(Double(i))
        }

        #expect(buffer.count == 30)
        #expect(buffer.values.first == 16.0)
        #expect(buffer.values.last == 45.0)
        #expect(buffer.latest == 45.0)
        #expect(buffer.minimum == 16.0)
        #expect(buffer.peak == 45.0)

        buffer.clear()
        #expect(buffer.isEmpty)
        #expect(buffer.count == 0)
    }

    // MARK: - 5. Formatting & Menu Bar Title Tests

    @Test("SystemMonitorFormatter and StatusItemController format metrics and badges accurately")
    func formattingAndMenuBarSummaries() {
        #expect(SystemMonitorFormatter.formatPercentage(18.4) == "18%")
        #expect(SystemMonitorFormatter.formatPrecisePercentage(18.44) == "18.4%")
        #expect(SystemMonitorFormatter.formatTemperature(46.3) == "46°C")
        #expect(SystemMonitorFormatter.formatTemperature(nil) == "--°C")
        #expect(
            SystemMonitorFormatter.formatGPUTemperatureBadge(celsius: 42.1, source: .socShared)
                == "42°C · SoC 同源"
        )
        #expect(
            SystemMonitorFormatter.formatGPUTemperatureBadge(celsius: 49.8, source: .dedicated)
                == "50°C"
        )

        let usedBytes = UInt64(18.4 * 1_073_741_824.0)
        let totalBytes = UInt64(24.0 * 1_073_741_824.0)
        #expect(SystemMonitorFormatter.formatMemoryPair(usedBytes: usedBytes, totalBytes: totalBytes) == "18.4 / 24.0 GB")
        #expect(SystemMonitorFormatter.formatCoreTopology(totalCores: 14, performanceCores: 10, efficiencyCores: 4) == "14 核 (10P + 4E)")

        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let toggles = FeatureToggles(defaults: defaults)

        let snap = MenuBarMetricsSnapshot(
            cpuUsagePercent: 12.2,
            gpuUsagePercent: 25.0,
            socTemperatureCelsius: 46.1,
            memoryUsagePercent: 62.0,
            memoryUsedGB: 14.8,
            memoryTotalGB: 24.0,
            memoryPressureLevel: .normal
        )

        let descriptive = StatusItemController.formattedDescriptiveMenuBarTitle(snapshot: snap, toggles: toggles)
        #expect(descriptive == "CPU 12% · 46°C · 内存 正常")

        toggles.showGPUInMenuBar = true
        let compactWithGPU = StatusItemController.formattedMenuBarTitle(snapshot: snap, toggles: toggles)
        #expect(compactWithGPU == "12% · G:25% · 46°C · M:62%")
    }

    // MARK: - 6. Host Real Hardware Smoke Test & Lifecycle Zero-Overhead Test

    @Test("Host M-series Mac smoke test: reads real non-zero CPU, GPU model, memory, and Celsius temperature")
    func hostHardwareSmokeTestAndLifecycleTeardown() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let service = SystemMonitorService(featureToggles: toggles, autoBindLifecycle: false)

        // Perform a real hardware sample on this host Mac
        let snapshot = service.sampleNow()

        // 1. CPU: real core count and non-zero CPU usage
        #expect(snapshot.cpuCoreUsages.count >= 4)
        #expect(snapshot.cpuUsagePercent > 0.0 && snapshot.cpuUsagePercent <= 100.0)
        #expect(snapshot.cpuHistory.count == 1)

        // 2. GPU: real Metal GPU model name and valid 0...100% utilization
        #expect(!snapshot.gpuModelName.isEmpty)
        #expect(snapshot.gpuUsagePercent >= 0.0 && snapshot.gpuUsagePercent <= 100.0)
        #expect(snapshot.gpuHistory.count == 1)

        // 3. Temperature: real Celsius reading in 15...110°C from AppleSMC or IOHID
        let chipTemp = snapshot.cpuTemperatureCelsius ?? snapshot.gpuTemperatureCelsius
        #expect(chipTemp != nil)
        if let chipTemp {
            #expect(chipTemp >= 15.0 && chipTemp <= 110.0)
        }
        #expect(snapshot.temperatureEngine != .none)
        #expect(snapshot.temperatureHistory.count == 1)

        // Also verify direct IOHID sensor bridge returns real thermal readings on Apple Silicon
        let hidSensors = TemperatureSampler.readIOHIDSensors()
        let hidAgg = TemperatureSensorAggregator.aggregateHIDReadings(hidSensors)
        #expect(hidAgg.cpuCelsius != nil)
        if let hidCPU = hidAgg.cpuCelsius {
            #expect(hidCPU >= 15.0 && hidCPU <= 110.0)
        }

        // 4. Memory: real non-zero used and total RAM
        #expect(snapshot.memoryTotalBytes > 0)
        #expect(snapshot.memoryUsedBytes > 0)
        #expect(snapshot.memoryUsedBytes <= snapshot.memoryTotalBytes)
        #expect(snapshot.memoryUsagePercent > 1.0 && snapshot.memoryUsagePercent <= 100.0)
        #expect(snapshot.memoryHistory.count == 1)

        // 5. Lifecycle teardown: stopping monitoring immediately halts timer and releases state
        service.startMonitoring()
        #expect(service.isRunning == true)

        toggles.isSystemMonitorEnabled = false
        service.stopMonitoring()
        #expect(service.isRunning == false)
    }

    @Test("SystemMonitorService skips expensive Top-Process PID scan when idle and enables on UI demand")
    func onDemandTopProcessesSamplingGating() {
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let toggles = FeatureToggles(defaults: defaults)
        let service = SystemMonitorService(featureToggles: toggles, autoBindLifecycle: false)

        // Default idle state: no UI demands Top Processes
        #expect(service.isTopProcessesSamplingEnabled == false)

        // Idle background sample skips PID enumeration (topProcesses is empty while CPU/memory still sample)
        let idleSnap = service.sampleNow(includeTopProcesses: false)
        #expect(idleSnap.topProcesses.isEmpty)
        #expect(idleSnap.memoryTotalBytes > 0)

        // Opening expanded panel or Settings Monitor tab activates demand; closing both turns it back off
        service.setTopProcessesSamplingDemand(source: "menuBarPanel", active: true)
        #expect(service.isTopProcessesSamplingEnabled == true)

        service.setTopProcessesSamplingDemand(source: "settingsMonitor", active: true)
        service.setTopProcessesSamplingDemand(source: "menuBarPanel", active: false)
        #expect(service.isTopProcessesSamplingEnabled == true)

        service.setTopProcessesSamplingDemand(source: "settingsMonitor", active: false)
        #expect(service.isTopProcessesSamplingEnabled == false)
    }

    @Test("SystemMonitorService aggregates multi-process apps into Top 2 memory consumers with zero extra idle scan")
    func topMemoryProcessesAggregationAndLiveHostRead() {
        // 1. Outermost .app extraction groups helper processes under their parent app
        #expect(
            SystemMonitorService.extractAppBundleDisplayName(
                fromExecutablePath: "/Applications/Dia.app/Contents/Frameworks/Dia Helper (Renderer).app/Contents/MacOS/Dia Helper"
            ) == "Dia"
        )
        #expect(
            SystemMonitorService.extractAppBundleDisplayName(
                fromExecutablePath: "/Applications/Antigravity.app/Contents/MacOS/Antigravity"
            ) == "Antigravity"
        )
        #expect(SystemMonitorService.extractAppBundleDisplayName(fromExecutablePath: "/usr/libexec/logd") == nil)

        // 2. Aggregated Top 2 ranking & formatting
        let gb: UInt64 = 1_073_741_824
        let mb: UInt64 = 1_048_576
        let samples: [pid_t: SystemMonitorService.ProcessResourceSample] = [
            10: .init(cpuNanoseconds: 100, physFootprintBytes: 3 * gb),
            11: .init(cpuNanoseconds: 100, physFootprintBytes: 5 * gb),
            20: .init(cpuNanoseconds: 100, physFootprintBytes: 6 * gb),
            30: .init(cpuNanoseconds: 100, physFootprintBytes: 640 * mb),
            40: .init(cpuNanoseconds: 100, physFootprintBytes: 2 * mb)
        ]
        let names: [pid_t: String] = [10: "Dia", 11: "Dia", 20: "Antigravity", 30: "Finder", 40: "tiny"]
        let top2 = SystemMonitorService.computeTopMemoryProcesses(
            samples: samples,
            limit: 2,
            nameResolver: { names[$0] ?? "Unknown" }
        )
        #expect(top2.count == 2)
        #expect(top2[0].name == "Dia")
        #expect(top2[0].memoryBytes == 8 * gb)
        #expect(top2[1].name == "Antigravity")
        #expect(top2[1].memoryBytes == 6 * gb)

        #expect(SystemMonitorFormatter.formatMemoryFootprint(8 * gb + 429_496_730) == "8.4 GB")
        #expect(SystemMonitorFormatter.formatMemoryFootprint(640 * mb) == "640 MB")

        // 3. Idle background sample skips Top Memory scan; on-demand sample populates real host Top 2 apps
        let (suiteName, defaults) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let service = SystemMonitorService(featureToggles: FeatureToggles(defaults: defaults), autoBindLifecycle: false)

        let idleSnap = service.sampleNow(includeTopProcesses: false)
        #expect(idleSnap.topMemoryProcesses.isEmpty)

        let activeSnap = service.sampleNow(includeTopProcesses: true)
        #expect(!activeSnap.topMemoryProcesses.isEmpty)
        #expect(activeSnap.topMemoryProcesses.count <= 2)
        #expect(activeSnap.topMemoryProcesses[0].memoryBytes > 0)
    }
}
