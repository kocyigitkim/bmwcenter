public enum OBDFrameParseResult: Sendable, Equatable {
    case value([Int])
    case noData
    case retry
    case badResponse(String)
    case disconnected
}

public enum DTCReadFailure: String, Sendable { case noData, error, negative, unparseable }

/// `ok` with no codes means the car answered and has none; `failed` means the read failed.
public enum DTCReadResult: Sendable, Equatable {
    case ok(codes: [DTC], ecus: Int)
    case failed(DTCReadFailure)
}

public enum OBDFrameParser {
    /// - Parameter sentCommand: when given, an echo line of that command is filtered out.
    public static func parse(_ response: String, expectedPID: Int, byteCount: Int, sentCommand: String? = nil) -> OBDFrameParseResult {
        let upper = response.uppercased()
        if upper.contains("UNABLE TO CONNECT") { return .disconnected }
        if upper.contains("NO DATA") { return .noData }
        if upper.trimmed == "?" { return .badResponse("?") }
        if upper.contains("STOPPED") || upper.contains("CAN ERROR") || upper.contains("BUFFER FULL") { return .retry }

        let echo = sentCommand?.uppercased().trimmed
        for line in upper.replyLines where !line.hasPrefix("SEARCHING") && line != ">" && !line.hasPrefix("OK") && line != echo {
            if let bytes = extractDataBytes(line, expectedPID: expectedPID, byteCount: byteCount) { return .value(bytes) }
        }
        return .badResponse(response)
    }

    public static func extractDataBytes(_ line: String, expectedPID: Int, byteCount: Int) -> [Int]? {
        // Prefer space-separated tokens (handles 11-bit CAN IDs like "7E8")
        let tokens = line.tokens
        var bytes: [Int] = []
        if tokens.count >= 2, tokens.contains(where: { $0.count == 1 || $0.count == 2 }) {
            for token in tokens {
                let t = token.hexOnly
                if t.isEmpty { continue }
                if t.count == 3 {
                    bytes.append(Int(t.prefix(1), radix: 16)!)
                    bytes.append(Int(t.dropFirst(), radix: 16)!)
                    continue
                }
                if t.count % 2 == 1 { continue }
                bytes += hexPairs(t)
            }
        }
        if bytes.count < 2 + byteCount {
            let hex = line.hexOnly
            if hex.count < 2 + byteCount * 2 { return nil }
            // Drop leading nibble if odd length (common with 7E8… concatenated)
            bytes = hexPairs(String(hex.dropFirst(hex.count % 2)))
        }
        if bytes.count < 2 + byteCount { return nil }

        // Find 41 (mode 01 + 0x40) then PID
        for i in bytes.indices where bytes[i] == 0x41 && i + 1 < bytes.count && bytes[i + 1] == expectedPID {
            let start = i + 2
            let end = start + byteCount
            if end > bytes.count { return nil }
            return Array(bytes[start..<end])
        }
        return nil
    }

    /// Mode 22 positive response: `62 <DID_H> <DID_L> <data…>`.
    public static func parseMode22(_ response: String, did: Int) -> [Int]? {
        let upper = response.uppercased()
        if upper.contains("NO DATA") || upper.contains("UNABLE TO CONNECT") { return nil }
        if upper.trimmed == "?" { return nil }
        let didHi = (did >> 8) & 0xff
        let didLo = did & 0xff

        for line in upper.replyLines where !line.hasPrefix("SEARCHING") && line != ">" && !line.hasPrefix("OK") {
            // Strip ISO-TP continuum prefixes: "0:", "1:", "014:" etc.
            var work = line
            if let colon = work.firstIndex(of: ":") {
                let head = String(work[..<colon]).hexOnly
                if !head.isEmpty && head.count <= 3 { work = String(work[work.index(after: colon)...]).trimmed }
            }
            var bytes: [Int] = []
            for token in work.tokens {
                let t = token.hexOnly
                if t.isEmpty { continue }
                // Only skip real 11-bit ECU addresses (7E0–7EF), not ISO-TP lengths like 00A/014.
                if t.count == 3 && t.hasPrefix("7E") { continue }
                if t.count % 2 == 1 && t.count < 3 { continue }
                bytes += hexPairs(String(t.dropFirst(t.count % 2)))
            }
            if let data = mode22Payload(bytes, didHi, didLo) { return data }
        }

        // Fallback: continuous hex, scan for 62 DID anywhere (skip leading odd nibble).
        let hex = upper.hexOnly
        if hex.count < 8 { return nil }
        for start in 0...1 {
            if let data = mode22Payload(hexPairs(String(hex.dropFirst(start))), didHi, didLo) { return data }
        }
        return nil
    }

    private static func mode22Payload(_ b: [Int], _ hi: Int, _ lo: Int) -> [Int]? {
        guard b.count >= 3 else { return nil }
        for i in 0..<(b.count - 2) where b[i] == 0x62 && b[i + 1] == hi && b[i + 2] == lo {
            return Array(b[(i + 3)...])
        }
        return nil
    }

    /// BMW F30/N13 MEVD1725 oil temp — Mode 22 DID `D3B0`: °C = A − 40.
    public static func bmwOilTempC(_ bytes: [Int]) -> Double? {
        guard let a = bytes.first else { return nil }
        let c = Double(a - 40)
        return c > -40 && c < 160 ? c : nil
    }

    /// Legacy Torque F20/N13 DID `4402`: `(A*256+B)*191.25/255-48`.
    public static func bmwOilTempLegacy4402C(_ bytes: [Int]) -> Double? {
        if bytes.count < 2 { return bmwOilTempC(bytes) }
        let c = Double(bytes[0] * 256 + bytes[1]) * 191.25 / 255.0 - 48.0
        return c > -40 && c < 160 ? c : nil
    }

    /// BMW N13 oil pressure (Mode 22 DID 586F): byte A scales to absolute hPa; gauge bar vs atmosphere.
    public static func bmwOilPressureBar(_ bytes: [Int], ambientBaroKpa: Double? = nil) -> Double? {
        guard let a = bytes.first else { return nil }
        let gauge = (Double(a) * 117.556 - (ambientBaroKpa ?? 101.3) * 10.0) / 1000.0
        return gauge > -0.5 && gauge < 10 ? gauge : nil
    }

    // MARK: - DTC

    private static let letters = ["P", "C", "B", "U"]
    private static let pad: Set<Int> = [0x00, 0x55, 0xaa]

    private static func decodeDtcPairs(_ bytes: [Int]) -> [String] {
        stride(from: 0, to: bytes.count - 1, by: 2).compactMap { i in
            let a = bytes[i], b = bytes[i + 1]
            if a == 0 && b == 0 { return nil }
            return "\(letters[a >> 6])\((a & 0x30) >> 4)\(hexString(((a & 0x0f) << 8) | b, width: 3))"
        }
    }

    /// CAN: first byte is the code count.
    private static func canCodes(_ payload: [Int], strictPad: Bool) -> [String]? {
        guard let n = payload.first, 1 + 2 * n <= payload.count else { return nil }
        if strictPad && !payload.dropFirst(1 + 2 * n).allSatisfy(pad.contains) { return nil }
        return decodeDtcPairs(Array(payload[1..<1 + 2 * n]))
    }

    private static func nonCanCodes(_ payload: [Int]) -> [String]? {
        !payload.isEmpty && payload.count % 2 == 0 ? decodeDtcPairs(payload) : nil
    }

    private static func plausibility(_ codes: [String]) -> Int {
        codes.reduce(0) { $0 + ($1.hasPrefix("P0") || $1.hasPrefix("P2") ? 1 : -1) }
    }

    private static func decodePayload(_ payload: [Int], _ bus: OBDBusKind?) -> [String]? {
        if bus == .can { return canCodes(payload, strictPad: false) }
        if bus == .nonCan { return nonCanCodes(payload) }
        let can = canCodes(payload, strictPad: true)
        let non = nonCanCodes(payload)
        if let can, let non { return plausibility(non) > plausibility(can) ? non : can }
        return can ?? non
    }

    /// Parses a Mode 03 / 07 / 0A reply, per ECU. `bus` is the protocol when known (ATDPN).
    public static func parseDTCReply(_ response: String, service: DTCStatus, bus: OBDBusKind? = nil, sentCommand: String? = nil) -> DTCReadResult {
        let extracted = extractMessages(response, sentCommand: sentCommand)
        let reply = service == .stored ? 0x43 : service == .pending ? 0x47 : 0x4a
        var codes: [String] = []
        var ecus = 0
        var negative: Int?
        var bad = 0
        for m in extracted.messages {
            if m.bytes.first == 0x7f {
                negative = m.bytes.count > 2 ? m.bytes[2] : 0
                continue
            }
            let known = bus == .unknown ? nil : bus
            guard m.bytes.first == reply, m.complete,
                  let decoded = decodePayload(Array(m.bytes.dropFirst()), known ?? (m.kind == .unknown ? nil : m.kind))
            else {
                bad += 1
                continue
            }
            ecus += 1
            for c in decoded where !codes.contains(c) { codes.append(c) }
        }
        if ecus > 0 {
            let now = nowMs()
            return .ok(codes: codes.map { DTC(code: $0, status: service, firstSeen: now) }, ecus: ecus)
        }
        if let negative {
            // 0A (and sometimes 07) is optional: serviceNotSupported / subFunctionNotSupported is a clean "none".
            return service != .stored && (negative == 0x11 || negative == 0x12) ? .ok(codes: [], ecus: 0) : .failed(.negative)
        }
        if bad > 0 { return .failed(.unparseable) }
        if extracted.errorText != nil { return .failed(.error) }
        return service == .stored ? .failed(.noData) : .ok(codes: [], ecus: 0)
    }

    /// Codes only; a failed read yields none.
    public static func parseDTCResponse(_ response: String, status: DTCStatus = .stored) -> [DTC] {
        if case .ok(let codes, _) = parseDTCReply(response, service: status) { return codes }
        return []
    }

    /// ISO-TP multi-frame VIN (Mode 09 PID 02).
    public static func parseVIN(_ response: String) -> String? {
        var hex = ""
        for line in response.uppercased().replyLines where line != ">" {
            var s = Substring(line)
            if let colon = s.firstIndex(of: ":") { s = s[s.index(after: colon)...] }
            // Drop leading length nibble lines like "014"
            if s.count == 3 && s.allSatisfy(\.isHexDigit) { continue }
            hex += String(s).hexOnly
        }
        if hex.count < 6 { return nil }
        let bytes = hexPairs(hex)
        guard let start = bytes.firstIndex(of: 0x49), start + 2 < bytes.count, bytes[start + 1] == 0x02, start + 3 < bytes.count else { return nil }
        let vin = String(bytes[(start + 3)...].filter { $0 >= 32 && $0 < 127 }.map { Character(UnicodeScalar(UInt8($0))) }
            .filter { $0.isLetter || $0.isNumber })
        return vin.count >= 17 ? String(vin.prefix(17)) : nil
    }
}
