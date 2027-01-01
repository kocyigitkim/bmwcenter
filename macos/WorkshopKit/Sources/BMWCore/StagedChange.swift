import Foundation

/// A UI-staged single-byte change. Converted into a Recipe so the CodingEngine's own gates (recipe membership,
/// deny list, locks, backup, dry run, confirmation, read-back, rollback) apply unchanged.
public struct StagedChange: Sendable, Equatable {
    public struct Option: Sendable, Equatable {
        public let code: String   // value code, unshifted (as in the catalog)
        public let label: [String: String]
        public init(code: String, label: [String: String]) { (self.code, self.label) = (code, label) }
    }
    /// Coding data version the catalog adapter asserts (the catalog carries none). The digital-twin simulator reports the same
    /// (ECUSimCore.TwinCar.catalogVersion); real cars never do, so the version check fails there and writes stay locked anyway.
    public static let catalogVersion = "1.0.0"
    public let title: [String: String]
    public let module: String      // "0x40"
    public let group: String       // DID hex, "3063"
    public let cafd: String        // 8 hex
    public let startByte: Int
    /// Last byte (inclusive); > startByte only with mask "11111111b" and 2n-hex-digit codes.
    public let endByte: Int
    public let mask: String        // "00111111b"
    public let options: [Option]
    public let newCode: String
    public init(title: [String: String], module: String, group: String, cafd: String, startByte: Int, endByte: Int? = nil, mask: String, options: [Option], newCode: String) {
        (self.title, self.module, self.group, self.cafd, self.startByte, self.endByte, self.mask, self.options, self.newCode) =
            (title, module, group, cafd, startByte, endByte ?? startByte, mask, options, newCode)
    }
}

public extension Recipe {
    /// Builds a validated recipe from staged changes plus the index of each change's chosen value; nil if any is not representable.
    static func staged(_ changes: [StagedChange], version: String = StagedChange.catalogVersion) -> (recipe: Recipe, selections: [String: Int])? {
        var entries: [[String: Any]] = [], ids: [String] = [], selections: [String: Int] = [:]
        for c in changes {
            guard c.cafd.count == 8, c.group.count == 4, c.endByte >= c.startByte else { return nil }
            let n = c.endByte - c.startByte + 1
            let id = n == 1 ? "\(c.module)-\(c.group)-\(c.startByte)-\(c.mask)" : "\(c.module)-\(c.group)-\(c.startByte)-\(c.endByte)-\(c.mask)"
            var values: [[String: Any]] = [], chosen: Int?
            let maskHex: String
            if n == 1 {
                guard let m = UInt8(c.mask.replacingOccurrences(of: "b", with: ""), radix: 2), m != 0 else { return nil }
                let shift = m.trailingZeroBitCount
                maskHex = String(format: "%02X", m)
                for o in c.options {
                    guard let v = UInt8(o.code, radix: 16), (v << shift) >> shift == v, v << shift & ~m == 0 else { continue }
                    if o.code.uppercased() == c.newCode.uppercased() { chosen = values.count }
                    values.append(["label": o.label, "value": String(format: "%02X", v << shift)])
                }
            } else {
                guard c.mask == "11111111b" else { return nil }
                maskHex = String(repeating: "FF", count: n)
                for o in c.options {
                    guard o.code.count == 2 * n, o.code.allSatisfy(\.isHexDigit) else { continue }
                    if o.code.uppercased() == c.newCode.uppercased() { chosen = values.count }
                    values.append(["label": o.label, "value": o.code.uppercased()])
                }
            }
            guard let chosen, !ids.contains(id) else { continue }
            ids.append(id); selections[id] = chosen
            entries.append(["id": id, "label": c.title, "ecu": c.module.replacingOccurrences(of: "0x", with: ""), "cafd": c.cafd,
                            "version": version, "did": c.group, "offset": c.startByte, "mask": maskHex, "values": values])
        }
        guard !entries.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: ["format": 1, "name": "staged", "entries": entries] as [String: Any]),
              let recipe = try? Recipe.load(data) else { return nil }
        return (recipe, selections)
    }
}
