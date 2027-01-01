import Foundation
import Network

/// Wi-Fi ELM327 adapters.
public actor TCPLink: ByteLink {
    public static let defaultHost = "192.168.0.10"
    public static let defaultPort: UInt16 = 35000

    public let name: String
    public let lineEnding = "\r"
    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "workshop.tcp")
    private var connection: NWConnection?

    public init(host: String = TCPLink.defaultHost, port: UInt16 = TCPLink.defaultPort) {
        self.host = host
        self.port = port
        name = "\(host):\(port)"
    }

    public func open() async throws -> AsyncStream<Data> {
        close()
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw LinkError.io("bad port") }
        let c = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        connection = c
        let (states, stateInput) = AsyncStream.makeStream(of: NWConnection.State.self)
        c.stateUpdateHandler = { stateInput.yield($0) }
        c.start(queue: queue)
        let timeout = Task {
            try await Task.sleep(for: .seconds(8))
            stateInput.finish()
        }
        defer { timeout.cancel() }
        for await state in states {
            switch state {
            case .ready:
                let (stream, output) = AsyncStream.makeStream(of: Data.self)
                c.stateUpdateHandler = { state in
                    if case .failed = state { output.finish() }
                    if case .cancelled = state { output.finish() }
                }
                Self.receive(c, output)
                return stream
            case .failed(let error), .waiting(let error):
                close()
                throw LinkError.io(error.localizedDescription)
            default: continue
            }
        }
        close()
        throw LinkError.timeout
    }

    private static func receive(_ c: NWConnection, _ output: AsyncStream<Data>.Continuation) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, complete, error in
            if let data, !data.isEmpty { output.yield(data) }
            if complete || error != nil { output.finish() } else { receive(c, output) }
        }
    }

    public func write(_ data: Data) async throws {
        guard let connection else { throw LinkError.disconnected }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error { cont.resume(throwing: LinkError.io(error.localizedDescription)) } else { cont.resume() }
            })
        }
    }

    public func close() {
        connection?.cancel()
        connection = nil
    }
}
