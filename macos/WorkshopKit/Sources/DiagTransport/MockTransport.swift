import DiagCore
import Foundation

/// Simulated adapter and vehicle answering at the ELM command level.
public actor MockTransport: ElmIO {
    public static let vin = "WBA8E9C05JA123456"
    private static let page0 = [0x04, 0x05, 0x0c, 0x0d, 0x0f, 0x11]
    private static let page1 = [0x2f]
    private static let page2 = [0x42, 0x46, 0x49, 0x5c, 0x5e]

    private let startedAt = Date()
    private let latency: Duration
    private var storedDTCs = ["P0301", "P0171"]
    /// Mode 22 answers only on the functional header here.
    private var header = "7DF"
    private let rejectBatches: Bool
    private let refusedDids: Set<Int>
    private let mixedEcu: Bool

    public init(latency: Duration = .milliseconds(30), rejectBatches: Bool = false, refusedDids: Set<Int> = [], mixedEcu: Bool = false) {
        self.latency = latency
        self.rejectBatches = rejectBatches
        self.refusedDids = refusedDids
        self.mixedEcu = mixedEcu
    }

    public func writeAndRead(_ command: String, timeout: TimeInterval) async throws -> String {
        try await Task.sleep(for: latency)
        return simulate(command.uppercased().trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func simulate(_ cmd: String) -> String {
        let drive = DriveState(elapsedS: Date().timeIntervalSince(startedAt))
        let phase = drive.phase

        if cmd == "ATDPN" { return "A6\r>" }
        if cmd == "ATI" { return "ELM327 v1.5\r>" }
        if cmd == "STI" { return "STN1110 v4.0\r>" }
        if cmd == "ATRV" { return "14.1V\r>" }
        if cmd.hasPrefix("ATSH") { header = String(cmd.dropFirst(4)) }
        if cmd.hasPrefix("AT") { return "OK\r>" }
        if cmd == "1003" { return "50 03 00 32 01 F4\r>" }
        if cmd.hasPrefix("22"), [6, 10, 14].contains(cmd.count) { return mode22(cmd, drive) }
        if cmd == "0101" { return reply([0x41, 0x01, (storedDTCs.isEmpty ? 0 : 0x80) | storedDTCs.count, 0x07, 0xE5, 0x00]) }
        if cmd == "0100" { return reply([0x41, 0x00] + Self.bitmask(Self.page0, base: 0x00)) }
        if cmd == "0120" { return reply([0x41, 0x20] + Self.bitmask(Self.page1, base: 0x20)) }
        if cmd == "0140" { return reply([0x41, 0x40] + Self.bitmask(Self.page2, base: 0x40)) }
        if cmd == "0902" { return reply([0x49, 0x02, 0x01] + Self.vin.utf8.map(Int.init)) }
        if cmd == "03" { return dtcFrame(0x43, storedDTCs) }
        if cmd == "07" { return dtcFrame(0x47, []) }
        if cmd == "0A" { return dtcFrame(0x4A, []) }
        if cmd == "04" {
            storedDTCs = []
            return "44\r>"
        }

        let load = max(0, sin(phase * .pi * 2))
        if cmd.hasPrefix("02"), cmd.count == 6, !storedDTCs.isEmpty {
            let frame: [String: [Int]] = ["02": [0x03, 0x01], "04": [90], "05": [128], "0C": [0x23, 0x28], "0D": [62], "11": [70]]
            let pid = String(cmd.dropFirst(2).prefix(2))
            return frame[pid].map { reply([0x42, Int(pid, radix: 16)!, 0] + $0) } ?? "NO DATA\r>"
        }
        let data: [Double]
        switch cmd {
        case "010C": data = word(drive.rpm * 4)
        case "010D": data = [drive.speedKmh]
        case "0105": data = [drive.coolant + 40]
        case "010F": data = [min(drive.coolant, 25) + 40]
        case "0111": data = [30 + load * 150]
        case "012F": data = [0.6 * 255]
        case "0142": data = word(13800 + sin(phase * .pi * 4) * 300)
        case "0146": data = [22 + 40]
        case "0149": data = [(drive.speedKmh / 90) * 255]
        case "015C": data = [min(drive.coolant + 5, 95) + 40]
        case "015E": data = word((0.8 + load * 1.5) * 20)
        case "0104": data = [30 + sin(phase * .pi * 2) * 20]
        default: return "NO DATA\r>"
        }
        return reply([0x41, Int(cmd.suffix(2), radix: 16)!] + data.map { Int(min(255, max(0, $0.rounded()))) })
    }

    private func word(_ v: Double) -> [Double] {
        let n = Int(min(65535, max(0, v.rounded())))
        return [Double(n >> 8), Double(n & 0xff)]
    }

    private func reply(_ bytes: [Int]) -> String { DiagReply(payloads: [bytes.map { UInt8(truncatingIfNeeded: $0) }]).text }

    private func mode22(_ cmd: String, _ drive: DriveState) -> String {
        let hex = Array(cmd.dropFirst(2))
        let dids = stride(from: 0, to: hex.count, by: 4).compactMap { Int(String(hex[$0..<$0 + 4]), radix: 16) }
        if header != "7DF" { return "NO DATA\r>" }
        if dids.count > 1 && rejectBatches { return "7F 22 13\r>" }
        var out: [UInt8] = [0x62]
        for did in dids {
            if refusedDids.contains(did) { return "7F 22 31\r>" }
            guard let bytes = Mode22Simulation.bytes(did, drive) else { return "NO DATA\r>" }
            out += [UInt8(did >> 8), UInt8(did & 0xff)] + bytes
        }
        let parts = out.map(hexByte)
        // Replies over 7 bytes come back as an ELM multi-line ISO-TP dump.
        if parts.count > 7 {
            let count = String(parts.count, radix: 16, uppercase: true)
            var lines = [String(repeating: "0", count: max(0, 3 - count.count)) + count, "0: " + parts[0..<6].joined(separator: " ")]
            for (n, i) in stride(from: 6, to: parts.count, by: 7).enumerated() {
                lines.append("\((n + 1) % 16): " + parts[i..<min(i + 7, parts.count)].joined(separator: " "))
            }
            return lines.joined(separator: "\r") + "\r>"
        }
        let single = parts.joined(separator: " ") + "\r>"
        // A second ECU refuses on the functional address while the DME answers.
        return mixedEcu && dids.count == 1 ? "7F 22 31\r" + single : single
    }

    private static func bitmask(_ pids: [Int], base: Int) -> [Int] {
        var bytes = [0, 0, 0, 0]
        for pid in pids {
            let rel = pid - base - 1
            if rel >= 0 && rel < 32 { bytes[rel / 8] |= 0x80 >> (rel % 8) }
        }
        return bytes
    }

    /// CAN single frame with headers off: service, code count, codes, zero padding.
    private func dtcFrame(_ service: Int, _ codes: [String]) -> String {
        var bytes = [service, codes.count]
        let letters: [Character: Int] = ["P": 0, "C": 1, "B": 2, "U": 3]
        for code in codes {
            let raw = Int(code.dropFirst(), radix: 16)! | (letters[code.first!]! << 14)
            bytes += [raw >> 8, raw & 0xff]
        }
        while bytes.count < 8 { bytes.append(0) }
        return reply(bytes)
    }
}
