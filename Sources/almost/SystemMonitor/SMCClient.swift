import Foundation
import IOKit

// MARK: - SMC Value Codec

public enum SMCValueCodec {
    public static func decode(_ bytes: [UInt8], type: String) -> Double? {
        switch type {
        case "flt " where bytes.count == 4:
            let bits = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            let value = Double(Float32(bitPattern: bits))
            return value.isFinite ? value : nil

        case "sp78" where bytes.count == 2:
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(Int16(bitPattern: raw)) / 256.0

        case "fpe2" where bytes.count == 2:
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(raw) / 4.0

        case "ui8 " where bytes.count == 1:
            return Double(bytes[0])

        case "ui16" where bytes.count == 2:
            return Double((UInt16(bytes[0]) << 8) | UInt16(bytes[1]))

        case "ui32" where bytes.count == 4:
            let raw = (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
            return Double(raw)

        case "ioft" where bytes.count == 8:
            var raw: UInt64 = 0
            for (offset, byte) in bytes.enumerated() {
                raw |= UInt64(byte) << UInt64(offset * 8)
            }
            return Double(raw) / 65_536.0

        default:
            return nil
        }
    }

    public static func encode(_ value: Double, type: String, size: Int) -> [UInt8]? {
        guard value.isFinite else { return nil }
        switch type {
        case "flt " where size == 4:
            let float = Float32(value)
            guard float.isFinite else { return nil }
            let bits = float.bitPattern
            return [
                UInt8(bits & 0xff),
                UInt8((bits >> 8) & 0xff),
                UInt8((bits >> 16) & 0xff),
                UInt8((bits >> 24) & 0xff)
            ]
        case "sp78" where size == 2:
            let scaled = (value * 256.0).rounded()
            guard scaled >= Double(Int16.min), scaled <= Double(Int16.max) else { return nil }
            let raw = UInt16(bitPattern: Int16(scaled))
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        case "fpe2" where size == 2 && value >= 0:
            let scaled = (value * 4.0).rounded()
            guard scaled <= Double(UInt16.max) else { return nil }
            let raw = UInt16(scaled)
            return [UInt8((raw >> 8) & 0xff), UInt8(raw & 0xff)]
        default:
            return nil
        }
    }
}

// MARK: - AppleSMC Client

public final class SMCClient {
    public struct Key: Equatable, Sendable {
        public let code: UInt32
        public let name: String
        public let dataSize: UInt32
        public let dataType: String

        public init(code: UInt32, name: String, dataSize: UInt32, dataType: String) {
            self.code = code
            self.name = name
            self.dataSize = dataSize
            self.dataType = dataType
        }
    }

    private var connection: io_connect_t = 0

    private static let handleYPCEvent: UInt32 = 2
    private static let cmdReadKey: UInt8 = 5
    private static let cmdKeyFromIndex: UInt8 = 8
    private static let cmdKeyInfo: UInt8 = 9

    public init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess,
              connection != 0 else {
            return nil
        }
    }

    deinit {
        close()
    }

    public func close() {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
    }

    public func key(named name: String) -> Key? {
        guard connection != 0, name.utf8.count == 4 else { return nil }
        var probe = SMCParamStruct()
        probe.key = Self.fourCC(name)
        probe.data8 = Self.cmdKeyInfo
        guard let out = call(&probe), out.result == 0, out.keyInfo.dataSize > 0 else { return nil }
        return Key(
            code: probe.key,
            name: name,
            dataSize: out.keyInfo.dataSize,
            dataType: Self.fourCCString(out.keyInfo.dataType)
        )
    }

    public func readValue(_ key: Key) -> Double? {
        guard let bytes = readBytes(key) else { return nil }
        return SMCValueCodec.decode(bytes, type: key.dataType)
    }

    public func readBytes(_ key: Key) -> [UInt8]? {
        guard connection != 0, key.dataSize > 0, key.dataSize <= 32 else { return nil }
        var input = SMCParamStruct()
        input.key = key.code
        input.keyInfo.dataSize = key.dataSize
        input.data8 = Self.cmdReadKey
        guard let out = call(&input), out.result == 0 else { return nil }
        return withUnsafeBytes(of: out.bytes) { Array($0.prefix(Int(key.dataSize))) }
    }

    public func keys(where filter: (String) -> Bool) -> [Key] {
        guard connection != 0 else { return [] }
        let total = keyCount()
        guard total > 0 else { return [] }
        var result: [Key] = []
        for index in 0..<total {
            var probe = SMCParamStruct()
            probe.data8 = Self.cmdKeyFromIndex
            probe.data32 = UInt32(index)
            guard let out = call(&probe), out.result == 0 else { continue }

            let name = Self.fourCCString(out.key)
            guard filter(name) else { continue }

            var infoIn = SMCParamStruct()
            infoIn.key = out.key
            infoIn.data8 = Self.cmdKeyInfo
            guard let info = call(&infoIn), info.result == 0, info.keyInfo.dataSize > 0 else { continue }

            result.append(
                Key(
                    code: out.key,
                    name: name,
                    dataSize: info.keyInfo.dataSize,
                    dataType: Self.fourCCString(info.keyInfo.dataType)
                )
            )
        }
        return result
    }

    private func keyCount() -> Int {
        var input = SMCParamStruct()
        input.key = Self.fourCC("#KEY")
        input.keyInfo.dataSize = 4
        input.data8 = Self.cmdReadKey
        guard let out = call(&input), out.result == 0 else { return 0 }
        let b = withUnsafeBytes(of: out.bytes) { Array($0.prefix(4)) }
        return Int(
            (UInt32(b[0]) << 24)
            | (UInt32(b[1]) << 16)
            | (UInt32(b[2]) << 8)
            | UInt32(b[3])
        )
    }

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        guard connection != 0 else { return nil }
        var output = SMCParamStruct()
        var outSize = MemoryLayout<SMCParamStruct>.stride
        let kr = IOConnectCallStructMethod(
            connection,
            Self.handleYPCEvent,
            &input,
            MemoryLayout<SMCParamStruct>.stride,
            &output,
            &outSize
        )
        return kr == kIOReturnSuccess ? output : nil
    }

    public static func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    public static func fourCCString(_ v: UInt32) -> String {
        let chars = [
            UInt8((v >> 24) & 0xff),
            UInt8((v >> 16) & 0xff),
            UInt8((v >> 8) & 0xff),
            UInt8(v & 0xff)
        ]
        return String(bytes: chars, encoding: .ascii) ?? "????"
    }
}

// MARK: - Fixed 80-Byte AppleSMC Wire Structs

private struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) = (
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    )
}

private struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
}
