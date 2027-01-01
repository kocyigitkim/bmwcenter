/// Freeze frame — Mode 02. Reply is `42 <PID> <frame> <data...>`.
public struct FreezeFrameValues: Sendable, Equatable, Codable {
    public var triggerCode: String?
    public var rpm, speedKmh, coolantC, engineLoadPct, throttlePct, intakeAirC, mapKpa, mafGs: Double?
    public var fuelTrimShortPct, fuelTrimLongPct: Double?

    public init() {}
    public var hasAnyValue: Bool { self != FreezeFrameValues() }
}

public struct FreezeFramePID: Sendable {
    public let pid: Int
    public let byteCount: Int
    public let apply: @Sendable ([Int], inout FreezeFrameValues) -> Void
}

public enum FreezeFrame {
    private static func toBytes(_ line: String) -> [Int] {
        let tokens = line.tokens
        if tokens.count > 1 {
            return tokens.map(\.hexOnly).filter { $0.count == 2 }.map { Int($0, radix: 16)! }
        }
        return hexPairs((tokens.first ?? "").hexOnly)
    }

    public static func extractBytes(_ response: String, pid: Int, byteCount: Int, frame: Int = 0) -> [Int]? {
        let upper = response.uppercased()
        if upper.contains("NO DATA") || upper.contains("UNABLE TO CONNECT") { return nil }
        for line in upper.replyLines where line != ">" && !line.hasPrefix("SEARCHING") && !line.hasPrefix("OK") {
            let b = toBytes(line)
            guard b.count >= 3 else { continue }
            // The reply may be preceded by a CAN header, so scan for the 42/PID/frame triple.
            for i in 0..<(b.count - 2) where b[i] == 0x42 && b[i + 1] == pid && b[i + 2] == frame {
                let data = Array(b.dropFirst(i + 3).prefix(byteCount))
                if data.count == byteCount { return data }
            }
        }
        return nil
    }

    /// DTC in freeze-frame PID 02 (same two-byte encoding as Mode 03).
    public static func decodeDTC(_ bytes: [Int]) -> String? {
        guard bytes.count >= 2, bytes[0] != 0 || bytes[1] != 0 else { return nil }
        let (a, b) = (bytes[0], bytes[1])
        let letters = ["P", "C", "B", "U"]
        return "\(letters[(a & 0xc0) >> 6])\((a & 0x30) >> 4)\(hexString(a & 0x0f, width: 1))\(hexString(b, width: 2))"
    }

    public static let pids: [FreezeFramePID] = [
        .init(pid: 0x02, byteCount: 2) { b, o in o.triggerCode = decodeDTC(b) },
        .init(pid: 0x04, byteCount: 1) { b, o in o.engineLoadPct = Double(b[0]) * 100 / 255 },
        .init(pid: 0x05, byteCount: 1) { b, o in o.coolantC = Double(b[0] - 40) },
        .init(pid: 0x06, byteCount: 1) { b, o in o.fuelTrimShortPct = Double(b[0] - 128) * (100.0 / 128) },
        .init(pid: 0x07, byteCount: 1) { b, o in o.fuelTrimLongPct = Double(b[0] - 128) * (100.0 / 128) },
        .init(pid: 0x0b, byteCount: 1) { b, o in o.mapKpa = Double(b[0]) },
        .init(pid: 0x0c, byteCount: 2) { b, o in o.rpm = Double(b[0] * 256 + b[1]) / 4 },
        .init(pid: 0x0d, byteCount: 1) { b, o in o.speedKmh = Double(b[0]) },
        .init(pid: 0x0f, byteCount: 1) { b, o in o.intakeAirC = Double(b[0] - 40) },
        .init(pid: 0x10, byteCount: 2) { b, o in o.mafGs = Double(b[0] * 256 + b[1]) / 100 },
        .init(pid: 0x11, byteCount: 1) { b, o in o.throttlePct = Double(b[0]) * 100 / 255 },
    ]

    public static func command(pid: Int, frame: Int = 0) -> String { "02" + hexString(pid, width: 2) + hexString(frame, width: 2) }
}
