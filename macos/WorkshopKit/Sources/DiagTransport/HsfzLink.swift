import Foundation

/// One HSFZ TCP connection to the car's gateway: framing, acks, alive checks and 0x78 pending.
public actor HsfzLink {
    public static let port: UInt16 = 6801

    private let link: any ByteLink
    private let pendingTimeout: TimeInterval
    private let lock = AsyncLock()
    private var reader: Task<Void, Never>?
    private var buffer: [UInt8] = []
    private var isOpen = false
    private var waiter: (target: UInt8, request: [UInt8], reply: CheckedContinuation<[UInt8]?, Error>)?
    private var timer: Task<Void, Never>?

    public init(link: any ByteLink, pendingTimeout: TimeInterval = 5) {
        self.link = link
        self.pendingTimeout = pendingTimeout
    }

    public init(host: String, port: UInt16 = HsfzLink.port) {
        self.init(link: TCPLink(host: host, port: port))
    }

    public func connect() async throws {
        let stream = try await link.open()
        buffer = []
        isOpen = true
        reader = Task { [weak self] in
            for await data in stream { await self?.received(data) }
            if !Task.isCancelled { await self?.dropped() }
        }
    }

    public func disconnect() async {
        reader?.cancel()
        dropped()
        await link.close()
    }

    /// The final reply of `target`, or nil when it stays silent for `timeout`.
    public func request(target: UInt8, _ uds: [UInt8], timeout: TimeInterval) async throws -> [UInt8]? {
        guard !uds.isEmpty else { throw LinkError.io("empty request") }
        await lock.acquire()
        do {
            let reply = try await exchange(target, uds, timeout)
            await lock.release()
            return reply
        } catch {
            await lock.release()
            throw error
        }
    }

    private func exchange(_ target: UInt8, _ uds: [UInt8], _ timeout: TimeInterval) async throws -> [UInt8]? {
        guard isOpen else { throw LinkError.disconnected }
        let frame = HSFZFrame.encode(HSFZFrame.diagnostic, [HSFZFrame.tester, target] + uds)
        return try await withCheckedThrowingContinuation { continuation in
            waiter = (target, uds, continuation)
            arm(timeout)
            Task {
                do { try await link.write(frame) } catch { finish(.failure(error)) }
            }
        }
    }

    private func arm(_ timeout: TimeInterval) {
        timer?.cancel()
        timer = Task {
            try? await Task.sleep(for: .seconds(timeout))
            if !Task.isCancelled { finish(.success(nil)) }
        }
    }

    private func finish(_ result: Result<[UInt8]?, Error>) {
        guard let current = waiter else { return }
        waiter = nil
        timer?.cancel()
        current.reply.resume(with: result)
    }

    private func received(_ data: Data) async {
        buffer += data
        while let frame = HSFZFrame.decode(&buffer) {
            switch frame.control {
            case HSFZFrame.aliveCheck:
                try? await link.write(HSFZFrame.encode(HSFZFrame.aliveCheck, [0x00, HSFZFrame.tester]))
            case HSFZFrame.diagnostic:
                diagnostic(frame.payload)
            case HSFZFrame.acknowledge:
                break // only says the gateway took the request
            case 0x0040...0x00FF:
                finish(.failure(LinkError.io(String(format: "HSFZ error 0x%02X", frame.control))))
            default:
                break
            }
        }
        // A length this large is garbage: the stream cannot be resynchronised.
        if buffer.count > 70_000 { await disconnect() }
    }

    private func diagnostic(_ payload: [UInt8]) {
        guard let w = waiter, payload.count >= 3, payload[0] == w.target, payload[1] == HSFZFrame.tester else { return }
        let reply = Array(payload.dropFirst(2)), sid = w.request[0]
        if reply.count >= 3, reply[0] == 0x7F, reply[1] == sid {
            if reply[2] == 0x78 { arm(pendingTimeout) } else { finish(.success(reply)) }
            return
        }
        guard reply[0] == sid &+ 0x40 else { return }
        // A late answer to an earlier read must not pass for this one.
        if sid == 0x22, w.request.count >= 3, !reply.dropFirst().starts(with: w.request[1...2]) { return }
        finish(.success(reply))
    }

    private func dropped() {
        isOpen = false
        finish(.failure(LinkError.disconnected))
    }
}

/// DiagChannel over ENET. OBD (functional and engine) goes to the DME.
public struct HsfzDiagChannel: DiagChannel {
    public static let dme: UInt8 = 0x12

    private let link: HsfzLink
    public var elm: (any ElmIO)? { nil }
    public let capabilities = TransportCapabilities.enet

    public init(_ link: HsfzLink) { self.link = link }

    public func request(_ ecu: ECUTarget, _ uds: [UInt8], timeout: TimeInterval) async throws -> DiagReply {
        let target = switch ecu {
        case .functional, .engine: Self.dme
        case .module(let address): address
        }
        let reply = try await link.request(target: target, uds, timeout: timeout)
        return DiagReply(payloads: reply.map { [$0] } ?? [])
    }
}
