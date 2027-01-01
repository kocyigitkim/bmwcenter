@testable import BMWCore
import DiagCore
import ECUSimCore
import Foundation
import Testing
import WorkshopStore
@testable import DiagTransport

/// Calls the simulator directly and records what was sent.
actor SimChannel: DiagChannel {
    nonisolated let elm: (any ElmIO)? = nil
    let sim: ECUSimulator
    private(set) var sent: [[UInt8]] = []
    init(_ sim: ECUSimulator) { self.sim = sim }
    func request(_ ecu: ECUTarget, _ uds: [UInt8], timeout: TimeInterval) async throws -> DiagReply {
        sent.append(uds)
        let target: UInt8 = switch ecu { case .functional, .engine: 0x12; case .module(let a): a }
        guard let replies = await sim.handle(target: target, uds) else { throw LinkError.disconnected }
        return DiagReply(payloads: replies)
    }
}

func twinSimulator(_ faults: SimFaults = SimFaults()) throws -> ECUSimulator {
    let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../docs/arac-okuma-verileri.json").standardized
    return ECUSimulator(faults: faults, twin: try TwinCar.ecus(from: Data(contentsOf: url)))
}

private func resource(_ name: String) throws -> Data {
    try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../BMWWorkshop/Resources/\(name)").standardized)
}

private func hex(_ s: String) -> [UInt8] { bytes(hex: s)! }

@Test func svkParsesRealAndTwinHeaders() {
    let real = hex("010100051711308f04d201000010000000010000022a040c030600000c7c0c44010800000a81005f000800000aa55fbe05050000023f10101f")
    let entries = SVKEntry.parse(real)
    #expect(entries.count == 5)
    #expect(entries.last?.sgbmID == "CAFD_0000023F_016_016_031")
    #expect(SVKHeader.parse(real)?.programmingDate == "2017-11-30")
    #expect(SVKEntry.parse([1, 1, 0, 1, 5, 0, 0, 0xA, 0x10, 1, 0, 0]).count == 1)
    #expect(SVKEntry.parse([1, 1, 0, 9, 5, 0, 0, 0xA, 0x10, 1, 0, 0]).isEmpty)
}

@Test func scanIdentifyAndModuleDTCsOnTwin() async throws {
    let channel = SimChannel(try twinSimulator())
    let scanner = ModuleScanner(channel: channel, timeout: 0.3)
    let found = try await scanner.scan()
    #expect(found.count >= 16)
    #expect(Set(found.map(\.address)).isSuperset(of: [0x01, 0x78, 0x1C]))
    let id = try await scanner.identify(0x12)
    #expect(id.programmingCounter == 0 && id.name == "DME" && id.svk.contains { $0.className == "SWFL" })
    let vin = try await scanner.identify(0x18).vin
    #expect(vin == ECUSimulator.vin)
    let swept = try await scanner.scanAll(0x10...0x12, probeTimeout: 0.2).map(\.address)
    #expect(swept == [0x10, 0x12])
    let dtcs = try await scanner.readDTCs(0x18)
    #expect(dtcs?.first == UDSDTC(code: 0x420641, status: 40))
    await #expect(throws: CodingError.self) { try await ModuleService.clearDTCs(channel: channel, host: nil, ecu: 0x18) }
    await #expect(throws: CodingError.self) { try await ModuleService.clearDTCs(channel: channel, host: "192.168.0.5", ecu: 0x18) }
    try await ModuleService.clearDTCs(channel: channel, host: "127.0.0.1", ecu: 0x18)
    let after = try await scanner.readDTCs(0x18)
    #expect(after == [])
}

@Test func parseDTCsWithAndWithoutPrefix() {
    let a = ModuleScanner.parseDTCs([0xFF, 0x42, 0x06, 0x41, 0x28, 0x80, 0x0B, 0xAA, 0x08])
    #expect(a.map(\.hex) == ["420641", "800BAA"] && a[1].status == 8)
    #expect(ModuleScanner.parseDTCs([0x59, 0x02, 0xFF, 0x42, 0x06, 0x41, 0x28]) == [a[0]])
}

@Test func diffAndBackupCompare() {
    var d1 = CodingDump(), d2 = CodingDump()
    (d1.blocks[0x3000], d2.blocks[0x3000], d2.blocks[0x3001]) = ([0, 1, 2], [0, 9, 2], [7])
    let diff = d1.diff(d2, ecu: 0x40)
    #expect(diff.map(\.did) == [0x3000, 0x3001] && diff[0].changedOffsets == [1] && diff[1].old == nil)
    func backup(_ block: String) -> CodingBackup {
        .init(format: 1, date: Date(), vin: "X", vehicleOrder: nil, modules: [.init(address: "40", name: "", vin: nil, svk: nil, blocks: ["3000": block], refused: [:], failed: nil)])
    }
    #expect(BackupCompare.compare(backup("000102"), backup("000902")).first?.changedOffsets == [1])
    #expect(BackupCompare.compare(backup("000102"), live: [0x40: d1]).isEmpty)
    #expect(BackupCompare.compare(backup("000102"), live: [0x40: d2]).count == 2)
}

@Test func vehicleOrderParseDiffAndEdit() throws {
    var fa = try #require(VehicleOrder.parse("F020#0320*SIM%A83&KCSW$205$494-E1+H2"))
    #expect(fa.series == "F020" && fa.typeKey == "SIM" && fa.paint == "A83" && fa.saCodes == ["205", "494"] && fa.eWords == ["E1"] && fa.hoWords == ["H2"])
    #expect(fa.text == "F020#0320*SIM%A83&KCSW$205$494-E1+H2")
    #expect(VehicleOrder.parse(bytes: Array("F020#0320*SIM$205".utf8) + [0, 0])?.saCodes == ["205"])
    #expect(VehicleOrder.parse(bytes: [0xFF, 0x01]) == nil)
    var other = fa
    #expect(other.add(sa: "609") && !other.add(sa: "60") && !other.add(sa: "609") && other.remove(sa: "205"))
    let d = fa.diff(other)
    #expect(d.added == ["609"] && d.removed == ["205"] && d.header.isEmpty)
    _ = fa.add(sa: "abc")
    #expect(fa.saCodes.contains("ABC"))
}

@Test func catalogAndRecipeFactory() throws {
    let fields = CodingCatalog.load(try resource("gizli-ozellikler-katalog.json"))
    let f = try #require(CodingCatalog.fields(fields, module: 0x40, did: 0x3063).first { $0.editable && $0.start_byte == $0.end_byte })
    let block = [UInt8](repeating: 0, count: f.end_byte + 1)
    #expect(CodingCatalog.decode(f, block: block)?.code == "00")
    #expect(CodingCatalog.decode(f, block: []) == nil)
    let built = try #require(RecipeFactory.field(f, newCode: f.values[0].code))
    #expect(built.entry.did == "3063" && built.recipe.entries.count == 1)

    let raw = try #require(RecipeFactory.raw(module: 0x40, did: 0x3030, old: [0, 0, 0], new: [0, 1, 1], cafd: "0000023F", names: ["Odometer offset"]))
    #expect(raw.entry.offset == 1 && CodingDenyList.reason(raw.entry) != nil)
    let plain = try #require(RecipeFactory.raw(module: 0x40, did: 0x3030, old: [0, 0], new: [0, 1], cafd: "0000023F", names: ["Sidemarker"]))
    #expect(CodingDenyList.reason(plain.entry) == nil)
    #expect(CodingDenyList.reason(try #require(RecipeFactory.raw(module: 0x40, did: 0x3F06, old: [0], new: [1], cafd: "0000023F", names: [])).entry) != nil)
    #expect(RecipeFactory.raw(module: 0x40, did: 0x3030, old: [1], new: [1], cafd: "0000023F", names: []) == nil)
    let restore = try #require(RecipeFactory.blockRestore(module: 0x40, blocks: [0x3003: [1, 2]], cafd: "0000023F", names: [0x3003: ["Immobilizer key"]]))
    #expect(CodingDenyList.reason(restore.entries[0]) != nil)
    #expect(RecipeFactory.cafd(for: SVKEntry.parse([1, 1, 0, 1, 5, 0, 0, 2, 0x3F, 1, 0, 0])) == "0000023F")
}

@Test func egsRelayRoundTrip() {
    for (did, v) in [(UInt16(0xDA26), 53.0), (0xDA33, 14.6), (0xDA34, 706), (0xDA12, 29), (0xDA2C, 40), (0xDA2E, 3)] {
        #expect(abs((EGSRelay.decode(did, EGSRelay.encode(did, v)) ?? -999) - v) < 0.02)
    }
}

@Test func simulatorDTCAndFlashServiceRules() async throws {
    let sim = ECUSimulator()
    func tx(_ r: [UInt8]) async -> [UInt8] { await sim.handle(target: 0x12, r)?.last ?? [] }
    let range: [UInt8] = [0, 0x80, 0, 0, 0, 1, 0, 0]
    #expect(await tx([0x19, 0x02, 0xFF]) == [0x59, 0x02, 0xFF])
    #expect(await tx([0x14, 0xFF, 0xFF, 0xFF]) == [0x54])
    #expect(await tx([0x34, 0, 0x44] + range) == [0x7F, 0x34, 0x7F])          // session 1
    #expect(await tx([0x10, 0x02]).first == 0x50)
    #expect(await tx([0x34, 0, 0x44] + range) == [0x7F, 0x34, 0x24])          // not erased
    #expect(await tx([0x31, 1, 0xFF, 0x00, 0x44] + range) == [0x71, 1, 0xFF, 0, 0])
    #expect(await tx([0x31, 1, 0x02, 0x02, 0, 0, 0, 0]) == [0x71, 1, 2, 2, 1])   // wrong CRC
    #expect(await tx([0x31, 1, 0xFF, 0x01]) == [0x7F, 0x31, 0x22])
    #expect(await tx([0x34, 0, 0x44] + range).first == 0x74)
    #expect(await tx([0x36, 2, 0xAA]) == [0x7F, 0x36, 0x73])                  // wrong counter
    #expect(await tx([0x36, 1, 0xAA]) == [0x76, 1])
    #expect(await tx([0x37]) == [0x77])
    #expect(await tx([0x37]) == [0x7F, 0x37, 0x24])
    #expect(await sim.handle(target: 0x40, [0x34, 0, 0x44] + range)?.last == [0x7F, 0x34, 0x11])
}
