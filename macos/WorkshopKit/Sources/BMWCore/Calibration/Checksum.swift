import Foundation

public struct ChecksumError: Error, Sendable { public let reason: String }

/// Hook for a checksum over an image. Only generic algorithms ship; no vendor checksum or signature.
public protocol ChecksumProvider: Sendable {
    var id: String { get }
    func verify(_ i: BinaryImage) -> Bool
    func fix(_ i: inout BinaryImage) throws
}

public enum CRC32 {
    public static func of(_ data: some Sequence<UInt8>) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1 }
        }
        return ~crc
    }
}

private func store(_ value: UInt32, size: Int, at: Int, _ i: inout BinaryImage) throws {
    guard at >= 0, at + size <= i.bytes.count else { throw ChecksumError(reason: "store address out of range") }
    i.bytes.replaceSubrange(at..<at + size, with: (0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * UInt32(size - 1 - $0))) })
}

/// zlib CRC32 of `range`, stored big-endian at `store`.
public struct CRC32Trailer: ChecksumProvider {
    public let range: ClosedRange<Int>, store: Int
    public var id: String { "crc32-trailer" }
    private func value(_ i: BinaryImage) -> UInt32? { range.lowerBound >= 0 && range.upperBound < i.bytes.count ? CRC32.of(i.bytes[range]) : nil }
    public func verify(_ i: BinaryImage) -> Bool {
        guard let v = value(i), store >= 0, store + 4 <= i.bytes.count else { return false }
        return i.bytes[store..<store + 4].reduce(0) { $0 << 8 | UInt32($1) } == v
    }
    public func fix(_ i: inout BinaryImage) throws {
        guard let v = value(i) else { throw ChecksumError(reason: "range out of bounds") }
        try BMWCore.store(v, size: 4, at: store, &i)
    }
}

/// Sum of the bytes of `range` modulo 65536, stored big-endian at `store`.
public struct Sum16: ChecksumProvider {
    public let range: ClosedRange<Int>, store: Int
    public var id: String { "sum16" }
    private func value(_ i: BinaryImage) -> UInt32? { range.lowerBound >= 0 && range.upperBound < i.bytes.count ? i.bytes[range].reduce(UInt32(0)) { ($0 &+ UInt32($1)) & 0xFFFF } : nil }
    public func verify(_ i: BinaryImage) -> Bool {
        guard let v = value(i), store >= 0, store + 2 <= i.bytes.count else { return false }
        return UInt32(i.bytes[store]) << 8 | UInt32(i.bytes[store + 1]) == v
    }
    public func fix(_ i: inout BinaryImage) throws {
        guard let v = value(i) else { throw ChecksumError(reason: "range out of bounds") }
        try BMWCore.store(v, size: 2, at: store, &i)
    }
}

public extension ChecksumDefinition {
    /// Nil for unknown types ("not supported").
    static func provider(_ c: ChecksumDefinition) -> (any ChecksumProvider)? {
        guard c.range.count == 2, let a = hexInt(c.range[0]), let b = hexInt(c.range[1]), a <= b, let s = hexInt(c.store) else { return nil }
        switch c.type {
        case "crc32-trailer": return CRC32Trailer(range: a...b, store: s)
        case "sum16": return Sum16(range: a...b, store: s)
        default: return nil
        }
    }
}
