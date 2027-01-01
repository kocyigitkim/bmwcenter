import Foundation
import Network

/// TCP listener; `serve` runs once per connection.
final class TCPServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "ecusim.tcp")
    private var connections: [NWConnection] = []

    init(host: String, port: UInt16) throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!)
        listener = try NWListener(using: parameters)
    }

    /// Returns the bound port (useful with port 0).
    func start(serve: @escaping @Sendable (NWConnection, AsyncStream<Data>) async -> Void) async throws -> UInt16 {
        let queue = queue
        listener.newConnectionHandler = { [weak self] connection in
            self?.connections.append(connection)
            let (stream, output) = AsyncStream.makeStream(of: Data.self)
            connection.start(queue: queue)
            Self.receive(connection, output)
            Task {
                await serve(connection, stream)
                connection.cancel()
            }
        }
        let (states, input) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { input.yield($0) }
        listener.start(queue: queue)
        for await state in states {
            switch state {
            case .ready: return listener.port!.rawValue
            case .failed(let error), .waiting(let error): throw error
            case .cancelled: throw CancellationError()
            default: continue
            }
        }
        throw CancellationError()
    }

    private static func receive(_ c: NWConnection, _ output: AsyncStream<Data>.Continuation) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { data, _, complete, error in
            if let data, !data.isEmpty { output.yield(data) }
            if complete || error != nil { output.finish() } else { receive(c, output) }
        }
    }

    func stop() {
        queue.sync {
            listener.cancel()
            connections.forEach { $0.cancel() }
            connections = []
        }
    }
}

extension NWConnection {
    func sendData(_ data: Data) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            send(content: data, completion: .contentProcessed { _ in done.resume() })
        }
    }
}
