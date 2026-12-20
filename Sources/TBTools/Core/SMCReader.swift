import Foundation
import IOKit

struct SMCPowerSnapshot {
    let systemWatts: Double?
    let dcInWatts: Double?
    let batteryWatts: Double?

    /// Net watts entering (positive) or leaving (negative) the battery.
    var netBatteryWatts: Double? {
        if let pdtr = dcInWatts, let pstr = systemWatts {
            return pdtr - pstr
        }
        return batteryWatts
    }
}

/// Lightweight user-space AppleSMC reader for real-time Apple Silicon power telemetry.
/// Uses the verified 80-byte raw `SMCKeyData_t` struct layout.
final class SMCReader {
    private var service: io_service_t = 0
    private var connection: io_connect_t = 0
    private let selectorSMC: UInt32 = 2
    private let cmdReadKey: UInt8 = 5
    private let cmdGetKeyInfo: UInt8 = 9

    init?() {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return nil }
        var conn: io_connect_t = 0
        guard IOServiceOpen(svc, mach_task_self_, 0, &conn) == KERN_SUCCESS else {
            IOObjectRelease(svc)
            return nil
        }
        self.service = svc
        self.connection = conn
    }

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
            connection = 0
        }
        if service != 0 {
            IOObjectRelease(service)
            service = 0
        }
    }

    func readPowerSnapshot() -> SMCPowerSnapshot {
        let pstr = readFloat(key: "PSTR")
        let pdtr = readFloat(key: "PDTR")

        var batW: Double?
        if let bv = readUInt16LE(key: "B0AV"), let ba = readInt16LE(key: "B0AC") {
            batW = (Double(bv) / 1000.0) * (Double(ba) / 1000.0)
        }

        return SMCPowerSnapshot(
            systemWatts: pstr,
            dcInWatts: pdtr,
            batteryWatts: batW
        )
    }

    // MARK: - Low-level SMC Key Read (80-byte layout)

    private func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    private func putU32LE(_ buf: inout [UInt8], _ off: Int, _ val: UInt32) {
        buf[off] = UInt8(val & 0xFF)
        buf[off + 1] = UInt8((val >> 8) & 0xFF)
        buf[off + 2] = UInt8((val >> 16) & 0xFF)
        buf[off + 3] = UInt8((val >> 24) & 0xFF)
    }

    private func getU32LE(_ buf: [UInt8], _ off: Int) -> UInt32 {
        UInt32(buf[off])
            | (UInt32(buf[off + 1]) << 8)
            | (UInt32(buf[off + 2]) << 16)
            | (UInt32(buf[off + 3]) << 24)
    }

    private func readKeyBytes(_ name: String) -> [UInt8]? {
        guard connection != 0 else { return nil }
        var inp = [UInt8](repeating: 0, count: 80)
        var out = [UInt8](repeating: 0, count: 80)
        putU32LE(&inp, 0, fourCC(name))
        inp[42] = cmdGetKeyInfo
        var outSize = 80

        guard IOConnectCallStructMethod(connection, selectorSMC, &inp, 80, &out, &outSize) == KERN_SUCCESS,
              out[40] == 0 else {
            return nil
        }

        let dataSize = Int(getU32LE(out, 28))
        guard dataSize > 0, dataSize <= 32 else { return nil }

        inp[28] = out[28]
        inp[29] = out[29]
        inp[30] = out[30]
        inp[31] = out[31]
        inp[42] = cmdReadKey
        out = [UInt8](repeating: 0, count: 80)
        outSize = 80

        guard IOConnectCallStructMethod(connection, selectorSMC, &inp, 80, &out, &outSize) == KERN_SUCCESS,
              out[40] == 0 else {
            return nil
        }

        return Array(out[48..<(48 + dataSize)])
    }

    private func readFloat(key: String) -> Double? {
        guard let bytes = readKeyBytes(key), bytes.count == 4 else { return nil }
        let value = bytes.withUnsafeBytes { $0.load(as: Float.self) }
        return value.isFinite ? Double(value) : nil
    }

    private func readUInt16LE(key: String) -> UInt16? {
        guard let bytes = readKeyBytes(key), bytes.count == 2 else { return nil }
        return UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
    }

    private func readInt16LE(key: String) -> Int16? {
        guard let bytes = readKeyBytes(key), bytes.count == 2 else { return nil }
        return Int16(bitPattern: UInt16(bytes[0]) | (UInt16(bytes[1]) << 8))
    }
}
