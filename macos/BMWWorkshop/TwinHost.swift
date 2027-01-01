import ECUSimCore
import Foundation

/// In-process digital twin: ECUSimulator behind an HSFZ server bound to 127.0.0.1 only.
@MainActor final class TwinHost {
    private var server: HSFZServer?
    private(set) var port: UInt16?

    /// `twinJSON` nil = built-in sample car. Port 6801 if free, else any free port.
    func start(twinJSON: URL?) async throws -> UInt16 {
        stop()
        let twin = try twinJSON.map { try TwinCar.ecus(from: Data(contentsOf: $0)) }
        let server = HSFZServer(simulator: ECUSimulator(twin: twin), host: "127.0.0.1")
        let bound: UInt16
        do { bound = try await server.start(port: 6801, discoveryPort: 0).tcp } catch { bound = try await server.start(port: 0, discoveryPort: 0).tcp }
        self.server = server
        port = bound
        return bound
    }

    func stop() {
        server?.stop()
        server = nil
        port = nil
    }
}
