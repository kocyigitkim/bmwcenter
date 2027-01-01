import Foundation

/// Fake DME flash: 64 KiB at 0x0080_0000. Simulator only; programs nothing real.
public struct SimFlash: Sendable {
    public struct Transfer: Sendable { var next: UInt32; var remaining: UInt32; var counter: UInt8; var upload: Bool }
    public static let address: UInt32 = 0x0080_0000
    public static let size: UInt32 = 0x10000
    public var bytes: [UInt8]
    var erased = false
    var transfer: Transfer?
    var checked = false
    var counter: UInt16 = 0

    public init(bytes: [UInt8]? = nil) { self.bytes = bytes ?? Self.demoImage(swfl: 0x0000_2012, version: [7, 1, 0]) }

    /// Header SIMDME01 + SWFL u32 + version; x axis at 0x0F00, 8x8 u8 table at 0x1000, value at 0x1100; trailing CRC32 of the rest.
    public static func demoImage(swfl: UInt32, version: [UInt8]) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: Int(size))
        b.replaceSubrange(0..<8, with: Array("SIMDME01".utf8))
        b.replaceSubrange(8..<12, with: (0..<4).map { UInt8(truncatingIfNeeded: swfl >> (24 - 8 * $0)) })
        b.replaceSubrange(12..<15, with: version.prefix(3))
        for i in 0..<8 {
            let rpm = UInt16(800 + i * 800)
            b[0x0F00 + i * 2] = UInt8(rpm >> 8); b[0x0F01 + i * 2] = UInt8(rpm & 0xFF)
        }
        for i in 0..<64 { b[0x1000 + i] = UInt8(64 + i) }
        b[0x1100] = 0x80
        let crc = crc32(b[0..<(b.count - 4)])
        b.replaceSubrange((b.count - 4)..., with: (0..<4).map { UInt8(truncatingIfNeeded: crc >> (24 - 8 * $0)) })
        return b
    }

    /// DME SVK with HWEL, BTLD, SWFL and CAFD entries (header: format, status, count u16).
    static func dmeSVK(version: [UInt8] = [7, 1, 0]) -> [UInt8] {
        var svk: [UInt8] = [0x01, 0x01, 0x00, 0x04]
        for (cls, id) in [(UInt8(0x01), UInt32(0x1012)), (0x06, 0x3012), (0x08, 0x2012), (0x05, 0x0A12)] {
            svk += [cls] + (0..<4).map { UInt8(truncatingIfNeeded: id >> (24 - 8 * $0)) } + version
        }
        return svk
    }

    /// Reset after a successful check: SWFL id and version come from the image header, the programming counter goes up.
    mutating func applyReset(to svk: inout [UInt8]) {
        defer { transfer = nil }
        guard checked else { return }
        checked = false; erased = false; counter &+= 1
        let count = svk.count >= 4 ? Int(svk[2]) << 8 | Int(svk[3]) : 0, header = svk.count - count * 8
        guard header >= 4 else { return }
        for n in 0..<count where svk[header + n * 8] == 0x08 {
            svk.replaceSubrange((header + n * 8 + 1)..<(header + n * 8 + 8), with: bytes[8..<15])
        }
    }

    static func crc32(_ data: some Sequence<UInt8>) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}
