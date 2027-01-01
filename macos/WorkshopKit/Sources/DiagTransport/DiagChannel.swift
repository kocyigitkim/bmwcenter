import DiagCore
import Foundation

/// A text command interface to an ELM327-compatible adapter (real, mock or replay).
public protocol ElmIO: Sendable {
    /// Sends one AT/OBD command and returns everything up to the `>` prompt.
    func writeAndRead(_ command: String, timeout: TimeInterval) async throws -> String
}

public enum ECUTarget: Sendable, Equatable {
    /// OBD broadcast.
    case functional
    /// The engine ECU, physically addressed.
    case engine
    /// BMW diagnostic address (0x12 = DME).
    case module(UInt8)
}

/// Reply text in the adapter's hex-line form, which is what the DiagCore parsers read.
public struct DiagReply: Sendable, Equatable {
    public let text: String
    public init(text: String) { self.text = text }
    /// For byte transports (HSFZ): one line per ECU message.
    public init(payloads: [[UInt8]]) {
        text = payloads.isEmpty ? "NO DATA\r>" : payloads.map { $0.map(hexByte).joined(separator: " ") }.joined(separator: "\r") + "\r>"
    }
    /// Reassembled message bytes.
    public var payloads: [[UInt8]] {
        extractMessages(text).messages.filter(\.complete).map { $0.bytes.map { UInt8(truncatingIfNeeded: $0) } }
    }
}

/// The transport-neutral seam: services talk UDS/OBD bytes, ELM or HSFZ carries them.
public protocol DiagChannel: Sendable {
    func request(_ ecu: ECUTarget, _ uds: [UInt8], timeout: TimeInterval) async throws -> DiagReply
    /// Non-nil only for ELM-style adapters, which need AT commands for addressing.
    var elm: (any ElmIO)? { get }
}

func hexByte(_ b: UInt8) -> String { String(format: "%02X", b) }

func hexBytes(_ s: String) -> [UInt8] {
    let c = Array(s)
    return stride(from: 0, to: c.count - 1, by: 2).compactMap { UInt8(String(c[$0...$0 + 1]), radix: 16) }
}

/// DiagChannel over an ELM adapter. Leaves the functional header in place between requests.
public struct ElmChannel: DiagChannel {
    private let io: any ElmIO
    public var elm: (any ElmIO)? { io }
    public init(_ io: any ElmIO) { self.io = io }

    public func request(_ ecu: ECUTarget, _ uds: [UInt8], timeout: TimeInterval) async throws -> DiagReply {
        let command = uds.map(hexByte).joined()
        let setup: [String], restore: [String]
        switch ecu {
        case .functional:
            return DiagReply(text: try await io.writeAndRead(command, timeout: timeout))
        case .engine:
            setup = Mode22.setupCommands(.physical)
            restore = Mode22.restoreCommands(.physical)
        case .module(let address):
            let a = hexByte(address)
            setup = ["ATSH6F1", "ATCEA\(a)", "ATCRA6\(a)", "ATFCSH6F1", "ATFCSD\(a)300000", "ATFCSM1"]
            restore = Mode22.restoreCommands(.bmwExt)
        }
        let result: Result<String, Error>
        do {
            for c in setup where try await io.writeAndRead(c, timeout: 3).contains("?") {
                throw LinkError.io("adapter rejected \(c)")
            }
            result = .success(try await io.writeAndRead(command, timeout: timeout))
        } catch {
            result = .failure(error)
        }
        for c in restore { _ = try? await io.writeAndRead(c, timeout: 3) }
        return DiagReply(text: try result.get())
    }
}
