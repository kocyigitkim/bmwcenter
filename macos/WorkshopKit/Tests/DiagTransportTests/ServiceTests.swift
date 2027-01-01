import DiagCore
import Foundation
import Testing
@testable import DiagTransport

@Test func pollSchedulerTiers() {
    var s = PollScheduler()
    let first = s.due(now: 0, forceAll: true, supported: [])
    for pid in [0x0c, 0x0d, 0x5e, 0x05, 0x33, 0x06] { #expect(first.contains(pid)) }
    let soon = s.due(now: 199, forceAll: false, supported: [])
    for pid in [0x05, 0x33, 0x06] { #expect(!soon.contains(pid)) }
    for t in stride(from: 200.0, through: 5000, by: 200) {
        let due = s.due(now: t, forceAll: false, supported: [])
        #expect(due.contains(0x0c) && due.contains(0x0d))
    }
    #expect(s.due(now: 6000, forceAll: false, supported: []).contains(0x05))
    var filtered = PollScheduler()
    #expect(filtered.due(now: 0, forceAll: true, supported: [0x0c, 0x0d]) == [0x0c, 0x0d])
}

@Test func protocolNumbers() {
    #expect(parseProtocol("A6\r>") == "6")
    #expect(parseProtocol("6\r>") == "6")
    #expect(parseProtocol("A0\r>") == nil)
    #expect(busKind("6") == .can)
    #expect(busKind("3") == .nonCan)
}

@Test func replayDrivesServices() async throws {
    let replay = ReplayTransport(fixture: ReplayFixture(name: "t", frames: [
        .init(request: "0100", response: "41 00 08 18 00 00\r>"),
        .init(request: "ATDPN", response: "A6\r>"),
        .init(request: "010C", response: "41 0C 0C 80\r>"),
        .init(request: "03", response: "43 01 01 33 00 00 00\r>"),
        .init(request: "0101", response: "41 01 81 07 E5 00\r>"),
        .init(request: "04", response: "44\r>"),
    ]))
    let service = ObdService(channel: ElmChannel(replay))
    await service.prepare()
    #expect(await service.protocolNumber == "6")
    #expect(try await service.pollOnce(forceAll: true)[.rpm] == 800)
    guard case .ok(let codes, _) = await service.readDTCs(.stored) else { Issue.record("read failed"); return }
    #expect(codes.map(\.code) == ["P0133"])
    await #expect(throws: DiagnosticConfirmationRequired.self) { try await service.clearDTCs(confirmed: false) }
    #expect(await !replay.sent.contains("04"))
    try await service.clearDTCs(confirmed: true)
}

@Test func mockVehicle() async throws {
    let service = ObdService(channel: ElmChannel(MockTransport(latency: .zero)))
    await service.prepare()
    #expect(await service.readVIN() == MockTransport.vin)
    #expect(await service.readReadiness()?.dtcCount == 2)
    try await service.clearDTCs(confirmed: true)
    #expect(await service.readDTCs(.stored) == .ok(codes: [], ecus: 1))
}

@Test func mode22WithMockECU() async {
    for reject in [false, true] {
        let io = ElmChannel(MockTransport(latency: .zero, rejectBatches: reject, refusedDids: [0x4436, 0x5862, 0x4a6c, 0x4b23]))
        let session = Mode22Session(key: "k", delay: { _ in })
        for i in 1...12 {
            _ = await session.step(io, defs: Mode22.allDefs, plan: Mode22.addressingPlan(), options: .init(forceAll: true, now: 1000 + Double(i) * 600))
        }
        #expect(await session.stats.batching == (reject ? .off : .on))
        #expect(await session.results["m4300"]?.state == .ok)
        #expect(await session.results["m4205"]?.state == .ok)
        #expect(await session.results["m4436"]?.state == .negative)
    }
}

@Test func mode22SimulationCoversTable() {
    for t in stride(from: 0.0, through: 600, by: 7) {
        let s = DriveState(elapsedS: t)
        for r in mode22Table { #expect(Mode22Simulation.bytes(r.did, s)?.count == r.size) }
    }
    #expect(Mode22Simulation.encode(0x4300, 1e6) == [255])
    #expect(Mode22Simulation.encode(0x4600, -1e6) == [0x80, 0x00])
}

private actor FakeAdapter: ElmIO {
    private(set) var sent: [String] = []
    private var header = ""
    private let answer: @Sendable (String, String) -> String
    init(_ answer: @escaping @Sendable (String, String) -> String) { self.answer = answer }
    func writeAndRead(_ command: String, timeout: TimeInterval) async throws -> String {
        sent.append(command)
        if command.hasPrefix("ATSH") { header = String(command.dropFirst(4)) }
        return answer(command, header)
    }
}

private func basic(_ c: String) -> String? {
    c == "ATDPN" ? "A6\r>" : c.hasPrefix("AT") ? "OK\r>" : c == "1003" ? "50 03\r>" : nil
}

@Test func mode22DiscoveryOrder() async {
    let fake = FakeAdapter { c, h in basic(c) ?? (h == "6F1" && c == "224402" ? "612 F1 05 62 44 02 00 B8\r>" : "NO DATA\r>") }
    let session = Mode22Session(key: "k", delay: { _ in })
    let patch = await session.step(ElmChannel(fake), defs: Mode22.allDefs, plan: Mode22.addressingPlan(), options: .init(protocolNumber: "6", now: 1000))
    #expect(abs((patch[.oilTempC] ?? 0) - 90.1) < 0.5)
    #expect(await session.worked == .bmwExt)
    #expect(await Array(fake.sent.suffix(2)) == ["ATFCSM0", "ATSH7DF"])
}

@Test func mode22FunctionalAddsNoCommands() async {
    let fake = FakeAdapter { c, h in basic(c) ?? (h == "7DF" && c == "224402" ? "7F 22 31\r62 44 02 00 B8\r>" : "NO DATA\r>") }
    let session = Mode22Session(key: "k", delay: { _ in })
    let oil = Mode22.allDefs.filter { $0.did == 0x4402 }
    _ = await session.step(ElmChannel(fake), defs: oil, plan: Mode22.addressingPlan(), options: .init(now: 1000))
    #expect(await session.worked == .functional)
    #expect(await fake.sent == ["ATDPN", "ATAL", "ATE0", "ATH0", "ATAR", "ATSH7DF", "224402"])
}
