import Foundation
import IOKit

/// Read-only access to the System Management Controller. Needs no root.
/// This never writes a key: writing is what could affect charging or power.
public final class SMC {
    private struct Version { var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0; var release: UInt16 = 0 }
    private struct PowerLimit { var version: UInt16 = 0, length: UInt16 = 0; var cpu: UInt32 = 0, gpu: UInt32 = 0, mem: UInt32 = 0 }
    // The explicit padding keeps the layout identical to the C struct the driver expects.
    private struct KeyInfo { var size: UInt32 = 0, type: UInt32 = 0; var attributes: UInt8 = 0, pad0: UInt8 = 0, pad1: UInt8 = 0, pad2: UInt8 = 0 }
    private struct Param {
        var key: UInt32 = 0
        var version = Version()
        var powerLimit = PowerLimit()
        var keyInfo = KeyInfo()
        var result: UInt8 = 0, status: UInt8 = 0, command: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)
    }
    private static let readKey: UInt8 = 5, readKeyInfo: UInt8 = 9

    private var connection: io_connect_t = 0

    public init?() {
        guard MemoryLayout<Param>.stride == 80 else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit { IOServiceClose(connection) }

    /// Value of a `flt ` key, or nil if the key is missing or has another type.
    public func float(_ name: String) -> Double? {
        let key = Self.code(name)
        var query = Param()
        query.key = key
        query.command = Self.readKeyInfo
        guard let info = call(query), info.keyInfo.type == Self.code("flt "), info.keyInfo.size == 4 else { return nil }

        var read = Param()
        read.key = key
        read.keyInfo.size = 4
        read.command = Self.readKey
        guard let output = call(read) else { return nil }
        let value = withUnsafeBytes(of: output.bytes) { $0.load(as: Float.self) }
        return value.isFinite ? Double(value) : nil
    }

    private func call(_ input: Param) -> Param? {
        var input = input, output = Param()
        var size = MemoryLayout<Param>.stride
        let status = IOConnectCallStructMethod(connection, 2, &input, size, &output, &size)
        return status == kIOReturnSuccess && output.result == 0 ? output : nil
    }

    private static func code(_ name: String) -> UInt32 {
        name.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }
}
