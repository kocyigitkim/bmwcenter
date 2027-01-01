import DiagTransport
import Foundation

public struct NegativeResponseCode: Sendable, Equatable, CustomStringConvertible {
    public let rawValue: UInt8
    public init(_ rawValue: UInt8) { self.rawValue = rawValue }

    private static let names: [UInt8: String] = [
        0x10: "generalReject", 0x11: "serviceNotSupported", 0x12: "subFunctionNotSupported",
        0x13: "incorrectMessageLengthOrInvalidFormat", 0x14: "responseTooLong", 0x21: "busyRepeatRequest",
        0x22: "conditionsNotCorrect", 0x24: "requestSequenceError", 0x31: "requestOutOfRange",
        0x33: "securityAccessDenied", 0x35: "invalidKey", 0x36: "exceededNumberOfAttempts",
        0x37: "requiredTimeDelayNotExpired", 0x72: "generalProgrammingFailure", 0x78: "responsePending",
        0x7E: "subFunctionNotSupportedInActiveSession", 0x7F: "serviceNotSupportedInActiveSession",
        0x92: "voltageTooHigh", 0x93: "voltageTooLow",
    ]

    public var description: String {
        String(format: "0x%02X ", rawValue) + (Self.names[rawValue] ?? "unknown")
    }
}

public enum UdsError: Error, Equatable, Sendable {
    case negative(service: UInt8, code: NegativeResponseCode)
    case noResponse
    case unexpectedReply([UInt8])
    /// The ECU wants 0x27 and no provider was given.
    case securityAccessUnavailable
    case forbiddenService(UInt8)
}

/// Supplies 0x27 keys. No algorithm ships with the app.
public protocol SecurityAccessProvider: Sendable {
    func key(ecu: UInt8, level: UInt8, seed: [UInt8]) async throws -> [UInt8]
}

public enum DiagnosticSession: UInt8, Sendable { case standard = 0x01, extended = 0x03 }

public enum RoutineAction: UInt8, Sendable { case start = 0x01, stop = 0x02, results = 0x03 }

/// UDS to one ECU over any DiagChannel. Flashing services are deliberately absent.
public struct UdsClient: Sendable {
    private let channel: any DiagChannel
    public let ecu: UInt8
    private let timeout: TimeInterval

    public init(channel: any DiagChannel, ecu: UInt8, timeout: TimeInterval = 3) {
        self.channel = channel
        self.ecu = ecu
        self.timeout = timeout
    }

    /// 0x10.
    public func startSession(_ session: DiagnosticSession) async throws {
        _ = try await send([0x10, session.rawValue], echo: 1)
    }

    /// 0x3E.
    public func testerPresent() async throws {
        _ = try await send([0x3E, 0x00], echo: 1)
    }

    /// 0x22: the data after the echoed DID.
    public func readData(_ did: UInt16) async throws -> [UInt8] {
        try await send([0x22] + bytes(did), echo: 2)
    }

    /// 0x2E.
    func writeData(_ did: UInt16, _ data: [UInt8]) async throws {
        _ = try await send([0x2E] + bytes(did) + data, echo: 2)
    }

    /// 0x31: the routine status record.
    @discardableResult
    func routine(_ action: RoutineAction, _ id: UInt16, _ options: [UInt8] = []) async throws -> [UInt8] {
        try await send([0x31, action.rawValue] + bytes(id) + options, echo: 3)
    }

    /// 0x27: `level` is the odd requestSeed sub-function. An all-zero seed means already unlocked.
    func securityAccess(level: UInt8 = 0x01, provider: (any SecurityAccessProvider)?) async throws {
        guard let provider else { throw UdsError.securityAccessUnavailable }
        let seed = try await send([0x27, level], echo: 1)
        if seed.allSatisfy({ $0 == 0 }) { return }
        let key = try await provider.key(ecu: ecu, level: level, seed: seed)
        _ = try await send([0x27, level &+ 1] + key, echo: 1)
    }

    /// 0x19 02: the bytes after the sub-function (availability mask, then 4-byte records).
    func readDTCs(mask: UInt8 = 0xFF) async throws -> [UInt8] {
        try await send([0x19, 0x02, mask], echo: 1)
    }

    /// 0x14 FF FF FF: clears all DTCs. Internal: only ModuleService calls it, behind the simulator gate.
    func clearDiagnosticInformation() async throws {
        _ = try await send([0x14, 0xFF, 0xFF, 0xFF], echo: 0)
    }

    /// Test seam for the flashing guard.
    func forbidden(_ request: [UInt8]) async throws { _ = try await send(request, echo: 0) }

    private func bytes(_ word: UInt16) -> [UInt8] { [UInt8(word >> 8), UInt8(word & 0xFF)] }

    /// `echo`: how many request bytes after the SID the positive reply repeats. Returns what follows them.
    private func send(_ request: [UInt8], echo: Int) async throws -> [UInt8] {
        let sid = request[0]
        if CodingDenyList.services.contains(sid) { throw UdsError.forbiddenService(sid) }
        let replies = try await channel.request(.module(ecu), request, timeout: timeout).payloads
        let expected = [sid + 0x40] + request.dropFirst().prefix(echo)
        if let reply = replies.first(where: { $0.starts(with: expected) }) { return Array(reply.dropFirst(expected.count)) }
        if let refusal = replies.last(where: { $0.count >= 3 && $0[0] == 0x7F && $0[1] == sid && $0[2] != 0x78 }) {
            throw UdsError.negative(service: sid, code: NegativeResponseCode(refusal[2]))
        }
        // ELM adapters can give up while the ECU is still pending.
        if let other = replies.first(where: { $0.first != 0x7F }) { throw UdsError.unexpectedReply(other) }
        throw UdsError.noResponse
    }
}
