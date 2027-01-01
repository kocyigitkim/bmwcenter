import Foundation

/// Full read-only snapshot of the answering modules. Byte values are hex strings.
public struct CodingBackup: Codable, Sendable, Equatable {
    public struct Module: Codable, Sendable, Equatable {
        public let address: String
        public let name: String
        public let vin: String?
        public let svk: String?
        public let blocks: [String: String]
        public let refused: [String: String]
        /// DIDs that gave no usable answer; nil or empty when complete.
        public let failed: [String]?
    }
    public let format: Int
    public let date: Date
    public let vin: String
    /// FA/VO bytes (unverified DID).
    public let vehicleOrder: String?
    public let modules: [Module]
}

public extension ModuleScanner {
    /// Link errors and modules that stop answering throw; single unanswered DIDs are listed in `failed`.
    func backup(vin: String, extra: [UInt8: Set<UInt16>] = [:]) async throws -> CodingBackup {
        func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined() }
        let found = try await scan()
        guard !found.isEmpty else { throw UdsError.noResponse }
        let order = try await vehicleOrder(found)
        var modules: [CodingBackup.Module] = []
        for info in found {
            let dump = try await dump(info.address, extra: extra[info.address] ?? [])
            modules.append(.init(
                address: hex([info.address]), name: info.name, vin: info.vin, svk: info.svkRaw.map(hex),
                blocks: Dictionary(uniqueKeysWithValues: dump.blocks.map { (String(format: "%04X", $0.key), hex($0.value)) }),
                refused: Dictionary(uniqueKeysWithValues: dump.refused.map { (String(format: "%04X", $0.key), hex([$0.value])) }),
                failed: dump.failed.sorted().map { String(format: "%04X", $0) }))
        }
        return CodingBackup(format: 1, date: Date(), vin: vin, vehicleOrder: order.map { hex($0.data) }, modules: modules)
    }
}
