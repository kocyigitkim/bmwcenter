import Foundation

/// A recorded request/response exchange.
public struct ReplayFrame: Codable, Equatable, Sendable {
    public let request: String
    public let response: String
    public init(request: String, response: String) {
        self.request = request
        self.response = response
    }
}

public struct ReplayFixture: Codable, Equatable, Sendable {
    public let name: String
    public let frames: [ReplayFrame]
    public init(name: String, frames: [ReplayFrame]) {
        self.name = name
        self.frames = frames
    }
}

public struct SessionEntry: Codable, Equatable, Sendable {
    public let timestamp: Date
    public let request: String
    /// Nil when the exchange failed.
    public let response: String?
    public let error: String?
}

/// TX/RX log of one session.
public actor SessionLog {
    public private(set) var entries: [SessionEntry] = []
    private var listeners: [AsyncStream<SessionEntry>.Continuation] = []
    private let limit: Int

    public init(limit: Int = 50_000) { self.limit = limit }

    public func append(_ request: String, response: String?, error: String? = nil) {
        let entry = SessionEntry(timestamp: Date(), request: request, response: response, error: error)
        entries.append(entry)
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
        for l in listeners { l.yield(entry) }
    }

    public func updates() -> AsyncStream<SessionEntry> {
        let (stream, input) = AsyncStream.makeStream(of: SessionEntry.self, bufferingPolicy: .bufferingNewest(1000))
        listeners.append(input)
        return stream
    }

    public func fixture(name: String) -> ReplayFixture {
        ReplayFixture(name: name, frames: entries.compactMap { e in e.response.map { ReplayFrame(request: e.request, response: $0) } })
    }
}

public struct LoggingIO: ElmIO {
    private let base: any ElmIO
    private let log: SessionLog
    public init(_ base: any ElmIO, log: SessionLog) {
        self.base = base
        self.log = log
    }

    public func writeAndRead(_ command: String, timeout: TimeInterval) async throws -> String {
        do {
            let response = try await base.writeAndRead(command, timeout: timeout)
            await log.append(command, response: response)
            return response
        } catch {
            await log.append(command, response: nil, error: "\(error)")
            throw error
        }
    }
}

/// Same logging for byte channels (HSFZ), which have no AT text.
public struct LoggingChannel: DiagChannel {
    private let base: any DiagChannel
    private let log: SessionLog
    public var elm: (any ElmIO)? { base.elm }
    public init(_ base: any DiagChannel, log: SessionLog) {
        self.base = base
        self.log = log
    }

    public func request(_ ecu: ECUTarget, _ uds: [UInt8], timeout: TimeInterval) async throws -> DiagReply {
        let command = "\(ecu) " + uds.map { String(format: "%02X", $0) }.joined()
        do {
            let reply = try await base.request(ecu, uds, timeout: timeout)
            await log.append(command, response: reply.text)
            return reply
        } catch {
            await log.append(command, response: nil, error: "\(error)")
            throw error
        }
    }
}

/// Replays a fixture. Repeated commands consume recorded replies in order, then repeat the last one.
public actor ReplayTransport: ElmIO {
    private var replies: [String: [String]] = [:]
    public private(set) var sent: [String] = []

    public init(fixture: ReplayFixture) {
        for f in fixture.frames { replies[Self.normalize(f.request), default: []].append(f.response) }
    }

    public func writeAndRead(_ command: String, timeout: TimeInterval) async throws -> String {
        let key = Self.normalize(command)
        sent.append(key)
        guard let queue = replies[key], let first = queue.first else {
            return key.hasPrefix("AT") ? "OK\r>" : "NO DATA\r>"
        }
        if queue.count > 1 { replies[key]?.removeFirst() }
        return first
    }

    private static func normalize(_ c: String) -> String { c.uppercased().trimmingCharacters(in: .whitespacesAndNewlines) }
}
