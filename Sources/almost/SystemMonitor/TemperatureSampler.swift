import CoreFoundation
import Foundation
import HIDEventSystem
import IOKit

// MARK: - Raw Temperature Sensor Reading & Result

public struct RawTemperatureSensorReading: Equatable, Sendable {
    public let name: String
    public let celsius: Double

    public init(name: String, celsius: Double) {
        self.name = name
        self.celsius = celsius
    }
}

public struct TemperatureSampleResult: Equatable, Sendable {
    public let cpuCelsius: Double?
    public let gpuCelsius: Double?
    public let gpuSource: GPUTemperatureSource
    public let engine: TemperatureEngineKind

    public init(
        cpuCelsius: Double?,
        gpuCelsius: Double?,
        gpuSource: GPUTemperatureSource,
        engine: TemperatureEngineKind
    ) {
        self.cpuCelsius = cpuCelsius
        self.gpuCelsius = gpuCelsius
        self.gpuSource = gpuSource
        self.engine = engine
    }
}

// MARK: - Pure Sensor Classification & Aggregation

public enum TemperatureSensorAggregator {
    public static let minimumPlausibleCelsius: Double = 10.0
    public static let maximumPlausibleCelsius: Double = 125.0

    public static let candidateSMCCPUKeys: [String] = [
        // M4 Pro / M4 Max die regions
        "Tex0", "Tex1", "Tex2", "Tex3",
        "Tpx0", "Tpx1", "Tpx2", "Tpx3", "Tpx4", "Tpx5",
        "Tpx8", "Tpx9", "TpxA", "TpxB", "TpxC", "TpxD",
        // M1 / M2 / M4 / M5 performance & efficiency cores
        "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0T", "Tp0X", "Tp0b",
        "Tp0f", "Tp0j", "Tp0V", "Tp0Y", "Tp0e", "Tp1h", "Tp1t", "Tp1p", "Tp1l",
        "Tp2a", "Tp3a", "Tp4a", "Tp5a", "Te0a", "Te3a",
        "Te05", "Te09", "Te0H", "Te0L", "Te0P", "Te0S",
        // M3 cores
        "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E",
        "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E",
        // Intel fallback keys
        "TC0P", "TC0D", "TC0E", "TC0F", "TC0H"
    ]

    public static let candidateSMCGPUKeys: [String] = [
        "Tg05", "Tg0D", "Tg0L", "Tg0T", "Tg0P", "Tg0f", "Tg0j",
        "Tg0G", "Tg0H", "Tg1b", "Tg1f", "Tg1j", "Tg1x",
        "TG0P", "TG0D", "TG0H"
    ]

    /// Checks whether a temperature value is finite and within physical chip operating range (`10°C ... 125°C`).
    /// Rejects negative parked sensor values such as `-9201.14°C` reported by inactive `PMU tdev*` channels.
    public static func isPlausibleCelsius(_ celsius: Double) -> Bool {
        celsius.isFinite && celsius >= minimumPlausibleCelsius && celsius <= maximumPlausibleCelsius
    }

    /// Returns true if an IOHID sensor product name represents an Apple Silicon CPU / SoC Die thermal sensor
    /// (`tdie*`, `PMU tdie*`, `pACC*`, `eACC*`, `CPU*`).
    /// Explicitly excludes `tdev*`, `tcal*`, `battery`, `NAND`, and ambient sensors.
    public static func isHIDCPUSensorName(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }

        // Exclude non-CPU peripheral, calibration, or device rail sensors
        let excludedSubstrings = ["tdev", "tcal", "battery", "gas gauge", "nand", "ssd", "als", "ambient", "gpu", "agx"]
        if excludedSubstrings.contains(where: { lower.contains($0) }) {
            return false
        }

        return lower.contains("tdie")
            || lower.contains("pacc")
            || lower.contains("eacc")
            || lower.hasPrefix("cpu")
            || lower.contains("cpu die")
            || lower.contains("soc die")
    }

    public static func isHIDGPUSensorName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard !lower.isEmpty else { return false }

        return lower.contains("gpu")
            || lower.contains("agx")
            || trimmed.hasPrefix("Tg")
            || trimmed.hasPrefix("TG")
    }

    public static func isSMCCPUKey(_ key: String) -> Bool {
        key.hasPrefix("Tp")
            || key.hasPrefix("Te")
            || key.hasPrefix("Tf")
            || key.hasPrefix("TC")
    }

    public static func isSMCGPUKey(_ key: String) -> Bool {
        key.hasPrefix("Tg") || key.hasPrefix("TG")
    }

    private static func aggregateReadings(
        _ readings: [RawTemperatureSensorReading],
        isCPU: (String) -> Bool,
        isGPU: (String) -> Bool,
        fallbackCPUToDedicatedGPU: Bool
    ) -> (cpuCelsius: Double?, gpuCelsius: Double?, gpuSource: GPUTemperatureSource, validCount: Int) {
        let plausible = readings.filter { isPlausibleCelsius($0.celsius) }
        guard !plausible.isEmpty else {
            return (nil, nil, .unavailable, 0)
        }
        let cpuTemp = representativeTemperature(from: plausible.filter { isCPU($0.name) }.map(\.celsius))
        if let dedicatedGPU = representativeTemperature(from: plausible.filter { isGPU($0.name) }.map(\.celsius)) {
            return (fallbackCPUToDedicatedGPU ? (cpuTemp ?? dedicatedGPU) : cpuTemp, dedicatedGPU, .dedicated, plausible.count)
        } else if let socTemp = cpuTemp {
            // Apple Silicon SoC shares the die between CPU and GPU clusters when no separate GPU sensor exists.
            return (socTemp, socTemp, .socShared, plausible.count)
        } else {
            return (nil, nil, .unavailable, 0)
        }
    }

    public static func aggregateHIDReadings(
        _ readings: [RawTemperatureSensorReading]
    ) -> (cpuCelsius: Double?, gpuCelsius: Double?, gpuSource: GPUTemperatureSource, validCount: Int) {
        aggregateReadings(readings, isCPU: isHIDCPUSensorName, isGPU: isHIDGPUSensorName, fallbackCPUToDedicatedGPU: true)
    }

    public static func aggregateSMCReadings(
        _ readings: [RawTemperatureSensorReading]
    ) -> (cpuCelsius: Double?, gpuCelsius: Double?, gpuSource: GPUTemperatureSource, validCount: Int) {
        aggregateReadings(readings, isCPU: isSMCCPUKey, isGPU: isSMCGPUKey, fallbackCPUToDedicatedGPU: false)
    }

    public static func mergeDualEngine(
        smcReadings: [RawTemperatureSensorReading],
        hidReadings: [RawTemperatureSensorReading]
    ) -> TemperatureSampleResult {
        let smc = aggregateSMCReadings(smcReadings)
        let hid = aggregateHIDReadings(hidReadings)

        if let smcCPU = smc.cpuCelsius, let smcGPU = smc.gpuCelsius, smc.gpuSource == .dedicated {
            return TemperatureSampleResult(
                cpuCelsius: smcCPU,
                gpuCelsius: smcGPU,
                gpuSource: .dedicated,
                engine: .smc
            )
        }

        if let smcCPU = smc.cpuCelsius {
            if let hidGPU = hid.gpuCelsius, hid.gpuSource == .dedicated {
                return TemperatureSampleResult(
                    cpuCelsius: smcCPU,
                    gpuCelsius: hidGPU,
                    gpuSource: .dedicated,
                    engine: .hybrid
                )
            }
            return TemperatureSampleResult(
                cpuCelsius: smcCPU,
                gpuCelsius: smc.gpuCelsius ?? hid.gpuCelsius ?? smcCPU,
                gpuSource: smc.gpuSource == .dedicated ? .dedicated : .socShared,
                engine: hid.validCount > 0 ? .hybrid : .smc
            )
        }

        if let hidCPU = hid.cpuCelsius {
            let gpuTemp = hid.gpuCelsius ?? hidCPU
            let source: GPUTemperatureSource = (smc.gpuSource == .dedicated && smc.gpuCelsius != nil)
                ? .dedicated
                : hid.gpuSource
            return TemperatureSampleResult(
                cpuCelsius: hidCPU,
                gpuCelsius: smc.gpuCelsius ?? gpuTemp,
                gpuSource: source,
                engine: smc.validCount > 0 ? .hybrid : .iohid
            )
        }

        return TemperatureSampleResult(
            cpuCelsius: nil,
            gpuCelsius: nil,
            gpuSource: .unavailable,
            engine: .none
        )
    }

    /// Computes a stable representative die temperature from an array of core sensor readings.
    /// Uses the average of the upper half of active core sensors so localized idle cores don't mask active load,
    /// nor does a single transient 1ms spike distort the readout.
    public static func representativeTemperature(from values: [Double]) -> Double? {
        let valid = values.filter { isPlausibleCelsius($0) }.sorted()
        guard !valid.isEmpty else { return nil }
        if valid.count <= 2 {
            return valid.reduce(0.0, +) / Double(valid.count)
        }
        let upperHalfStart = valid.count / 2
        let upperSlice = valid[upperHalfStart...]
        let mean = upperSlice.reduce(0.0, +) / Double(upperSlice.count)
        return mean
    }
}

// MARK: - Dual-Engine Hardware Temperature Sampler

public final class TemperatureSampler {
    private let lock = NSLock()
    private var smcClient: SMCClient?
    private var smcInitializationAttempted = false
    private var resolvedSMCCPUKeys: [SMCClient.Key] = []
    private var resolvedSMCGPUKeys: [SMCClient.Key] = []
    private var keysResolved = false

    public init() {}

    deinit {
        releaseResources()
    }

    public func releaseResources() {
        lock.lock()
        defer { lock.unlock() }
        smcClient?.close()
        smcClient = nil
        smcInitializationAttempted = false
        resolvedSMCCPUKeys.removeAll()
        resolvedSMCGPUKeys.removeAll()
        keysResolved = false
    }

    public func sample() -> TemperatureSampleResult {
        let smcReadings = readSMCSensors()
        let smcAgg = TemperatureSensorAggregator.aggregateSMCReadings(smcReadings)

        // If SMC yielded both valid CPU and dedicated GPU temperatures, no need to query HID on this tick.
        if let cpu = smcAgg.cpuCelsius, let gpu = smcAgg.gpuCelsius, smcAgg.gpuSource == .dedicated {
            return TemperatureSampleResult(
                cpuCelsius: cpu,
                gpuCelsius: gpu,
                gpuSource: .dedicated,
                engine: .smc
            )
        }

        let hidReadings = Self.readIOHIDSensors()
        return TemperatureSensorAggregator.mergeDualEngine(
            smcReadings: smcReadings,
            hidReadings: hidReadings
        )
    }

    public func readSMCSensors() -> [RawTemperatureSensorReading] {
        lock.lock()
        defer { lock.unlock() }

        if !smcInitializationAttempted {
            smcInitializationAttempted = true
            smcClient = SMCClient()
        }
        guard let client = smcClient else { return [] }

        if !keysResolved {
            keysResolved = true
            resolvedSMCCPUKeys = TemperatureSensorAggregator.candidateSMCCPUKeys.compactMap { client.key(named: $0) }
            resolvedSMCGPUKeys = TemperatureSensorAggregator.candidateSMCGPUKeys.compactMap { client.key(named: $0) }

            if resolvedSMCCPUKeys.isEmpty || resolvedSMCGPUKeys.isEmpty {
                let discovered = client.keys { name in
                    TemperatureSensorAggregator.isSMCCPUKey(name) || TemperatureSensorAggregator.isSMCGPUKey(name)
                }
                if resolvedSMCCPUKeys.isEmpty {
                    resolvedSMCCPUKeys = discovered.filter { TemperatureSensorAggregator.isSMCCPUKey($0.name) }
                }
                if resolvedSMCGPUKeys.isEmpty {
                    resolvedSMCGPUKeys = discovered.filter { TemperatureSensorAggregator.isSMCGPUKey($0.name) }
                }
            }
        }

        var readings: [RawTemperatureSensorReading] = []
        readings.reserveCapacity(resolvedSMCCPUKeys.count + resolvedSMCGPUKeys.count)

        for key in resolvedSMCCPUKeys {
            if let value = client.readValue(key), TemperatureSensorAggregator.isPlausibleCelsius(value) {
                readings.append(RawTemperatureSensorReading(name: key.name, celsius: value))
            }
        }
        for key in resolvedSMCGPUKeys {
            if let value = client.readValue(key), TemperatureSensorAggregator.isPlausibleCelsius(value) {
                readings.append(RawTemperatureSensorReading(name: key.name, celsius: value))
            }
        }

        return readings
    }

    /// Directly reads Apple Silicon thermal sensors via `IOHIDEventSystemClientCreate`
    /// matching `PrimaryUsagePage = 0xFF00, PrimaryUsage = 5` and event type `kIOHIDEventTypeTemperature = 15`.
    public static func readIOHIDSensors() -> [RawTemperatureSensorReading] {
        guard let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else {
            return []
        }

        let matching: [String: Any] = [
            "PrimaryUsagePage": 0xFF00,
            "PrimaryUsage": 5
        ]
        IOHIDEventSystemClientSetMatching(client, matching as CFDictionary)

        guard let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] else {
            return []
        }

        var readings: [RawTemperatureSensorReading] = []
        readings.reserveCapacity(services.count)

        for service in services {
            let product = (IOHIDServiceClientCopyProperty(service, "Product" as CFString) as? String) ?? "unknown"
            guard let event = IOHIDServiceClientCopyEvent(
                service,
                Int64(kIOHIDEventTypeTemperature),
                0,
                0
            ) else {
                continue
            }
            let celsius = IOHIDEventGetFloatValue(event, Int32(kIOHIDEventFieldTemperatureLevel))
            readings.append(RawTemperatureSensorReading(name: product, celsius: celsius))
        }

        return readings
    }
}
