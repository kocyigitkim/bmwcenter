import CryptoKit
import Foundation

public enum CellType: String, Codable, Sendable {
    case u8, i8, u16, i16, u32, i32, f32
    public var size: Int {
        switch self { case .u8, .i8: return 1; case .u16, .i16: return 2; default: return 4 }
    }
}

public struct ByteRange: Sendable, Equatable { public let start: Int, count: Int
    /// Differing runs of two equally long byte arrays.
    public static func between(_ a: [UInt8], _ b: [UInt8]) -> [ByteRange] {
        var out: [ByteRange] = [], i = 0
        while i < min(a.count, b.count) {
            guard a[i] != b[i] else { i += 1; continue }
            let s = i
            while i < min(a.count, b.count), a[i] != b[i] { i += 1 }
            out.append(ByteRange(start: s, count: i - s))
        }
        return out
    }
}

/// An offline binary (never sent anywhere by this type).
public struct BinaryImage: Sendable {
    public var bytes: [UInt8]
    public let original: [UInt8]
    public let name: String

    public init(data: Data, name: String) { (bytes, original, self.name) = (Array(data), Array(data), name) }

    public var sha256: String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }
    public func diff() -> [ByteRange] { ByteRange.between(original, bytes) }

    private func word(_ at: Int, _ n: Int, _ big: Bool) -> UInt32? {
        guard at >= 0, at + n <= bytes.count else { return nil }
        let part = bytes[at..<at + n]
        return (big ? Array(part) : part.reversed()).reduce(0) { $0 << 8 | UInt32($1) }
    }

    public func read(_ at: Int, _ type: CellType, bigEndian: Bool) -> Double? {
        guard let w = word(at, type.size, bigEndian) else { return nil }
        switch type {
        case .u8, .u16, .u32: return Double(w)
        case .i8: return Double(Int8(truncatingIfNeeded: w))
        case .i16: return Double(Int16(truncatingIfNeeded: w))
        case .i32: return Double(Int32(truncatingIfNeeded: w))
        case .f32: return Double(Float(bitPattern: w))
        }
    }

    @discardableResult
    public mutating func write(_ at: Int, _ type: CellType, _ raw: Double, bigEndian: Bool) -> Bool {
        guard at >= 0, at + type.size <= bytes.count, raw.isFinite else { return false }
        let bits: UInt32
        switch type {
        case .f32: bits = Float(raw).bitPattern
        default:
            let limits: [CellType: ClosedRange<Double>] = [.u8: 0...255, .i8: -128...127, .u16: 0...65535, .i16: -32768...32767, .u32: 0...4294967295, .i32: -2147483648...2147483647]
            guard raw == raw.rounded(), limits[type]!.contains(raw) else { return false }
            bits = raw < 0 ? UInt32(truncatingIfNeeded: Int64(raw)) : UInt32(raw)
        }
        let be = (0..<type.size).map { UInt8(truncatingIfNeeded: bits >> (8 * UInt32(type.size - 1 - $0))) }
        bytes.replaceSubrange(at..<at + type.size, with: bigEndian ? be : be.reversed())
        return true
    }
}
