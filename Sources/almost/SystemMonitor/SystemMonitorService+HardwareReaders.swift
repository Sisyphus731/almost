import AppKit
import Darwin
import Foundation
import IOKit
import Metal

extension SystemMonitorService {
    // MARK: - 1. CPU & Top Processes Hardware Samplers

    public static func readProcessorCoreTicks() -> [CPULoadTicks] {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        let kr = host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard kr == KERN_SUCCESS, let info = cpuInfo, numCPUs > 0 else {
            return []
        }
        defer {
            let byteCount = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: info)), byteCount)
        }

        let stride = Int(CPU_STATE_MAX)
        let coreCount = Int(numCPUs)
        guard coreCount * stride <= Int(numCPUInfo) else { return [] }

        var cores: [CPULoadTicks] = []
        cores.reserveCapacity(coreCount)

        for index in 0..<coreCount {
            let base = index * stride
            let user = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)]))
            cores.append(CPULoadTicks(user: user, system: system, idle: idle, nice: nice))
        }

        return cores
    }

    public static func detectCoreTopology() -> (performance: Int, efficiency: Int) {
        let pCores = sysctlInt("hw.perflevel0.logicalcpu") ?? sysctlInt("hw.perflevel0.physicalcpu") ?? 0
        let eCores = sysctlInt("hw.perflevel1.logicalcpu") ?? sysctlInt("hw.perflevel1.physicalcpu") ?? 0
        return (pCores, eCores)
    }

    public struct ProcessResourceSample: Equatable, Sendable {
        public let cpuNanoseconds: UInt64
        public let physFootprintBytes: UInt64

        public init(cpuNanoseconds: UInt64, physFootprintBytes: UInt64) {
            self.cpuNanoseconds = cpuNanoseconds
            self.physFootprintBytes = physFootprintBytes
        }
    }

    /// Reads both CPU nanoseconds and physical memory footprint (`ri_phys_footprint`) in one single
    /// `proc_pid_rusage` pass, adding zero extra syscalls or standby overhead for Top Memory Apps.
    public static func readProcessResourceSamples() -> [pid_t: ProcessResourceSample] {
        var timebase = mach_timebase_info_data_t()
        guard mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom > 0 else {
            return [:]
        }

        let estimated = max(64, Int(proc_listallpids(nil, 0)))
        var pids = [pid_t](repeating: 0, count: estimated + 32)
        let count = pids.withUnsafeMutableBytes { buffer in
            proc_listallpids(buffer.baseAddress, Int32(buffer.count))
        }
        guard count > 0 else { return [:] }

        let numer = UInt64(timebase.numer)
        let denom = UInt64(timebase.denom)
        var result: [pid_t: ProcessResourceSample] = [:]
        result.reserveCapacity(Int(count))

        for pid in pids.prefix(min(Int(count), pids.count)) where pid > 0 {
            var info = rusage_info_current()
            let status = withUnsafeMutablePointer(to: &info) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                    proc_pid_rusage(pid, RUSAGE_INFO_CURRENT, rebound)
                }
            }
            guard status == 0 else { continue }
            let ticks = info.ri_user_time &+ info.ri_system_time
            let nanos = (ticks / denom) * numer + ((ticks % denom) * numer) / denom
            result[pid] = ProcessResourceSample(
                cpuNanoseconds: nanos,
                physFootprintBytes: info.ri_phys_footprint
            )
        }

        return result
    }

    public static func readProcessCPUNanoseconds() -> [pid_t: UInt64] {
        readProcessResourceSamples().mapValues(\.cpuNanoseconds)
    }

    public static func computeTopMemoryProcesses(
        samples: [pid_t: ProcessResourceSample],
        limit: Int = 2,
        minimumBytes: UInt64 = 10 * 1_048_576,
        nameResolver: (pid_t) -> String = resolveAppGroupName
    ) -> [TopMemoryProcessItem] {
        guard limit > 0 else { return [] }
        var aggregatedByName: [String: UInt64] = [:]
        aggregatedByName.reserveCapacity(64)

        for (pid, sample) in samples where sample.physFootprintBytes > 0 {
            let groupName = nameResolver(pid)
            guard !groupName.isEmpty else { continue }
            aggregatedByName[groupName, default: 0] &+= sample.physFootprintBytes
        }

        return aggregatedByName
            .filter { $0.value >= minimumBytes }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value {
                    return lhs.value > rhs.value
                }
                return lhs.key < rhs.key
            }
            .prefix(limit)
            .map { TopMemoryProcessItem(name: $0.key, memoryBytes: $0.value) }
    }

    /// Extracts the outermost `.app` display name from an executable path so multi-process apps
    /// (e.g., `Dia Helper (Renderer)`, `Antigravity Helper`) aggregate under their real app name.
    public static func extractAppBundleDisplayName(fromExecutablePath path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        let prefix = path[..<range.lowerBound]
        guard let lastSlash = prefix.lastIndex(of: "/") else { return nil }
        let appName = String(prefix[prefix.index(after: lastSlash)...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return appName.isEmpty ? nil : appName
    }

    public static func resolveAppGroupName(pid: pid_t) -> String {
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        if pathLen > 0 {
            let execPath = String(cString: pathBuffer)
            if let appName = extractAppBundleDisplayName(fromExecutablePath: execPath) {
                return appName
            }
        }
        let raw = resolveProcessName(pid: pid)
        if let helperRange = raw.range(of: " Helper") {
            let trimmed = String(raw[..<helperRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return raw
    }

    static func computeTopProcesses(
        currentNanoseconds: [pid_t: UInt64],
        previousNanoseconds: [pid_t: UInt64],
        elapsedSeconds: TimeInterval,
        limit: Int
    ) -> [TopProcessItem] {
        guard elapsedSeconds > 0 else { return [] }
        let logicalCores = Double(max(1, ProcessInfo.processInfo.activeProcessorCount))
        let totalCapacityNanos = elapsedSeconds * 1_000_000_000.0 * logicalCores

        var candidates: [(pid: pid_t, percent: Double)] = []
        candidates.reserveCapacity(32)

        for (pid, currNanos) in currentNanoseconds {
            guard let prevNanos = previousNanoseconds[pid], currNanos > prevNanos else { continue }
            let deltaNanos = currNanos - prevNanos
            let pct = min(100.0, max(0.0, Double(deltaNanos) / totalCapacityNanos * 100.0))
            if pct >= 0.05 {
                candidates.append((pid, pct))
            }
        }

        candidates.sort { $0.percent > $1.percent }

        return candidates.prefix(limit).map { entry in
            TopProcessItem(
                pid: entry.pid,
                name: resolveProcessName(pid: entry.pid),
                cpuPercent: entry.percent
            )
        }
    }

    private static func resolveProcessName(pid: pid_t) -> String {
        if let app = NSRunningApplication(processIdentifier: pid),
           let localized = app.localizedName,
           !localized.isEmpty {
            return localized
        }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        if proc_name(pid, &buffer, UInt32(buffer.count)) > 0 {
            let name = String(cString: buffer)
            if !name.isEmpty {
                return name
            }
        }
        return "PID \(pid)"
    }

    // MARK: - 2. GPU Utilization & Model Name Samplers

    public struct GPUSample: Equatable, Sendable {
        public let deviceUtilizationPercent: Double
        public let rendererUtilizationPercent: Double?
        public let tilerUtilizationPercent: Double?
    }

    public static func detectGPUModelName() -> String {
        if let deviceName = MTLCreateSystemDefaultDevice()?.name,
           !deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return deviceName
        }
        if let brand = sysctlString("machdep.cpu.brand_string"), !brand.isEmpty {
            return brand
        }
        return "Apple Silicon GPU"
    }

    public static func readGPUUtilization() -> GPUSample {
        var iterator = io_iterator_t()
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOAccelerator"),
            &iterator
        ) == kIOReturnSuccess else {
            return GPUSample(deviceUtilizationPercent: 0.0, rendererUtilizationPercent: nil, tilerUtilizationPercent: nil)
        }
        defer { IOObjectRelease(iterator) }

        var bestDeviceUtil: Double?
        var bestRendererUtil: Double?
        var bestTilerUtil: Double?

        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let propRef = IORegistryEntryCreateCFProperty(
                entry,
                "PerformanceStatistics" as CFString,
                kCFAllocatorDefault,
                0
            ),
            let stats = propRef.takeRetainedValue() as? [String: Any] else {
                continue
            }

            let device = Self.extractPercentage(from: stats["Device Utilization %"])
                ?? Self.extractPercentage(from: stats["GPU Activity(%)"])
            let renderer = Self.extractPercentage(from: stats["Renderer Utilization %"])
            let tiler = Self.extractPercentage(from: stats["Tiler Utilization %"])

            if let r = renderer {
                bestRendererUtil = max(bestRendererUtil ?? 0.0, r)
            }
            if let t = tiler {
                bestTilerUtil = max(bestTilerUtil ?? 0.0, t)
            }

            if let d = device {
                bestDeviceUtil = max(bestDeviceUtil ?? 0.0, d)
            } else if renderer != nil || tiler != nil {
                let fallback = max(renderer ?? 0.0, tiler ?? 0.0)
                bestDeviceUtil = max(bestDeviceUtil ?? 0.0, fallback)
            }
        }

        let resolvedDevice = min(100.0, max(0.0, bestDeviceUtil ?? 0.0))
        return GPUSample(
            deviceUtilizationPercent: resolvedDevice,
            rendererUtilizationPercent: bestRendererUtil,
            tilerUtilizationPercent: bestTilerUtil
        )
    }

    private static func extractPercentage(from rawValue: Any?) -> Double? {
        guard let numVal = rawValue as? NSNumber else { return nil }
        return min(100.0, max(0.0, numVal.doubleValue))
    }

    // MARK: - 3. Physical Memory & Kernel Memory Pressure Samplers

    public struct MemoryTelemetrySample: Equatable, Sendable {
        public let usedBytes: UInt64
        public let appBytes: UInt64
        public let wiredBytes: UInt64
        public let compressedBytes: UInt64
        public let cachedBytes: UInt64
        public let totalBytes: UInt64
        public let usagePercent: Double
        public let pressure: MemoryPressureLevel
    }

    public static func readMemoryTelemetry() -> MemoryTelemetrySample {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let pageSize = UInt64(vm_kernel_page_size)

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }

        let kernelLevel = readKernelMemoryPressureLevel()

        guard kr == KERN_SUCCESS, totalBytes > 0, pageSize > 0 else {
            return MemoryTelemetrySample(
                usedBytes: 0,
                appBytes: 0,
                wiredBytes: 0,
                compressedBytes: 0,
                cachedBytes: 0,
                totalBytes: totalBytes,
                usagePercent: 0.0,
                pressure: MemoryPressureLevel.evaluate(kernelLevel: kernelLevel, usagePercent: 0.0)
            )
        }

        let internalPages = UInt64(vmStats.internal_page_count)
        let purgeablePages = UInt64(vmStats.purgeable_count)
        let wiredPages = UInt64(vmStats.wire_count)
        let compressorPages = UInt64(vmStats.compressor_page_count)
        let externalPages = UInt64(vmStats.external_page_count)

        let breakdown = computeMemoryBreakdown(
            totalBytes: totalBytes,
            pageSize: pageSize,
            internalPages: internalPages,
            purgeablePages: purgeablePages,
            wiredPages: wiredPages,
            compressorPages: compressorPages,
            externalPages: externalPages
        )

        let pressure = MemoryPressureLevel.evaluate(
            kernelLevel: kernelLevel,
            usagePercent: breakdown.usagePercent
        )

        return MemoryTelemetrySample(
            usedBytes: breakdown.usedBytes,
            appBytes: breakdown.appBytes,
            wiredBytes: breakdown.wiredBytes,
            compressedBytes: breakdown.compressedBytes,
            cachedBytes: breakdown.cachedBytes,
            totalBytes: totalBytes,
            usagePercent: breakdown.usagePercent,
            pressure: pressure
        )
    }

    public static func computeMemoryBreakdown(
        totalBytes: UInt64,
        pageSize: UInt64,
        internalPages: UInt64,
        purgeablePages: UInt64,
        wiredPages: UInt64,
        compressorPages: UInt64,
        externalPages: UInt64
    ) -> (
        usedBytes: UInt64,
        appBytes: UInt64,
        wiredBytes: UInt64,
        compressedBytes: UInt64,
        cachedBytes: UInt64,
        usagePercent: Double
    ) {
        guard totalBytes > 0, pageSize > 0 else {
            return (0, 0, 0, 0, 0, 0.0)
        }

        let activeAppPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
        let appBytes = min(totalBytes, activeAppPages &* pageSize)
        let wiredBytes = min(totalBytes, wiredPages &* pageSize)
        let compressedBytes = min(totalBytes, compressorPages &* pageSize)
        let cachedBytes = min(totalBytes, (externalPages &+ purgeablePages) &* pageSize)

        let rawUsed = appBytes &+ wiredBytes &+ compressedBytes
        let usedBytes = min(totalBytes, rawUsed)
        let usagePercent = min(100.0, max(0.0, Double(usedBytes) / Double(totalBytes) * 100.0))

        return (usedBytes, appBytes, wiredBytes, compressedBytes, cachedBytes, usagePercent)
    }

    public static func readKernelMemoryPressureLevel() -> Int32 {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else {
            return 1
        }
        return level
    }

    // MARK: - Sysctl Helpers

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
