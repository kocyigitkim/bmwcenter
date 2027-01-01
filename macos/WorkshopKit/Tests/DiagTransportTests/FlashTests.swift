@testable import BMWCore
import ECUSimCore
import Foundation
import Testing
import WorkshopStore
@testable import DiagTransport

private func engine(_ channel: SimChannel, host: String? = "127.0.0.1", caps: TransportCapabilities = .enet) -> FlashEngine {
    let store = WorkshopStore(root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    return FlashEngine(channel: channel, host: host, capabilities: caps, timeout: 0.5) { try store.saveFlashImage($0, vin: "SIM", name: $1) }
}

private func faults(_ f: (inout SimFaults) -> Void) -> SimFaults { var x = SimFaults(); f(&x); return x }

private func newImage(version: UInt8 = 8) -> [UInt8] {
    var image = BinaryImage(data: Data(SimFlash.demoImage(swfl: 0x2012, version: [7, 1, 0])), name: "t")
    image.bytes[0x1000] ^= 0x01
    image.bytes[12] = version
    try? CRC32Trailer(range: 0...0xFFFB, store: 0xFFFC).fix(&image)
    return image.bytes
}

private func lock(_ body: () async throws -> some Any) async -> [FlashLock]? {
    do { _ = try await body() } catch FlashError.locked(let l) { return l } catch { Issue.record("\(error)") }
    return nil
}

@Test func flashFullFlowOnTwin() async throws {
    let channel = SimChannel(try twinSimulator())
    let e = engine(channel), image = newImage()
    let read = try await e.readFlash(0x12)
    #expect(read.data == SimFlash().bytes)
    let plan = try await e.plan(0x12, image: image)
    #expect(!plan.changed.isEmpty && plan.backup.pathExtension == "bin")
    await #expect(throws: FlashError.notConfirmed) { try await e.execute(plan, confirmed: false) { _ in } }
    try await e.execute(plan, confirmed: true) { _ in }
    let after = try await e.readFlash(0x12).data
    #expect(after == image)
    let id = try await ModuleScanner(channel: channel, timeout: 0.5).identify(0x12)
    #expect(id.programmingCounter == 1)
    #expect(id.svk.first { $0.className == "SWFL" }?.version == "8.1.0")
}

@Test func flashGatesRefuseBeforeSending() async throws {
    let channel = SimChannel(try twinSimulator())
    for host in [nil, "192.168.0.5"] as [String?] {
        #expect(await lock { try await engine(channel, host: host).readFlash(0x12) } == [.notSimulator])
    }
    #expect(await channel.sent.isEmpty)
    #expect(await lock { try await engine(channel).readFlash(0x40) } == [.noFlashMarker])
    #expect(await lock { try await engine(channel, caps: .elmClone).readFlash(0x12) } == [.adapter])
    let low = SimChannel(try twinSimulator(faults { $0.lowVoltage = true }))
    #expect(await lock { try await engine(low).plan(0x12, image: newImage()) } == [.lowVoltage(11.8)])
    await #expect(throws: FlashError.sizeMismatch) { try await engine(channel).plan(0x12, image: [1, 2]) }
    let sent = await channel.sent
    #expect(!sent.contains { $0.first == 0x27 || $0.first == 0x2E })
}

@Test func flashInterruptThenRecover() async throws {
    let channel = SimChannel(try twinSimulator(faults { $0.flashInterruptAt = 520 }))
    let e = engine(channel)
    let plan = try await e.plan(0x12, image: newImage())
    do { try await e.execute(plan, confirmed: true) { _ in }; Issue.record("expected interruption") } catch FlashError.interrupted(let url, _) { #expect(url == plan.backup) }
    try await e.recover(plan)
    let restored = try await e.readFlash(0x12).data
    #expect(restored == SimFlash().bytes)
}

@Test func flashCRCErrorFailsCheck() async throws {
    let e = engine(SimChannel(try twinSimulator(faults { $0.flashCRCError = true })))
    let plan = try await e.plan(0x12, image: newImage())
    await #expect(throws: FlashError.checkFailed) { try await e.execute(plan, confirmed: true) { _ in } }
}
