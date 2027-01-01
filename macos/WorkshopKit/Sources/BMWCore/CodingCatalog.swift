import Foundation

/// BMWCore copy of the app's catalog field (gizli-ozellikler-katalog.json).
public struct CatalogField: Decodable, Sendable, Hashable {
    public struct Value: Decodable, Sendable, Hashable {
        public let code: String
        public let label: [String: String]
    }
    public let module: String
    public let group: String
    public let cafd: String
    public let name: String
    public let start_byte: Int
    public let end_byte: Int
    public let mask: String
    public let values: [Value]
    private let value_format: String?

    enum CodingKeys: String, CodingKey { case module, group, cafd, name, start_byte, end_byte, mask, value_format, values = "possible_values" }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        (module, group, cafd, name) = (try c.decode(String.self, forKey: .module), try c.decode(String.self, forKey: .group),
                                       try c.decode(String.self, forKey: .cafd), try c.decode(String.self, forKey: .name))
        (start_byte, end_byte, mask) = (try c.decode(Int.self, forKey: .start_byte), try c.decode(Int.self, forKey: .end_byte), try c.decode(String.self, forKey: .mask))
        values = try c.decodeIfPresent([Value].self, forKey: .values) ?? []
        value_format = try c.decodeIfPresent(String.self, forKey: .value_format)
    }

    public var ecu: UInt8 { UInt8(module.replacingOccurrences(of: "0x", with: ""), radix: 16) ?? 0 }
    public var did: UInt16 { UInt16(group, radix: 16) ?? 0 }
    /// Single-byte: any listed value. Multi-byte: full-byte mask, a real choice, codes of 2n hex digits.
    public var editable: Bool {
        guard value_format != "raw", !values.isEmpty else { return false }
        if start_byte == end_byte { return true }
        return end_byte > start_byte && mask == "11111111b" && values.count >= 2 && values.allSatisfy { $0.code.count == 2 * (end_byte - start_byte + 1) }
    }
}

public enum CodingCatalog {
    private struct File: Decodable {
        struct Popular: Decodable { let fields: [CatalogField] }
        struct Category: Decodable { let features: [CatalogField] }
        let popular: [Popular]
        let categories: [String: Category]
    }

    /// Popular plus category fields; duplicates by module/group/bytes/mask/name dropped.
    public static func load(_ data: Data) -> [CatalogField] {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        let all = file.popular.flatMap(\.fields) + file.categories.keys.sorted().flatMap { file.categories[$0]!.features }
        var seen = Set<String>()
        return all.filter { seen.insert("\($0.module)/\($0.group)/\($0.start_byte)/\($0.mask)/\($0.name)").inserted }
    }

    public static func fields(_ all: [CatalogField], module: UInt8, did: UInt16) -> [CatalogField] {
        all.filter { $0.ecu == module && $0.did == did }
    }

    /// Current value code (unshifted) and its label, from a live block.
    public static func decode(_ f: CatalogField, block: [UInt8]) -> (code: String, label: [String: String]?)? {
        guard f.start_byte >= 0, f.end_byte >= f.start_byte, f.end_byte < block.count else { return nil }
        let code: String
        if f.end_byte > f.start_byte {
            code = block[f.start_byte...f.end_byte].map { String(format: "%02X", $0) }.joined()
        } else {
            guard let m = UInt8(f.mask.replacingOccurrences(of: "b", with: ""), radix: 2), m != 0 else { return nil }
            code = String(format: "%02X", (block[f.start_byte] & m) >> m.trailingZeroBitCount)
        }
        return (code, f.values.first { $0.code.uppercased() == code }?.label)
    }
}
