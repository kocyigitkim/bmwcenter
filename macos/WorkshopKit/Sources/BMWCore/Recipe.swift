import DiagTransport
import Foundation

public struct RecipeError: Error, Equatable, Sendable, CustomStringConvertible {
    public let description: String
}

/// User-imported description of coding values. See DiagCore/Resources/sample-recipe.json.
public struct Recipe: Codable, Sendable, Equatable {
    public struct Value: Codable, Sendable, Equatable {
        public let label: [String: String]
        public let value: String
    }

    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let label: [String: String]
        public let ecu: String
        public let cafd: String
        public let version: String
        public let did: String
        public let offset: Int
        public let mask: String
        public let values: [Value]
        /// Optional 0x31 routine id started after the write.
        public let routine: String?

        public var ecuAddress: UInt8 { UInt8(ecu, radix: 16) ?? 0 }
        public var didNumber: UInt16 { UInt16(did, radix: 16) ?? 0 }

        /// The recipe only applies to this exact coding data version.
        public func matches(_ svk: [SVKEntry]) -> Bool {
            svk.contains { $0.processClass == 0x05 && $0.id == cafd.uppercased() && $0.version == version }
        }

        /// Masked bytes of the DID data; nil when the block is too short.
        public func current(in data: [UInt8]) -> [UInt8]? {
            guard let mask = hex(mask), offset >= 0, offset <= data.count - mask.count else { return nil }
            return mask.indices.map { data[offset + $0] & mask[$0] }
        }

        public func option(for bytes: [UInt8]) -> Value? { values.first { hex($0.value) == bytes } }
    }

    public let format: Int
    public let name: String
    public let note: String?
    public let entries: [Entry]

    /// Decodes and validates.
    public static func load(_ data: Data) throws -> Recipe {
        let recipe: Recipe
        do { recipe = try JSONDecoder().decode(Recipe.self, from: data) } catch { throw RecipeError(description: "invalid JSON: \(error)") }
        try recipe.validate()
        return recipe
    }

    private func validate() throws {
        func require(_ ok: Bool, _ message: String) throws { if !ok { throw RecipeError(description: message) } }
        try require(format == 1, "unsupported format \(format)")
        try require(!entries.isEmpty, "no entries")
        try require(Set(entries.map(\.id)).count == entries.count, "duplicate entry id")
        for e in entries {
            try require(e.label["en"] != nil, "\(e.id): label.en missing")
            try require(hex(e.ecu)?.count == 1, "\(e.id): ecu must be 1 hex byte")
            try require(hex(e.did)?.count == 2, "\(e.id): did must be 2 hex bytes")
            try require(hex(e.cafd)?.count == 4, "\(e.id): cafd must be 4 hex bytes")
            let parts = e.version.split(separator: ".", omittingEmptySubsequences: false)
            try require(parts.count == 3 && parts.allSatisfy { UInt8($0) != nil }, "\(e.id): version must be a.b.c")
            try require((0...4095).contains(e.offset), "\(e.id): offset out of range")
            guard let mask = hex(e.mask), mask.contains(where: { $0 != 0 }) else { throw RecipeError(description: "\(e.id): bad mask") }
            if let routine = e.routine { try require(hex(routine)?.count == 2, "\(e.id): routine must be 2 hex bytes") }
            try require(!e.values.isEmpty, "\(e.id): no values")
            var seen: Set<[UInt8]> = []
            for v in e.values {
                guard let bytes = hex(v.value), bytes.count == mask.count, zip(bytes, mask).allSatisfy({ $0 & ~$1 == 0 }),
                      seen.insert(bytes).inserted, v.label["en"] != nil
                else { throw RecipeError(description: "\(e.id): bad value \(v.value)") }
            }
        }
    }
}

/// Strict even-length hex.
private func hex(_ s: String) -> [UInt8]? {
    let c = Array(s)
    guard !c.isEmpty, c.count % 2 == 0, c.allSatisfy(\.isHexDigit) else { return nil }
    return stride(from: 0, to: c.count, by: 2).compactMap { UInt8(String(c[$0...$0 + 1]), radix: 16) }
}

public struct FeatureState: Sendable, Identifiable, Equatable {
    public enum Status: Sendable, Equatable {
        case value([UInt8])
        /// Module silent, DID refused or block too short.
        case unavailable
        /// CAFD/version differs; the raw block, if readable, is all that can be shown.
        case versionMismatch
    }
    public let entry: Recipe.Entry
    public let status: Status
    public let raw: [UInt8]?
    public var id: String { entry.id }
}

public extension ModuleScanner {
    func features(_ recipe: Recipe) async throws -> [FeatureState] {
        var svks: [UInt8: [SVKEntry]?] = [:]
        var blocks: [String: [UInt8]?] = [:]
        var out: [FeatureState] = []
        for entry in recipe.entries {
            let ecu = entry.ecuAddress
            if svks[ecu] == nil {
                let info = try await probe(ecu, name: "")
                svks[ecu] = .some(info?.svk)
            }
            guard let svk = svks[ecu] ?? nil else {
                out.append(FeatureState(entry: entry, status: .unavailable, raw: nil))
                continue
            }
            let key = "\(ecu)/\(entry.didNumber)"
            if blocks[key] == nil {
                let data = try await read(ecu, entry.didNumber)
                blocks[key] = .some(data)
            }
            let raw = blocks[key] ?? nil
            let status: FeatureState.Status = !entry.matches(svk) ? .versionMismatch
                : raw.flatMap { entry.current(in: $0) }.map { .value($0) } ?? .unavailable
            out.append(FeatureState(entry: entry, status: status, raw: raw))
        }
        return out
    }
}
