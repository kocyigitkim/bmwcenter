import DiagTransport
import Foundation

public struct SimFaults: Sendable, Equatable {
    /// Drops the connection instead of answering the Nth diagnostic request (once).
    public var disconnectAfter: Int?
    /// The first write of each DID is acknowledged but stored with its first byte flipped.
    public var wrongReadBack = false
    /// 11.8 V at the port; writes and routines answer NRC 0x93.
    public var lowVoltage = false
    /// 0x2E needs 0x27 first. Toy key: every seed byte inverted.
    public var requireSecurity = false
    /// OBD services stay silent, as with the ignition off.
    public var ignitionOff = false
    /// Drops the connection at the Nth 0x36 (once).
    public var flashInterruptAt: Int?
    /// 0x31 0202 (checkMemory) always fails.
    public var flashCRCError = false
    public init() {}
}

public struct SimECU: Sendable {
    public let address: UInt8
    public let name: String
    public var data: [UInt16: [UInt8]]
    public var writable: Set<UInt16> = []
    var session: UInt8 = 1
    var unlocked = false
    var seedSent = false
    var lastRequest = Date.distantPast
    /// 4-byte records: 3-byte code, status.
    public var dtcs: [[UInt8]] = []
    /// Only the DME has one.
    public var flash: SimFlash?
}

/// UDS/OBD state machine of a simulated car, shared by the HSFZ and ELM servers.
public actor ECUSimulator {
    public static let vin = MockTransport.vin
    public static let dme: UInt8 = 0x12
    public static let functional: UInt8 = 0xDF
    public static let securitySeed: [UInt8] = [0x11, 0x22, 0x33, 0x44]
    public static let applyRoutine: UInt16 = 0x0F01

    public private(set) var faults: SimFaults
    /// Number of 0x78 "response pending" replies sent before a write or routine answers.
    private let pendingCount: Int
    private(set) var ecus: [UInt8: SimECU]
    private let obd = MockTransport(latency: .zero)
    private let startedAt = Date()
    private var requests = 0
    private var flashBlocks = 0
    private var corrupted: Set<Int> = []

    /// `twin`: ECU set from `TwinCar.ecus(from:)` instead of the built-in sample car.
    public init(faults: SimFaults = SimFaults(), pendingCount: Int = 1, twin: [SimECU]? = nil) {
        self.faults = faults
        self.pendingCount = pendingCount
        ecus = Dictionary(uniqueKeysWithValues: (twin ?? Self.makeECUs()).map { ($0.address, $0) })
    }

    public var voltage: Double { faults.lowVoltage ? 11.8 : 14.1 }

    public func data(ecu: UInt8, did: UInt16) -> [UInt8]? { ecus[ecu]?.data[did] }

    private static func makeECUs() -> [SimECU] {
        func ecu(_ address: UInt8, _ name: String, cafd: UInt32, coding: [UInt16: [UInt8]] = [:]) -> SimECU {
            // Simplified SVK: format, dependency status, entry count (2), then class, id (4), major, minor, patch.
            var svk: [UInt8] = [0x01, 0x01, 0x00, 0x03]
            for (cls, id) in [(UInt8(0x01), 0x0000_1000 + UInt32(address)), (0x08, 0x0000_2000 + UInt32(address)), (0x05, cafd)] {
                svk += [cls] + (0..<4).map { UInt8(truncatingIfNeeded: id >> (24 - 8 * $0)) } + [7, 1, 0]
            }
            var data = coding
            data[0xF190] = Array(vin.utf8)
            // Marks this as the simulator; see BMWCore.SimulatorIdentity.
            if address == 0x10 { data[0xFDEC] = Array("BMWWORKSHOP-ECUSIM".utf8) }
            // FA/VO stand-in; the DID and layout are unverified on real cars.
            if address == 0x10 { data[0x3F06] = Array("F020#0320*SIM$205$494$609".utf8) }
            data[0xF101] = svk
            data[0xF18C] = Array("SIM\(name)0001".utf8)
            return SimECU(address: address, name: name, data: data, writable: Set(coding.keys))
        }
        return [
            ecu(0x10, "ZGW", cafd: 0x0000_0A10),
            makeDME(),
            ecu(0x40, "BDC", cafd: 0x0000_0F35, coding: [0x3000: [0x00, 0x01, 0x32, 0x00, 0x00, 0x00, 0x00, 0x00], 0x3001: [0x00, 0x03, 0x00, 0x00]]),
            ecu(0x60, "KOMBI", cafd: 0x0000_0C61, coding: [0x3000: [0x00, 0x00, 0x00, 0x00, 0x00, 0x00]]),
            ecu(0x63, "HU", cafd: 0x0000_0D77, coding: [0x3000: [0x00, 0x00, 0x00, 0x00]]),
        ]
    }

    private static func makeDME() -> SimECU {
        var e = SimECU(address: dme, name: "DME", data: [0xF190: Array(vin.utf8), 0xF101: SimFlash.dmeSVK(), 0xF18C: Array("SIMDME0001".utf8)])
        e.flash = SimFlash()
        return e
    }

    /// Responses in send order (0x78 first). Empty: no answer. nil: drop the connection.
    public func handle(target: UInt8, _ request: [UInt8]) async -> [[UInt8]]? {
        requests += 1
        if requests == faults.disconnectAfter { return nil }
        guard let sid = request.first else { return [] }
        let isFunctional = target == Self.functional
        let address = isFunctional ? Self.dme : target
        guard var ecu = ecus[address] else { return [] }
        // S3 timeout: an idle non-default session falls back.
        if Date().timeIntervalSince(ecu.lastRequest) > 5 { Self.enter(1, &ecu) }
        ecu.lastRequest = Date()

        if sid == 0x36 {
            flashBlocks += 1
            if flashBlocks == faults.flashInterruptAt { return nil }
        }
        let reply: [UInt8]?
        var pending = 0
        if sid <= 0x0A {
            if faults.ignitionOff { return [] }
            reply = address == Self.dme ? await obdReply(request) : nil
            // The awaits above allow reentrancy; OBD changes no ECU state.
            if let reply { return [reply] }
            return isFunctional ? [] : [[0x7F, sid, 0x12]]
        } else {
            reply = uds(request, &ecu)
            if (sid == 0x2E || sid == 0x31), reply?.first != 0x7F { pending = pendingCount }
        }
        ecus[address] = ecu
        guard let reply else { return [] }
        // Negative replies that functional addressing suppresses.
        if isFunctional, reply.first == 0x7F, [0x11, 0x12, 0x31].contains(reply.last!) { return [] }
        return Array(repeating: [0x7F, sid, 0x78], count: pending) + [reply]
    }

    private static func enter(_ session: UInt8, _ ecu: inout SimECU) {
        ecu.session = session
        ecu.unlocked = false
        ecu.seedSent = false
    }

    private func uds(_ r: [UInt8], _ ecu: inout SimECU) -> [UInt8]? {
        let sid = r[0]
        func no(_ nrc: UInt8) -> [UInt8] { [0x7F, sid, nrc] }
        func word(_ i: Int) -> UInt16 { UInt16(r[i]) << 8 | UInt16(r[i + 1]) }
        switch sid {
        case 0x10:
            guard r.count == 2 else { return no(0x13) }
            let session = r[1] & 0x7F
            guard session == 1 || session == 3 || (session == 2 && ecu.flash != nil) else { return no(0x12) }
            Self.enter(session, &ecu)
            return r[1] & 0x80 != 0 ? nil : [0x50, session, 0x00, 0x32, 0x01, 0xF4]
        case 0x11:
            guard r.count == 2 else { return no(0x13) }
            if r[1] == 0x01, var f = ecu.flash {
                var svk = ecu.data[0xF101] ?? []
                f.applyReset(to: &svk)
                (ecu.flash, ecu.data[0xF101]) = (f, svk)
            }
            Self.enter(1, &ecu)
            return [0x51, r[1]]
        case 0x19:
            guard r.count == 3 else { return no(0x13) }
            guard r[1] == 0x02 else { return no(0x12) }
            return [0x59, 0x02, 0xFF] + ecu.dtcs.flatMap { $0 }
        case 0x14:
            guard r.count == 4 else { return no(0x13) }
            ecu.dtcs = []
            return [0x54]
        case 0x34, 0x35, 0x36, 0x37:
            return flashTransfer(r, &ecu)
        case 0x3E:
            guard r.count == 2 else { return no(0x13) }
            guard r[1] & 0x7F == 0 else { return no(0x12) }
            return r[1] & 0x80 != 0 ? nil : [0x7E, 0x00]
        case 0x22:
            guard r.count >= 3, r.count % 2 == 1 else { return no(0x13) }
            var out: [UInt8] = [0x62]
            for i in stride(from: 1, to: r.count, by: 2) {
                guard let bytes = read(word(i), ecu) else { return no(0x31) }
                out += [r[i], r[i + 1]] + bytes
            }
            return out
        case 0x27:
            guard faults.requireSecurity else { return no(0x11) }
            guard ecu.session != 1 else { return no(0x7F) }
            guard r.count >= 2 else { return no(0x13) }
            if r[1] == 0x01 {
                ecu.seedSent = true
                return [0x67, 0x01] + (ecu.unlocked ? [0, 0, 0, 0] : Self.securitySeed)
            }
            guard r[1] == 0x02 else { return no(0x12) }
            guard ecu.seedSent else { return no(0x24) }
            ecu.seedSent = false
            guard Array(r.dropFirst(2)) == Self.securitySeed.map({ ~$0 }) else { return no(0x35) }
            ecu.unlocked = true
            return [0x67, 0x02]
        case 0x2E:
            guard r.count >= 4 else { return no(0x13) }
            let did = word(1)
            guard ecu.session != 1 else { return no(0x7F) }
            guard ecu.writable.contains(did), let old = ecu.data[did] else { return no(0x31) }
            guard r.count - 3 == old.count else { return no(0x13) }
            if faults.requireSecurity && !ecu.unlocked { return no(0x33) }
            if faults.lowVoltage { return no(0x93) }
            var new = Array(r.dropFirst(3))
            if faults.wrongReadBack && corrupted.insert(Int(ecu.address) << 16 | Int(did)).inserted { new[0] ^= 0xFF }
            ecu.data[did] = new
            return [0x6E, r[1], r[2]]
        case 0x31:
            guard r.count >= 4 else { return no(0x13) }
            guard ecu.session != 1 else { return no(0x7F) }
            guard (1...3).contains(r[1]) else { return no(0x12) }
            if ecu.flash != nil, [0x0203, 0xFF00, 0x0202, 0xFF01].contains(word(2)) { return flashRoutine(r, &ecu) }
            guard word(2) == Self.applyRoutine else { return no(0x31) }
            if faults.lowVoltage { return no(0x93) }
            return [0x71, r[1], r[2], r[3], 0x00]
        default:
            return no(0x11)
        }
    }

    /// 0x31 0203 preconditions, FF00 erase (session 2), 0202 checkMemory (CRC32 of the whole image), FF01 dependencies.
    private func flashRoutine(_ r: [UInt8], _ ecu: inout SimECU) -> [UInt8]? {
        var f = ecu.flash!
        func ok(_ status: UInt8) -> [UInt8] { [0x71, r[1], r[2], r[3], status] }
        if faults.lowVoltage { return [0x7F, 0x31, 0x93] }
        switch UInt16(r[2]) << 8 | UInt16(r[3]) {
        case 0x0203: return ok(0x00)
        case 0xFF00:
            guard ecu.session == 2 else { return [0x7F, 0x31, 0x7F] }
            f.bytes = [UInt8](repeating: 0xFF, count: f.bytes.count)
            (f.erased, f.checked) = (true, false)
            ecu.flash = f
            return ok(0x00)
        case 0x0202:
            let given = Array(r.dropFirst(4))
            let good = !faults.flashCRCError && given.count == 4 && given == (0..<4).map { UInt8(truncatingIfNeeded: SimFlash.crc32(f.bytes) >> (24 - 8 * $0)) }
            f.checked = good
            ecu.flash = f
            return ok(good ? 0x00 : 0x01)
        default: return f.checked ? ok(0x00) : [0x7F, 0x31, 0x22]
        }
    }

    /// 0x34/0x35 `SID 00 44 addr4 size4`, 0x36 with a wrapping block counter (01...FF, 00, 01...), 0x37.
    private func flashTransfer(_ r: [UInt8], _ ecu: inout SimECU) -> [UInt8]? {
        let sid = r[0]
        func no(_ nrc: UInt8) -> [UInt8] { [0x7F, sid, nrc] }
        guard var f = ecu.flash else { return no(0x11) }
        defer { ecu.flash = f }
        func u32(_ i: Int) -> UInt32 { r[i..<i + 4].reduce(0) { $0 << 8 | UInt32($1) } }
        switch sid {
        case 0x34, 0x35:
            guard r.count == 11, r[2] == 0x44 else { return no(0x13) }
            let (addr, size) = (u32(3), u32(7))
            guard sid == 0x34 ? ecu.session == 2 : (ecu.session == 2 || ecu.session == 3) else { return no(0x7F) }
            if sid == 0x34 && !f.erased { return no(0x24) }
            if faults.lowVoltage { return no(0x93) }
            guard addr >= SimFlash.address, size > 0, UInt64(addr) + UInt64(size) <= UInt64(SimFlash.address) + UInt64(SimFlash.size) else { return no(0x31) }
            f.transfer = .init(next: addr, remaining: size, counter: 1, upload: sid == 0x35)
            return [sid + 0x40, 0x20, 0x01, 0x02]
        case 0x36:
            guard r.count >= 2, var t = f.transfer else { return no(0x24) }
            guard r[1] == t.counter else { return no(0x73) }
            let offset = Int(t.next - SimFlash.address)
            var out: [UInt8] = [0x76, r[1]]
            if t.upload {
                let n = min(256, Int(t.remaining))
                out += f.bytes[offset..<offset + n]
                (t.next, t.remaining) = (t.next + UInt32(n), t.remaining - UInt32(n))
            } else {
                let data = Array(r.dropFirst(2))
                guard !data.isEmpty, data.count <= Int(t.remaining) else { return no(0x31) }
                f.bytes.replaceSubrange(offset..<offset + data.count, with: data)
                (t.next, t.remaining) = (t.next + UInt32(data.count), t.remaining - UInt32(data.count))
            }
            t.counter &+= 1
            f.transfer = t
            return out
        default:
            guard f.transfer != nil else { return no(0x24) }
            f.transfer = nil
            return [0x77]
        }
    }

    private func read(_ did: UInt16, _ ecu: SimECU) -> [UInt8]? {
        if did == 0xF186 { return [ecu.session] }
        if let f = ecu.flash {
            switch did {
            case 0x2501: return [1] + (0..<4).map { UInt8(truncatingIfNeeded: SimFlash.address >> (24 - 8 * $0)) } + (0..<4).map { UInt8(truncatingIfNeeded: SimFlash.size >> (24 - 8 * $0)) }
            case 0x2502: return [UInt8(f.counter >> 8), UInt8(f.counter & 0xFF)]
            case 0x2503: return [0x00, 0x64]
            case 0xFDED: return Array("ECUSIM-FLASH".utf8)
            default: break
            }
        }
        if let bytes = ecu.data[did] { return bytes }
        guard ecu.address == Self.dme else { return nil }
        if faults.lowVoltage && (did == 0x460A || did == 0x5853) { return Mode22Simulation.encode(Int(did), voltage) }
        return Mode22Simulation.bytes(Int(did), DriveState(elapsedS: Date().timeIntervalSince(startedAt)))
    }

    /// OBD services; values come from MockTransport.
    private func obdReply(_ r: [UInt8]) async -> [UInt8]? {
        let command = r.map { String(format: "%02X", $0) }.joined()
        if r[0] == 0x02 { return freezeFrame(r) }
        if faults.lowVoltage && command == "0142" { return [0x41, 0x42, 0x2E, 0x18] }
        guard let text = try? await obd.writeAndRead(command, timeout: 1) else { return nil }
        if r[0] == 0x04 { return [0x44] }
        return DiagReply(text: text).payloads.first
    }

    /// Frame 0 of a stored misfire.
    private func freezeFrame(_ r: [UInt8]) -> [UInt8]? {
        let values: [UInt8: [UInt8]] = [
            0x02: [0x03, 0x01], 0x04: [0x60], 0x05: [0x82], 0x06: [0x84], 0x07: [0x8A], 0x0B: [0x40],
            0x0C: [0x1F, 0x40], 0x0D: [0x37], 0x0F: [0x3C], 0x10: [0x05, 0xDC], 0x11: [0x40],
        ]
        guard r.count == 3, r[2] == 0, let v = values[r[1]] else { return nil }
        return [0x42, r[1], r[2]] + v
    }
}
