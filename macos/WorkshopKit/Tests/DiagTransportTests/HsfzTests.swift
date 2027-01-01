@testable import BMWCore
import DiagCore
import ECUSimCore
import Testing
@testable import DiagTransport

private struct InvertingKey: SecurityAccessProvider {
    func key(ecu: UInt8, level: UInt8, seed: [UInt8]) async throws -> [UInt8] { seed.map { ~$0 } }
}

private func withSim(_ faults: SimFaults = SimFaults(), _ body: (HsfzDiagChannel, UInt16) async throws -> Void) async throws {
    let server = HSFZServer(simulator: ECUSimulator(faults: faults))
    let bound = try await server.start(port: 0, discoveryPort: 0)
    defer { server.stop() }
    let link = HsfzLink(host: "127.0.0.1", port: bound.tcp)
    try await link.connect()
    try await body(HsfzDiagChannel(link), bound.udp)
    await link.disconnect()
}

@Test func hsfzDiscoveryAndObd() async throws {
    try await withSim { channel, udp in
        #expect(await HsfzDiscovery.discover(host: "127.0.0.1", port: udp).first?.vin == ECUSimulator.vin)
        let service = ObdService(channel: channel, vehicle: .init(mode22Platform: "k"))
        await service.prepare()
        #expect(await service.readVIN() == ECUSimulator.vin)
        guard case .ok(let codes, _) = await service.readDTCs(.stored) else { Issue.record("DTC read failed"); return }
        #expect(!codes.isEmpty)
        let session = Mode22Session(key: "k", delay: { _ in })
        _ = await session.step(channel, defs: Mode22.allDefs, plan: Mode22.addressingPlan(), options: .init(forceAll: true))
        #expect(await session.worked != nil)
    }
}

@Test func udsWriteWithPendingAndSecurity() async throws {
    var faults = SimFaults()
    faults.requireSecurity = true
    try await withSim(faults) { channel, _ in
        let bdc = UdsClient(channel: channel, ecu: 0x40)
        let old = try await bdc.readData(0x3001)
        await #expect(throws: UdsError.negative(service: 0x2E, code: .init(0x7F))) { try await bdc.writeData(0x3001, old) }
        try await bdc.startSession(.extended)
        try await bdc.securityAccess(provider: InvertingKey())
        try await bdc.writeData(0x3001, [1, 2, 3, 4])
        #expect(try await bdc.readData(0x3001) == [1, 2, 3, 4])
        try await bdc.testerPresent()
        await #expect(throws: UdsError.noResponse) { try await UdsClient(channel: channel, ecu: 0x55, timeout: 0.3).testerPresent() }
    }
}
