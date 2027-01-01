import Foundation

/// A raw duplex byte pipe to an adapter (TCP, serial, BLE, RFCOMM).
public protocol ByteLink: Sendable {
    var name: String { get async }
    /// Terminator the adapter expects; some BLE serial services want CRLF.
    var lineEnding: String { get async }
    /// Opens the link. The stream finishes when the link drops or is closed.
    func open() async throws -> AsyncStream<Data>
    func write(_ data: Data) async throws
    func close() async
}

public enum LinkError: Error, Equatable, Sendable {
    case bluetoothUnavailable, notFound, timeout, disconnected
    case io(String)
}

public struct DiscoveredDevice: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let rssi: Int?
    public init(id: String, name: String, rssi: Int? = nil) {
        self.id = id
        self.name = name
        self.rssi = rssi
    }
}

/// FIFO async mutex.
actor AsyncLock {
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        if waiters.isEmpty { busy = false } else { waiters.removeFirst().resume() }
    }
}
