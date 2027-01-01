import Foundation
import Network

/// One adapter connection's AT state; turns a command line into reply text.
public struct ELMSession: Sendable {
    private let simulator: ECUSimulator
    private var echo = true
    private var linefeed = false
    private var spaces = true
    private var header = "7DF"
    private var extendedAddress: UInt8?

    public init(simulator: ECUSimulator) { self.simulator = simulator }

    /// nil: drop the connection.
    public mutating func reply(to line: String) async -> String? {
        let command = line.uppercased().filter { !$0.isWhitespace }
        let echoed = echo ? line + "\r" : ""
        let body: [String]
        if command == "ATRV" {
            body = ["\(await simulator.voltage)V"]
        } else if command.hasPrefix("AT") {
            body = [at(String(command.dropFirst(2)))]
        } else if command == "STI" {
            body = ["STN1110 v4.0"]
        } else if command.count >= 2, command.allSatisfy(\.isHexDigit) {
            guard let lines = await diagnose(command) else { return nil }
            body = lines
        } else {
            body = ["?"]
        }
        let end = linefeed ? "\r\n" : "\r"
        return echoed + body.joined(separator: end) + end + end + ">"
    }

    private mutating func at(_ c: String) -> String {
        switch c {
        case "Z", "D":
            self = ELMSession(simulator: simulator)
            return c == "Z" ? "ELM327 v1.5" : "OK"
        case "I": return "ELM327 v1.5"
        case "DPN": return "A6"
        case "E0", "E1": echo = c == "E1"
        case "L0", "L1": linefeed = c == "L1"
        case "S0", "S1": spaces = c == "S1"
        case "CEA": extendedAddress = nil
        default:
            if c.hasPrefix("CEA") {
                extendedAddress = UInt8(c.dropFirst(3), radix: 16)
            } else if c.hasPrefix("SH") {
                header = String(c.dropFirst(2))
            }
        }
        return "OK"
    }

    private var target: UInt8? {
        switch header {
        case "7DF": ECUSimulator.functional
        case "7E0": ECUSimulator.dme
        case "6F1": extendedAddress
        default: nil
        }
    }

    private func diagnose(_ command: String) async -> [String]? {
        // An odd trailing digit is the "expected frames" hint.
        let hex = Array(command)
        let bytes = stride(from: 0, to: hex.count - 1, by: 2).compactMap { UInt8(String(hex[$0...$0 + 1]), radix: 16) }
        guard let target else { return ["NO DATA"] }
        guard let replies = await simulator.handle(target: target, bytes) else { return nil }
        // Like a real adapter waiting out 0x78, only the final reply is printed.
        guard let reply = replies.last else { return ["NO DATA"] }
        let parts = reply.map { String(format: "%02X", $0) }
        let separator = spaces ? " " : ""
        if parts.count <= 7 { return [parts.joined(separator: separator)] }
        // ELM multi-line ISO-TP dump.
        var lines = [String(format: "%03X", parts.count), "0: " + parts[0..<6].joined(separator: separator)]
        for (n, i) in stride(from: 6, to: parts.count, by: 7).enumerated() {
            lines.append(String((n + 1) % 16, radix: 16, uppercase: true) + ": " + parts[i..<min(i + 7, parts.count)].joined(separator: separator))
        }
        return lines
    }
}

/// ELM327 Wi-Fi adapter emulator.
public final class ELMServer: @unchecked Sendable {
    private let simulator: ECUSimulator
    private let host: String
    private var tcp: TCPServer?

    public init(simulator: ECUSimulator, host: String = "127.0.0.1") {
        self.simulator = simulator
        self.host = host
    }

    /// Port 0 picks a free one; returns the bound port.
    @discardableResult
    public func start(port: UInt16 = 35000) async throws -> UInt16 {
        let server = try TCPServer(host: host, port: port)
        tcp = server
        let simulator = simulator
        return try await server.start { connection, stream in
            var session = ELMSession(simulator: simulator)
            var buffer = ""
            for await data in stream {
                buffer += String(decoding: data, as: UTF8.self)
                if buffer.utf8.count > 4096 { return }
                while let end = buffer.firstIndex(of: "\r") {
                    let line = buffer[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                    buffer = String(buffer[buffer.index(after: end)...])
                    if line.isEmpty { continue }
                    guard let reply = await session.reply(to: line) else { return }
                    await connection.sendData(Data(reply.utf8))
                }
            }
        }
    }

    public func stop() { tcp?.stop() }
}
