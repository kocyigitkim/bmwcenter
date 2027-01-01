import DiagTransport
import Foundation

public struct ModuleIdentity: Sendable, Equatable {
    public var address: UInt8
    public var name: String
    public var vin: String?
    public var sgbdIndex: String?
    public var serial: String?
    public var activeSession: UInt8?
    public var programmingCounter: Int?
    public var programmingMax: Int?
    public var svkHeader: SVKHeader?
    public var svk: [SVKEntry]
    public init(address: UInt8, name: String, vin: String? = nil, sgbdIndex: String? = nil, serial: String? = nil, activeSession: UInt8? = nil,
                programmingCounter: Int? = nil, programmingMax: Int? = nil, svkHeader: SVKHeader? = nil, svk: [SVKEntry] = []) {
        (self.address, self.name, self.vin, self.sgbdIndex, self.serial, self.activeSession) = (address, name, vin, sgbdIndex, serial, activeSession)
        (self.programmingCounter, self.programmingMax, self.svkHeader, self.svk) = (programmingCounter, programmingMax, svkHeader, svk)
    }
}

public struct UDSDTC: Sendable, Equatable {
    public let code: UInt32
    public let status: UInt8
    public var hex: String { String(format: "%06X", code) }
}

public struct BlockDiff: Sendable, Equatable {
    public let ecu: UInt8
    public let did: UInt16
    public let old: [UInt8]?
    public let new: [UInt8]?
    public let changedOffsets: [Int]
}

public struct BatchResult: Sendable, Equatable {
    public let ecu: UInt8
    public let ok: Bool
    public let detail: String
    public init(ecu: UInt8, ok: Bool, detail: String) { (self.ecu, self.ok, self.detail) = (ecu, ok, detail) }
}

public extension ModuleScanner {
    /// F190, F150, F18C, F186, 2502, 2503, F101; refused DIDs stay nil.
    func identify(_ ecu: UInt8) async throws -> ModuleIdentity {
        func text(_ b: [UInt8]?) -> String? {
            b.map { $0.allSatisfy { (0x20...0x7E).contains($0) } ? String(decoding: $0, as: UTF8.self) : $0.map { String(format: "%02X", $0) }.joined() }
        }
        func number(_ b: [UInt8]?) -> Int? { b.map { $0.reduce(0) { $0 << 8 | Int($1) } } }
        let svk = try await read(ecu, BMWDID.svk) ?? []
        return ModuleIdentity(
            address: ecu, name: BMWModules.name(ecu), vin: text(try await read(ecu, BMWDID.vin)), sgbdIndex: text(try await read(ecu, 0xF150)),
            serial: text(try await read(ecu, 0xF18C)), activeSession: try await read(ecu, 0xF186)?.first,
            programmingCounter: number(try await read(ecu, 0x2502)), programmingMax: number(try await read(ecu, 0x2503)),
            svkHeader: SVKHeader.parse(svk), svk: SVKEntry.parse(svk))
    }

    /// Nil when the module refuses 0x19.
    func readDTCs(_ ecu: UInt8) async throws -> [UDSDTC]? {
        do { return Self.parseDTCs(try await UdsClient(channel: channel, ecu: ecu, timeout: timeout).readDTCs()) } catch UdsError.negative { return nil }
    }

    /// `reply`: bytes after `59 02` (availability mask, then 4-byte records); a full `59 02 ...` reply is accepted too.
    static func parseDTCs(_ reply: [UInt8]) -> [UDSDTC] {
        let body = reply.starts(with: [0x59, 0x02]) ? Array(reply.dropFirst(2)) : reply
        let records = Array(body.dropFirst())
        return stride(from: 0, to: records.count - 3, by: 4).map { i -> UDSDTC in
            let code = records[i..<i + 3].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            return UDSDTC(code: code, status: records[i + 3])
        }
    }
}

func bytes(hex s: String) -> [UInt8]? {
    let c = Array(s)
    guard c.count % 2 == 0, c.allSatisfy(\.isHexDigit) else { return nil }
    return stride(from: 0, to: c.count, by: 2).compactMap { UInt8(String(c[$0...$0 + 1]), radix: 16) }
}

func diffBlocks(ecu: UInt8, _ a: [UInt16: [UInt8]], _ b: [UInt16: [UInt8]]) -> [BlockDiff] {
    Set(a.keys).union(b.keys).sorted().compactMap { did in
        let (old, new) = (a[did], b[did])
        guard old != new else { return nil }
        let n = max(old?.count ?? 0, new?.count ?? 0)
        let changed = (0..<n).filter { $0 >= (old?.count ?? 0) || $0 >= (new?.count ?? 0) || old![$0] != new![$0] }
        return BlockDiff(ecu: ecu, did: did, old: old, new: new, changedOffsets: changed)
    }
}

public extension CodingDump {
    /// Live against live (before / after).
    func diff(_ other: CodingDump, ecu: UInt8 = 0) -> [BlockDiff] { diffBlocks(ecu: ecu, blocks, other.blocks) }
}

public extension CodingBackup {
    /// Nil when the module is not in the backup.
    func dump(_ address: UInt8) -> CodingDump? {
        guard let m = modules.first(where: { bytes(hex: $0.address)?.first == address }) else { return nil }
        var d = CodingDump()
        for (k, v) in m.blocks { if let did = UInt16(k, radix: 16), let b = bytes(hex: v) { d.blocks[did] = b } }
        for (k, v) in m.refused { if let did = UInt16(k, radix: 16), let n = bytes(hex: v)?.first { d.refused[did] = n } }
        d.failed = Set((m.failed ?? []).compactMap { UInt16($0, radix: 16) })
        return d
    }
    var addresses: [UInt8] { modules.compactMap { bytes(hex: $0.address)?.first } }
}

public enum BackupCompare {
    public static func compare(_ a: CodingBackup, _ b: CodingBackup) -> [BlockDiff] {
        Set(a.addresses).union(b.addresses).sorted().flatMap { diffBlocks(ecu: $0, a.dump($0)?.blocks ?? [:], b.dump($0)?.blocks ?? [:]) }
    }

    public static func compare(_ backup: CodingBackup, live: [UInt8: CodingDump]) -> [BlockDiff] {
        Set(backup.addresses).union(live.keys).sorted().flatMap { diffBlocks(ecu: $0, backup.dump($0)?.blocks ?? [:], live[$0]?.blocks ?? [:]) }
    }
}
