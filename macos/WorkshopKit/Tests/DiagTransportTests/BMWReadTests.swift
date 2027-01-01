@testable import BMWCore
import DiagCore
import ECUSimCore
import Foundation
import Testing
import WorkshopStore
@testable import DiagTransport

@Test func moduleScanFeaturesAndBackup() async throws {
    let server = HSFZServer(simulator: ECUSimulator())
    let bound = try await server.start(port: 0, discoveryPort: 0)
    defer { server.stop() }
    let link = HsfzLink(host: "127.0.0.1", port: bound.tcp)
    try await link.connect()
    let scanner = ModuleScanner(channel: HsfzDiagChannel(link), timeout: 0.3)

    let modules = try await scanner.scan()
    #expect(modules.map(\.address) == [0x10, 0x12, 0x40, 0x60, 0x63])
    #expect(modules.allSatisfy { $0.vin == ECUSimulator.vin })
    #expect(modules.first { $0.address == 0x40 }?.svk.last == SVKEntry(processClass: 5, id: "00000F35", version: "7.1.0"))
    #expect(try await scanner.vehicleOrder(modules)?.ecu == 0x10)

    let recipe = try Recipe.load(#require(sampleRecipeData()))
    let states = try await scanner.features(recipe)
    #expect(states.first { $0.id == "follow-me-home" }?.status == .value([0x32]))

    let backup = try await scanner.backup(vin: ECUSimulator.vin)
    #expect(backup.modules.first { $0.address == "40" }?.blocks["3001"] == "00030000")

    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = WorkshopStore(root: root)
    let url = try store.saveBackup(JSONEncoder().encode(backup), vin: backup.vin)
    #expect(store.verifyBackup(url))
    #expect(!FileManager.default.isWritableFile(atPath: url.path))
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
    try Data("{}".utf8).write(to: url)
    #expect(!store.verifyBackup(url))
    await link.disconnect()
}

@Test func recipeValidationRejectsBitsOutsideMask() throws {
    let text = String(decoding: try #require(sampleRecipeData()), as: UTF8.self)
    let bad = text.replacingOccurrences(of: #""value": "01""#, with: #""value": "03""#)
    #expect(throws: RecipeError.self) { try Recipe.load(Data(bad.utf8)) }
}
