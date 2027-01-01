@testable import BMWCore
import DiagCore
import ECUSimCore
import Foundation
import Testing
import WorkshopStore
@testable import DiagTransport

private struct ToyKey: SecurityAccessProvider {
    func key(ecu: UInt8, level: UInt8, seed: [UInt8]) async throws -> [UInt8] { seed.map { ~$0 } }
}

/// Records requests; after the first 0x2E the link can be made to die.
private actor Spy: DiagChannel {
    nonisolated let elm: (any ElmIO)? = nil
    let base: HsfzDiagChannel
    let dieAfterWrite: Bool
    private(set) var sent: [[UInt8]] = []
    private var dead = false
    init(_ base: HsfzDiagChannel, dieAfterWrite: Bool) { self.base = base; self.dieAfterWrite = dieAfterWrite }
    func request(_ ecu: ECUTarget, _ uds: [UInt8], timeout: TimeInterval) async throws -> DiagReply {
        if dead { throw LinkError.disconnected }
        sent.append(uds)
        let reply = try await base.request(ecu, uds, timeout: timeout)
        if dieAfterWrite && uds.first == 0x2E { dead = true }
        return reply
    }
    var writes: Int { sent.filter { $0.first == 0x2E }.count }
}

private struct Rig {
    let sim: ECUSimulator
    let spy: Spy
    let store: WorkshopStore
    let recipe: Recipe

    func engine(host: String? = "127.0.0.1", capabilities: TransportCapabilities = .enet, security: (any SecurityAccessProvider)? = nil,
                persist: (@Sendable (Data, String) throws -> URL)? = nil) -> CodingEngine {
        let store = store
        return CodingEngine(channel: spy, host: host, capabilities: capabilities, recipe: recipe, security: security, timeout: 0.5,
                            persist: persist ?? { try store.saveBackup($0, vin: $1) })
    }
    var entry: Recipe.Entry { recipe.entries.first { $0.id == "follow-me-home" }! }
    func block() async -> [UInt8]? { await sim.data(ecu: 0x40, did: 0x3000) }
}

private let original: [UInt8] = [0x00, 0x01, 0x32, 0, 0, 0, 0, 0]
private let changed: [UInt8] = [0x00, 0x01, 0x5A, 0, 0, 0, 0, 0]

private func withRig(_ faults: SimFaults = SimFaults(), dieAfterWrite: Bool = false, _ body: (Rig) async throws -> Void) async throws {
    let sim = ECUSimulator(faults: faults)
    let server = HSFZServer(simulator: sim)
    let bound = try await server.start(port: 0, discoveryPort: 0)
    defer { server.stop() }
    let link = HsfzLink(host: "127.0.0.1", port: bound.tcp)
    try await link.connect()
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    try await body(Rig(sim: sim, spy: Spy(HsfzDiagChannel(link), dieAfterWrite: dieAfterWrite),
                       store: WorkshopStore(root: root), recipe: Recipe.load(#require(sampleRecipeData()))))
    await link.disconnect()
}

private func locks(_ body: () async throws -> some Any) async -> [CodingLock] {
    do { _ = try await body() } catch CodingError.locked(let l) { return l } catch { Issue.record("\(error)") }
    return []
}

@Test func codingWriteVerifyAndRestore() async throws {
    try await withRig { rig in
        let engine = rig.engine()
        let plan = try await engine.plan(rig.entry, value: rig.entry.values[2])
        #expect(plan.changes.map(\.new) == [changed])
        #expect(plan.changes[0].changedOffsets == [2])
        #expect(rig.store.verifyBackup(plan.backup))
        #expect(await rig.spy.writes == 0)
        await #expect(throws: CodingError.notConfirmed) { try await engine.execute(plan, confirmed: false) }
        #expect(await rig.spy.writes == 0)
        try await engine.execute(plan, confirmed: true)
        #expect(await rig.block() == changed)
        #expect(await rig.spy.sent.contains([0x31, 0x01, 0x0F, 0x01]))
        await #expect(throws: CodingError.stale) { try await engine.execute(plan, confirmed: true) }

        let restore = try await engine.restorePlan(from: plan.backup)
        #expect(restore.changes.map(\.new) == [original])
        try await engine.execute(restore, confirmed: true)
        #expect(await rig.block() == original)
        #expect(await rig.spy.sent.allSatisfy { !CodingDenyList.services.contains($0[0]) })
    }
}

@Test func codingBackupMustVerify() async throws {
    try await withRig { rig in
        let url = rig.store.root.appending(path: "bad.json")
        let engine = rig.engine(persist: { _, _ in try Data("{}".utf8).write(to: url); return url })
        await #expect(throws: CodingError.self) { try await engine.plan(rig.entry, value: rig.entry.values[2]) }
        await #expect(throws: CodingError.self) { try await rig.engine().restorePlan(from: url) }
        #expect(await rig.spy.writes == 0)
    }
}

@Test func codingLocks() async throws {
    try await withRig { rig in
        let value = rig.entry.values[2]
        for host in [nil, "192.168.0.10", "169.254.1.1"] as [String?] {
            #expect(await locks { try await rig.engine(host: host).plan(rig.entry, value: value) } == [.realCarDisabled, .recipeNotSimulatorVerified])
        }
        #expect(await locks { try await rig.engine(capabilities: .elmClone).plan(rig.entry, value: value) } == [.adapter])
    }
    var faults = SimFaults()
    faults.lowVoltage = true
    try await withRig(faults) { rig in
        #expect(await locks { try await rig.engine().plan(rig.entry, value: rig.entry.values[2]) } == [.lowVoltage(11.8)])
    }
    faults = SimFaults()
    faults.ignitionOff = true
    try await withRig(faults) { rig in
        #expect(await locks { try await rig.engine().plan(rig.entry, value: rig.entry.values[2]) } == [.ignitionOff])
    }
    // Model year L = 2020.
    #expect(CodingLock.evaluate(simulator: true, recipeVerified: true, capabilities: .enet, vin: "WBA8E9C05LA123456", voltage: 13) == [.signedCoding])
}

@Test func codingDenyListAndRecipeOnly() async throws {
    let text = String(decoding: try #require(sampleRecipeData()), as: UTF8.self)
    func entry(_ replace: String, _ with: String) throws -> Recipe.Entry {
        try Recipe.load(Data(text.replacingOccurrences(of: replace, with: with).utf8)).entries[0]
    }
    #expect(CodingDenyList.reason(try entry("Welcome lights", "Welcome lights")) == nil)
    for label in ["Odometer value", "Mileage", "Immobilizer", "ISN sync", "Key learning"] {
        #expect(CodingDenyList.reason(try entry("Welcome lights", label)) != nil)
    }
    #expect(CodingDenyList.reason(try entry(#""did": "3000""#, #""did": "F190""#)) != nil)
    #expect(CodingDenyList.reason(try entry(#""ecu": "40", "cafd": "00000F35", "version": "7.1.0", "did": "3000""#,
                                            #""ecu": "60", "cafd": "00000C61", "version": "7.1.0", "did": "D10C""#)) == "KOMBI mileage DID")
    let erase = try entry(#""mask": "01","#, #""mask": "01", "routine": "FF00","#)
    #expect(CodingDenyList.reason(erase) == "forbidden routine")
    try await withRig { rig in
        let foreign = try entry(#""offset": 0, "mask": "01""#, #""offset": 3, "mask": "01""#)
        await #expect(throws: CodingError.notInRecipe) { try await rig.engine().plan(foreign, value: foreign.values[1]) }
        await #expect(throws: UdsError.self) { try await UdsClient(channel: rig.spy, ecu: 0x40).forbidden([0x34, 0x00]) }
        #expect(await rig.spy.writes == 0)
    }
}

@Test func codingRollsBackOnWrongReadBack() async throws {
    var faults = SimFaults()
    faults.wrongReadBack = true
    try await withRig(faults) { rig in
        let engine = rig.engine()
        let plan = try await engine.plan(rig.entry, value: rig.entry.values[2])
        do { try await engine.execute(plan, confirmed: true); Issue.record("no error") }
        catch CodingError.rolledBack {}
        #expect(await rig.block() == original)
        #expect(await rig.spy.writes == 2)
    }
}

@Test func codingReportsFailedRollback() async throws {
    try await withRig(dieAfterWrite: true) { rig in
        let engine = rig.engine()
        let plan = try await engine.plan(rig.entry, value: rig.entry.values[2])
        do { try await engine.execute(plan, confirmed: true); Issue.record("no error") }
        catch CodingError.rollbackFailed(let backup, _) { #expect(backup == plan.backup) }
    }
}

@Test func codingSecurityAccess() async throws {
    var faults = SimFaults()
    faults.requireSecurity = true
    try await withRig(faults) { rig in
        let blocked = rig.engine()
        let plan = try await blocked.plan(rig.entry, value: rig.entry.values[2])
        await #expect(throws: CodingError.securityAccessUnavailable) { try await blocked.execute(plan, confirmed: true) }
        #expect(await rig.block() == original)
        try await rig.engine(security: ToyKey()).execute(plan, confirmed: true)
        #expect(await rig.block() == changed)
    }
}

// MARK: digital twin

private let twinJSON = """
{"modules": {
 "10": {"present": true, "name": "ZGW", "identifiers": {}, "coding_blocks": {}},
 "40": {"present": true, "name": "BDC", "identifiers": {"F18C": "3838"}, "coding_blocks": {
   "3063": {"raw_hex": "0e278900", "meaning_status": "CAFD 000017BE (BDC)"}}}}}
"""

private func withTwin(_ faults: SimFaults = SimFaults(), _ body: (Rig, CodingEngine, Recipe.Entry) async throws -> Void) async throws {
    let sim = ECUSimulator(faults: faults, twin: try TwinCar.ecus(from: Data(twinJSON.utf8)))
    let server = HSFZServer(simulator: sim)
    let bound = try await server.start(port: 0, discoveryPort: 0)
    defer { server.stop() }
    let link = HsfzLink(host: "127.0.0.1", port: bound.tcp)
    try await link.connect()
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let change = StagedChange(title: ["en": "t"], module: "0x40", group: "3063", cafd: "000017BE", startByte: 2, mask: "11111111b",
                              options: [.init(code: "89", label: ["en": "a"]), .init(code: "5A", label: ["en": "b"])], newCode: "5A")
    let staged = try #require(Recipe.staged([change]))
    let store = WorkshopStore(root: root)
    let spy = Spy(HsfzDiagChannel(link), dieAfterWrite: false)
    let engine = CodingEngine(channel: spy, host: "127.0.0.1", capabilities: .enet, recipe: staged.recipe, timeout: 0.5,
                              persist: { try store.saveBackup($0, vin: $1) })
    try await body(Rig(sim: sim, spy: spy, store: store, recipe: staged.recipe), engine, staged.recipe.entries[0])
    await link.disconnect()
}

@Test func twinCatalogChangeWritesAndReadsBack() async throws {
    try await withTwin { rig, engine, entry in
        let plan = try await engine.plan(entry, value: entry.values[1])
        #expect(await rig.sim.data(ecu: 0x40, did: 0x3063) == [0x0E, 0x27, 0x89, 0x00])
        try await engine.execute(plan, confirmed: true)
        #expect(await rig.sim.data(ecu: 0x40, did: 0x3063) == [0x0E, 0x27, 0x5A, 0x00])
    }
}

@Test func twinReadBackMismatchRollsBack() async throws {
    var faults = SimFaults()
    faults.wrongReadBack = true
    try await withTwin(faults) { rig, engine, entry in
        let plan = try await engine.plan(entry, value: entry.values[1])
        await #expect(throws: CodingError.self) { try await engine.execute(plan, confirmed: true) }
        #expect(await rig.sim.data(ecu: 0x40, did: 0x3063) == [0x0E, 0x27, 0x89, 0x00])
    }
}

// MARK: catalog / multi-byte

private struct CatField: Decodable {
    let ecu: String, module: String, cafd: String, group: String, name: String, value_format: String
    let start_byte: Int, end_byte: Int, mask: String
    let possible_values: [CatValue]?
    let current_value_hex: String?
    struct CatValue: Decodable { let code: String; let label: [String: String] }
    var values: [CatValue] { possible_values ?? [] }
}
private struct CatCategory: Decodable { let features: [CatField] }
private struct Catalog: Decodable { let categories: [String: CatCategory] }

private func catalogFields() throws -> [CatField] {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "docs/gizli-ozellikler-katalog.json")
    return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url)).categories.values.flatMap(\.features)
}

private func change(_ f: CatField, newCode: String, title: String = "t") -> StagedChange {
    StagedChange(title: ["en": title], module: f.module, group: f.group, cafd: f.cafd, startByte: f.start_byte, endByte: f.end_byte, mask: f.mask,
                 options: f.values.map { .init(code: $0.code, label: $0.label) }, newCode: newCode)
}

private func withCatalogTwin(blocks: [(module: String, group: String, cafd: String, hex: String)], recipe: Recipe,
                             _ body: (ECUSimulator, CodingEngine, WorkshopStore) async throws -> Void) async throws {
    var mods: [String: [String: String]] = [:], raw: [String: [String: [String: String]]] = [:]
    for b in blocks {
        let key = String(b.module.dropFirst(2))
        raw[key, default: [:]][b.group] = ["raw_hex": b.hex, "meaning_status": "CAFD \(b.cafd) (X)"]
        mods[key] = [:]
    }
    var modules: [String: Any] = ["10": ["present": true, "name": "ZGW", "identifiers": [String: String](), "coding_blocks": [String: String]()] as [String: Any]]
    for key in mods.keys { modules[key] = ["present": true, "name": "M", "identifiers": ["F18C": "3838"], "coding_blocks": raw[key]!] as [String: Any] }
    let json = try JSONSerialization.data(withJSONObject: ["modules": modules])
    let sim = ECUSimulator(faults: SimFaults(), twin: try TwinCar.ecus(from: json))
    let server = HSFZServer(simulator: sim)
    let bound = try await server.start(port: 0, discoveryPort: 0)
    defer { server.stop() }
    let link = HsfzLink(host: "127.0.0.1", port: bound.tcp)
    try await link.connect()
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = WorkshopStore(root: root)
    let engine = CodingEngine(channel: Spy(HsfzDiagChannel(link), dieAfterWrite: false), host: "127.0.0.1", capabilities: .enet, recipe: recipe, timeout: 0.5,
                              persist: { try store.saveBackup($0, vin: $1) })
    try await body(sim, engine, store)
    await link.disconnect()
}

@Test func stagedMultiByteRecipe() throws {
    func c(mask: String = "11111111b", end: Int = 3, codes: [String] = ["0000", "007E"]) -> StagedChange {
        StagedChange(title: ["en": "t"], module: "0x40", group: "3063", cafd: "000017BE", startByte: 2, endByte: end, mask: mask,
                     options: codes.map { .init(code: $0, label: ["en": $0]) }, newCode: "007E")
    }
    let r = try #require(Recipe.staged([c()]))
    #expect(r.recipe.entries[0].mask == "FFFF")
    #expect(r.recipe.entries[0].values.map(\.value) == ["0000", "007E"])
    #expect(Recipe.staged([c(mask: "00111111b")]) == nil)
    #expect(try #require(Recipe.staged([c(codes: ["00", "007E", "0001"])])).recipe.entries[0].values.map(\.value) == ["007E", "0001"])
}

@Test func twinMultiByteCatalogFieldWritesAndReadsBack() async throws {
    func ok(_ f: CatField) -> Bool {
        let n = f.end_byte - f.start_byte + 1
        guard n > 1, f.value_format != "raw", f.mask == "11111111b", f.values.count >= 2, f.end_byte <= 14, let cur = f.current_value_hex, cur.count >= 2 * n else { return false }
        guard (UInt16(f.group, radix: 16) ?? 0) <= 0x303F else { return false }
        return f.values.allSatisfy { $0.code.count == 2 * n } && f.values.contains { $0.code.uppercased() != String(cur.prefix(2 * n)).uppercased() }
    }
    let f = try #require(catalogFields().first(where: ok))
    let n = f.end_byte - f.start_byte + 1
    let cur = String(f.current_value_hex!.prefix(2 * n)).uppercased()
    let new = try #require(f.values.first { $0.code.uppercased() != cur }).code.uppercased()
    var block = [UInt8](repeating: 0x11, count: 16)
    for i in 0..<n { block[f.start_byte + i] = UInt8(cur.dropFirst(2 * i).prefix(2), radix: 16)! }
    let original = block
    let recipe = try #require(Recipe.staged([change(f, newCode: new)])).recipe
    try await withCatalogTwin(blocks: [(f.module, f.group, f.cafd, block.map { String(format: "%02x", $0) }.joined())], recipe: recipe) { sim, engine, _ in
        let plan = try await engine.plan(recipe.entries[0], value: recipe.entries[0].values.first { $0.value == new }!)
        try await engine.execute(plan, confirmed: true)
        let ecu = UInt8(f.module.dropFirst(2), radix: 16)!, did = UInt16(f.group, radix: 16)!
        let after = try #require(await sim.data(ecu: ecu, did: did))
        var expected = original
        for i in 0..<n { expected[f.start_byte + i] = UInt8(new.dropFirst(2 * i).prefix(2), radix: 16)! }
        #expect(after == expected)
    }
}

@Test func catalogRestoreRecipeAndRestore() async throws {
    let all = try catalogFields()
    let names = Dictionary(grouping: all, by: { $0.module + $0.group }).mapValues { Array(Set($0.flatMap { [$0.name] + $0.values.flatMap { $0.label.values } })).sorted().joined(separator: ", ") }
    var seen: Set<String> = [], changes: [StagedChange] = [], picked: [CatField] = []
    for f in all where f.value_format != "raw" && f.start_byte == f.end_byte && !f.values.isEmpty {
        guard seen.insert(f.module + f.group).inserted, let first = f.values.first else { continue }
        let title = "DID \(f.group) of module \(f.module): " + (names[f.module + f.group] ?? "")
        changes.append(StagedChange(title: ["en": title, "tr": title], module: f.module, group: f.group, cafd: f.cafd, startByte: f.start_byte, mask: f.mask,
                                    options: f.values.map { .init(code: $0.code, label: $0.label) }, newCode: first.code))
        picked.append(f)
    }
    let staged = try #require(Recipe.staged(changes))
    #expect(staged.recipe.entries.count == seen.count)
    let denied = Set(staged.recipe.entries.filter { CodingDenyList.reason($0) != nil }.map(\.id.self))
    let deniedDIDs = Set(staged.recipe.entries.filter { CodingDenyList.reason($0) != nil }.map { "\($0.ecu)/\($0.did)" })
    #expect(deniedDIDs.contains("40/3030") && deniedDIDs.contains("40/3003"))
    #expect(denied.count < staged.recipe.entries.count)
    picked = picked.filter { f in !deniedDIDs.contains("\(f.module.dropFirst(2))/\(f.group)") }

    // Twin: one module/DID with two distinct values of a single-byte field.
    let f = try #require(picked.first { $0.module == "0x40" && $0.values.count >= 2 && $0.start_byte < 8 && UInt16($0.group, radix: 16).map { (0x3000...0x303F).contains($0) } == true })
    let m = UInt8(f.mask.replacingOccurrences(of: "b", with: ""), radix: 2)!, shift = m.trailingZeroBitCount
    let a = UInt8(f.values[0].code, radix: 16)! << shift, b = UInt8(f.values[1].code, radix: 16)! << shift
    var block = [UInt8](repeating: 0x00, count: 8); block[f.start_byte] = a
    let recipe = try #require(Recipe.staged([change(f, newCode: f.values[1].code)])).recipe
    try await withCatalogTwin(blocks: [(f.module, f.group, f.cafd, block.map { String(format: "%02x", $0) }.joined())], recipe: recipe) { sim, engine, store in
        let ecu = UInt8(f.module.dropFirst(2), radix: 16)!, did = UInt16(f.group, radix: 16)!
        let plan = try await engine.plan(recipe.entries[0], value: recipe.entries[0].values.first { $0.value == String(format: "%02X", b) }!)
        try await engine.execute(plan, confirmed: true)
        #expect(await sim.data(ecu: ecu, did: did)?[f.start_byte] == b)
        let restore = try await engine.restorePlan(from: plan.backup)
        try await engine.execute(restore, confirmed: true)
        #expect(await sim.data(ecu: ecu, did: did) == block)
    }
}
