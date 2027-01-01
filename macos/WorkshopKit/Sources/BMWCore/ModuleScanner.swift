import DiagTransport
import Foundation

/// Common F/G diagnostic addresses. The names are labels only and vary by chassis.
public enum BMWModules {
    public static let known: [(address: UInt8, name: String)] = [
        (0x10, "ZGW"), (0x12, "DME"), (0x18, "EGS"), (0x29, "DSC"), (0x30, "EPS"),
        (0x40, "BDC/FEM"), (0x60, "KOMBI"), (0x63, "HU"), (0x72, "REM"),
    ]
    /// Labels only (UNVERIFIED, vary by chassis).
    public static let names: [UInt8: String] = [
        0x01: "ACSM", 0x06: "TRSVC", 0x10: "ZGW", 0x12: "DME", 0x18: "EGS", 0x1C: "ICM", 0x29: "DSC", 0x30: "EPS",
        0x40: "BDC/FEM", 0x56: "FZD", 0x5E: "?", 0x60: "KOMBI", 0x61: "ATM", 0x63: "HU", 0x67: "ZBE", 0x72: "REM", 0x78: "IHKA",
    ]
    public static func name(_ a: UInt8) -> String { names[a] ?? String(format: "0x%02X", a) }
    /// Tree group (UNVERIFIED labels).
    public static func category(_ a: UInt8) -> String {
        switch a {
        case 0x10: return "Gateway"
        case 0x12, 0x18, 0x61: return "Powertrain"
        case 0x06, 0x1C, 0x29, 0x30: return "Chassis"
        case 0x63, 0x67, 0x60: return "Infotainment"
        default: return "Body"
        }
    }
}

public enum BMWDID {
    public static let vin: UInt16 = 0xF190
    /// SVK (software/coding versions). The layout parsed below is NOT verified on a real car.
    public static let svk: UInt16 = 0xF101
    /// FA/VO. UNVERIFIED candidate DID; only the simulator is known to answer it.
    public static let vehicleOrder: UInt16 = 0x3F06
    public static let vehicleOrderECUs: [UInt8] = [0x10, 0x40]
    /// Read-only dump/backup range. UNVERIFIED (assumes FEM_BODY group numbers such as 3040 are DIDs).
    public static let dumpBlocks: ClosedRange<UInt16> = 0x3000...0x30FF
    /// Writable range (see CodingDenyList). UNVERIFIED.
    public static let codingBlocks: ClosedRange<UInt16> = 0x3000...0x303F
    /// Full coding block range (twin/catalog groups such as 0x3063); writes are still simulator-only.
    public static let writableCodingBlocks: ClosedRange<UInt16> = 0x3000...0x30FF
}

public struct SVKEntry: Sendable, Equatable {
    public let processClass: UInt8
    /// SGBM id, 8 hex digits.
    public let id: String
    public let version: String

    /// E-Sys style name, e.g. CAFD_0000023F_016_016_031.
    public var sgbmID: String {
        let v = version.split(separator: ".").map { String(format: "%03d", Int($0) ?? 0) }.joined(separator: "_")
        return "\(className)_\(id)_\(v)"
    }

    public var className: String {
        [0x01: "HWEL", 0x02: "HWAP", 0x03: "HWFR", 0x05: "CAFD", 0x06: "BTLD", 0x08: "SWFL"][processClass]
            ?? String(format: "0x%02X", processClass)
    }

    /// Header = whatever precedes the n * 8 entry bytes (4 in the twin, 17 on real cars).
    /// Empty when the bytes do not have the expected shape (show them raw then).
    public static func parse(_ data: [UInt8]) -> [SVKEntry] {
        guard data.count >= 4 else { return [] }
        let count = Int(data[2]) << 8 | Int(data[3])
        let header = data.count - count * 8
        guard header >= 4 else { return [] }
        return (0..<count).map { n in
            let e = Array(data[(header + n * 8)..<(header + 8 + n * 8)])
            return SVKEntry(processClass: e[0], id: e[1...4].map { String(format: "%02X", $0) }.joined(), version: "\(e[5]).\(e[6]).\(e[7])")
        }
    }
}

public struct SVKHeader: Sendable, Equatable {
    public let version: UInt8
    public let dependencyOK: Bool
    public let count: Int
    /// "2017-11-30" from the BCD date of a long header; nil for short headers.
    public let programmingDate: String?

    public static func parse(_ data: [UInt8]) -> SVKHeader? {
        guard data.count >= 4 else { return nil }
        let count = Int(data[2]) << 8 | Int(data[3])
        let header = data.count - count * 8
        guard header >= 4 else { return nil }
        var date: String?
        if header >= 7 {
            let d = data[4...6].map { String(format: "%02X", $0) }
            date = "20\(d[0])-\(d[1])-\(d[2])"
        }
        return SVKHeader(version: data[0], dependencyOK: data[1] == 1, count: count, programmingDate: date)
    }
}

public struct ModuleInfo: Sendable, Equatable, Identifiable {
    public let address: UInt8
    public let name: String
    public let vin: String?
    public let svkRaw: [UInt8]?
    public var id: UInt8 { address }
    public var svk: [SVKEntry] { SVKEntry.parse(svkRaw ?? []) }
}

public struct CodingDump: Sendable, Equatable {
    public var blocks: [UInt16: [UInt8]] = [:]
    /// DIDs the ECU refused with something other than "not there": NRC per DID.
    public var refused: [UInt16: UInt8] = [:]
    /// DIDs that gave no usable answer: the dump is incomplete.
    public var failed: Set<UInt16> = []
}

/// Read-only module access: 0x3E and 0x22.
public struct ModuleScanner: Sendable {
    let channel: any DiagChannel
    let timeout: TimeInterval

    public init(channel: any DiagChannel, timeout: TimeInterval = 2) {
        self.channel = channel
        self.timeout = timeout
    }

    private func client(_ ecu: UInt8) -> UdsClient { UdsClient(channel: channel, ecu: ecu, timeout: timeout) }

    /// Nil when the ECU refuses the DID; silence and link errors throw.
    public func read(_ ecu: UInt8, _ did: UInt16) async throws -> [UInt8]? {
        do { return try await client(ecu).readData(did) } catch UdsError.negative { return nil }
    }

    /// Nil when nothing answers at this address.
    public func probe(_ address: UInt8, name: String, presenceTimeout: TimeInterval? = nil) async throws -> ModuleInfo? {
        try Task.checkCancellation()
        do {
            try await UdsClient(channel: channel, ecu: address, timeout: presenceTimeout ?? timeout).testerPresent()
        } catch UdsError.negative {
            // A refusal still means the module is there.
        } catch LinkError.disconnected {
            throw LinkError.disconnected
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
        let vin = try await read(address, BMWDID.vin).map { String(decoding: $0, as: UTF8.self) }
        return ModuleInfo(address: address, name: name, vin: vin, svkRaw: try await read(address, BMWDID.svk))
    }

    /// Sweeps the whole address range with 0x3E (known modules first).
    public func scanAll(_ range: ClosedRange<UInt8> = 0x00...0x7F, probeTimeout: TimeInterval = 0.3) async throws -> [ModuleInfo] {
        let known = BMWModules.known.map(\.address)
        var found: [ModuleInfo] = []
        for a in (known + range.filter { !known.contains($0) }) where range.contains(a) {
            if let info = try await probe(a, name: BMWModules.name(a), presenceTimeout: probeTimeout) { found.append(info) }
        }
        return found
    }

    /// Known module addresses only (BMWModules.names); the full sweep is `scanAll`.
    public func scan() async throws -> [ModuleInfo] {
        var found: [ModuleInfo] = []
        for a in BMWModules.names.keys.sorted() {
            if let info = try await probe(a, name: BMWModules.name(a), presenceTimeout: 0.5) { found.append(info) }
        }
        return found
    }

    /// FA/VO raw bytes from the first ECU that has the (unverified) DID.
    public func vehicleOrder(_ modules: [ModuleInfo]) async throws -> (ecu: UInt8, data: [UInt8])? {
        for ecu in BMWDID.vehicleOrderECUs where modules.contains(where: { $0.address == ecu }) {
            if let data = try await read(ecu, BMWDID.vehicleOrder) { return (ecu, data) }
        }
        return nil
    }

    public func dump(_ ecu: UInt8, extra: Set<UInt16> = []) async throws -> CodingDump {
        var dump = CodingDump()
        var silent = 0
        for did in Set(BMWDID.dumpBlocks).union(extra).sorted() {
            try Task.checkCancellation()
            do {
                dump.blocks[did] = try await client(ecu).readData(did)
            } catch UdsError.negative(_, let code) {
                if code.rawValue != 0x31 { dump.refused[did] = code.rawValue }
            } catch LinkError.disconnected {
                throw LinkError.disconnected
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                dump.failed.insert(did)
                silent += 1
                // The module is gone: do not wait out the rest of the range.
                if silent == 5 { throw error }
                continue
            }
            silent = 0
        }
        return dump
    }
}
