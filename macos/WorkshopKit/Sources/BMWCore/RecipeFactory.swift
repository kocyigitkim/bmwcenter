import Foundation

/// Builds recipes for the coding engine; every write still goes through its gates.
public enum RecipeFactory {
    public typealias Built = (recipe: Recipe, entry: Recipe.Entry, index: Int)

    private static func build(_ c: StagedChange) -> Built? {
        guard let (recipe, selections) = Recipe.staged([c]), let entry = recipe.entries.first, let index = selections[entry.id] else { return nil }
        return (recipe, entry, index)
    }

    private static func hex(_ b: ArraySlice<UInt8>) -> String { b.map { String(format: "%02X", $0) }.joined() }

    public static func field(_ f: CatalogField, newCode: String) -> Built? {
        build(StagedChange(title: ["en": f.name, "tr": f.name], module: f.module, group: f.group, cafd: f.cafd, startByte: f.start_byte, endByte: f.end_byte,
                           mask: f.mask, options: f.values.map { .init(code: $0.code, label: $0.label) }, newCode: newCode))
    }

    /// First..last changed byte, full-byte mask. The title carries the DID's catalog field names so the deny list sees the block contents.
    public static func raw(module: UInt8, did: UInt16, old: [UInt8], new: [UInt8], cafd: String, names: [String]) -> Built? {
        guard old.count == new.count, let first = old.indices.first(where: { old[$0] != new[$0] }), let last = old.indices.last(where: { old[$0] != new[$0] }) else { return nil }
        let (o, n) = (hex(old[first...last]), hex(new[first...last]))
        let title = "Raw block \(String(format: "%04X", did)) bytes \(first)-\(last) " + names.joined(separator: ", ")
        return build(StagedChange(title: ["en": title, "tr": title], module: String(format: "0x%02X", module), group: String(format: "%04X", did), cafd: cafd,
                                  startByte: first, endByte: last, mask: "11111111b",
                                  options: [.init(code: o, label: ["en": "old " + o]), .init(code: n, label: ["en": "new " + n])], newCode: n))
    }

    /// One full-block entry per DID, restoring the given bytes.
    public static func blockRestore(module: UInt8, blocks: [UInt16: [UInt8]], cafd: String, names: [UInt16: [String]]) -> Recipe? {
        let changes = blocks.keys.sorted().compactMap { did -> StagedChange? in
            guard let b = blocks[did], !b.isEmpty else { return nil }
            let h = hex(b[...]), title = "Restore block \(String(format: "%04X", did)) " + (names[did] ?? []).joined(separator: ", ")
            return StagedChange(title: ["en": title, "tr": title], module: String(format: "0x%02X", module), group: String(format: "%04X", did), cafd: cafd,
                                startByte: 0, endByte: b.count - 1, mask: "11111111b", options: [.init(code: h, label: ["en": "backup"])], newCode: h)
        }
        return Recipe.staged(changes)?.recipe
    }

    /// The module's first CAFD id.
    public static func cafd(for svk: [SVKEntry]) -> String? { svk.first { $0.processClass == 0x05 }?.id }
}
