import DiagTransport
import Foundation

/// Module actions that change state. Simulator only.
public enum ModuleService {
    /// 0x14 on one ECU; throws `CodingError.locked([.realCarDisabled])` unless the connection is the simulator.
    public static func clearDTCs(channel: any DiagChannel, host: String?, ecu: UInt8) async throws {
        guard await SimulatorIdentity.matches(channel: channel, host: host, timeout: 2) else { throw CodingError.locked([.realCarDisabled]) }
        try await UdsClient(channel: channel, ecu: ecu, timeout: 2).clearDiagnosticInformation()
    }
}
