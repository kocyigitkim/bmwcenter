import DiagCore
import DiagTransport
import Foundation

/// "Digital twin": builds the simulated ECU set from a real-car snapshot (docs/arac-okuma-verileri.json, read at runtime, never bundled).
/// Same addresses, identifiers and coding blocks 0x3000-0x30FF; blocks are writable. The VIN is replaced by the simulator's.
/// The SVK (F101) is synthesised: it reports each CAFD id found in the module's data at `catalogVersion`, the version
/// the catalog adapter (StagedChange) puts in its recipes, so the engine's version check passes against the twin only.
public enum TwinCar {
    public static let catalogVersion: [UInt8] = [1, 0, 0]

    public static func ecus(from data: Data) throws -> [SimECU] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let modules = root["modules"] as? [String: [String: Any]] else { throw CocoaError(.fileReadCorruptFile) }
        func bytes(_ hex: String) -> [UInt8] {
            let c = Array(hex.filter(\.isHexDigit))
            return stride(from: 0, to: c.count - 1, by: 2).compactMap { UInt8(String(c[$0...$0 + 1]), radix: 16) }
        }
        var out: [SimECU] = []
        for (key, module) in modules {
            guard module["present"] as? Bool == true, let address = UInt8(key, radix: 16) else { continue }
            var store: [UInt16: [UInt8]] = [:]
            for (did, v) in module["identifiers"] as? [String: String] ?? [:] { if let n = UInt16(did, radix: 16) { store[n] = bytes(v) } }
            var writable: Set<UInt16> = []
            for (did, v) in module["coding_blocks"] as? [String: [String: Any]] ?? [:] {
                guard let n = UInt16(did, radix: 16), (0x3000...0x30FF).contains(n), let raw = v["raw_hex"] as? String else { continue }
                store[n] = bytes(raw); writable.insert(n)
            }
            let text = String(decoding: (try? JSONSerialization.data(withJSONObject: module)) ?? Data(), as: UTF8.self)
            var cafds: [UInt32] = []
            for part in text.components(separatedBy: "CAFD ").dropFirst() {
                if let id = UInt32(part.prefix(8), radix: 16), !cafds.contains(id) { cafds.append(id) }
            }
            // Simplified SVK as in ECUSimulator: format, status, entry count, then class, id (4), major, minor, patch.
            var svk: [UInt8] = [0x01, 0x01, 0x00, UInt8(cafds.count)]
            for id in cafds { svk += [0x05] + (0..<4).map { UInt8(truncatingIfNeeded: id >> (24 - 8 * $0)) } + catalogVersion }
            store[0xF101] = svk
            store[0xF190] = Array(ECUSimulator.vin.utf8)
            if address == 0x10 {
                store[0xFDEC] = Array("BMWWORKSHOP-ECUSIM".utf8)
                store[0x3F06] = Array("F020#0320*SIM$205$494$609".utf8)
            }
            if address == 0x18 {
                for (did, v) in module["live_values"] as? [String: [String: Any]] ?? [:] {
                    guard let n = UInt16(did, radix: 16), EGSRelay.dids.contains(n), let d = (v["decoded"] as? [[String: Any]])?.first,
                          let value = d["value"] as? Double else { continue }
                    store[n] = EGSRelay.encode(n, value)
                }
            }
            var ecu = SimECU(address: address, name: module["name"] as? String ?? key, data: store, writable: writable)
            let flagged = ((module["dtc"] as? [String: Any])?["flagged"] as? [[String: Any]]) ?? []
            ecu.dtcs = flagged.compactMap { f in
                guard let code = f["code"] as? String, let status = f["status"] as? Int else { return nil }
                return bytes(code).prefix(3) + [UInt8(truncatingIfNeeded: status)]
            }
            out.append(ecu)
        }
        guard out.contains(where: { $0.address == 0x10 }) else { throw CocoaError(.fileReadCorruptFile) }
        // The DME did not answer on the real car; keep the simulator's stand-in so OBD data (voltage) exists.
        if !out.contains(where: { $0.address == ECUSimulator.dme }) {
            var dme = SimECU(address: ECUSimulator.dme, name: "DME", data: [0xF190: Array(ECUSimulator.vin.utf8), 0xF101: SimFlash.dmeSVK()])
            dme.flash = SimFlash()
            out.append(dme)
        }
        return out
    }
}
