import Foundation

/// HSFZ framing: length (4, BE, bytes after the header), control word (2, BE), payload.
/// Diagnostic payload: source address, target address, UDS bytes.
public enum HSFZFrame {
    public static let diagnostic: UInt16 = 0x0001
    public static let acknowledge: UInt16 = 0x0002
    public static let identification: UInt16 = 0x0011
    public static let aliveCheck: UInt16 = 0x0012
    public static let wrongControl: UInt16 = 0x0041
    public static let tester: UInt8 = 0xF4

    public static func encode(_ control: UInt16, _ payload: [UInt8]) -> Data {
        let n = UInt32(payload.count)
        let length = (0..<4).map { UInt8(truncatingIfNeeded: n >> (24 - 8 * $0)) }
        return Data(length + [UInt8(control >> 8), UInt8(control & 0xFF)] + payload)
    }

    /// Takes one complete frame off the front of `buffer`.
    public static func decode(_ buffer: inout [UInt8]) -> (control: UInt16, payload: [UInt8])? {
        guard buffer.count >= 6 else { return nil }
        let length = buffer[0..<4].reduce(0) { $0 << 8 | Int($1) }
        guard buffer.count >= 6 + length else { return nil }
        let frame = (UInt16(buffer[4]) << 8 | UInt16(buffer[5]), Array(buffer[6..<6 + length]))
        buffer.removeFirst(6 + length)
        return frame
    }
}
