/// BMW Mode 22 (UDS ReadDataByIdentifier) over an ELM327: pure parts (definitions, commands, parsing).
/// `functional`: 7DF. `physical`: 7E0. `bmwExt`: tester 6F1 -> DME 12, reply 612.
public enum Mode22Addressing: String, Sendable, Codable { case functional, physical, bmwExt }
public enum Mode22Tier: String, Sendable { case fast, medium, slow, rare }

public struct Mode22Def: Sendable, Identifiable {
    public let id: String
    public let did: Int
    /// i18n key of the name.
    public let nameKey: String
    public let group: String
    public let size: Int
    public let unit: String
    public let tier: Mode22Tier
    /// Polled while driving; the rest only while the raw screen is open.
    public let poll: Bool
    /// Unverified DIDs: always asked on their own.
    public let single: Bool
    public let formula: String
    /// Snapshot field this feeds, if any.
    public let key: MetricKey?
    /// Value in `unit` (table scaling).
    public let decode: @Sendable ([Int]) -> Double?
    /// Table value -> snapshot value; the closure argument reads another DID's latest good value.
    public let toSnapshot: (@Sendable (Double, (Int) -> Double?) -> Double?)?
}

public enum Mode22Reply: Sendable, Equatable {
    case value([Int])
    case negative(nrc: Int)
    case pending, noData, unsupported, error
}

public struct Mode22Status: Sendable, Equatable {
    public enum State: String, Sendable { case idle, ok, noReply, negative, adapterUnsupported, protocolMismatch = "protocol" }
    public var state: State
    public var addressing: Mode22Addressing?
    public var nrc: Int?

    public init(state: State, addressing: Mode22Addressing? = nil, nrc: Int? = nil) {
        self.state = state
        self.addressing = addressing
        self.nrc = nrc
    }
}

public enum Mode22ResultState: String, Sendable { case waiting, ok, negative, noData, error }

/// The latest raw outcome for one DID, for the raw Mode 22 screen.
public struct Mode22Result: Sendable, Equatable {
    public var state: Mode22ResultState
    public var nrc: Int?
    /// Payload after `62 hi lo`.
    public var raw: [Int]?
    public var rawText: String?
    public var value: Double?
    public var header: String?
    /// "direct" or "dynamic".
    public var method: String?
    public var okAt: Double?
    public var triedAt: Double?

    public init(state: Mode22ResultState) { self.state = state }
}

public struct Mode22Stats: Sendable, Equatable {
    public enum Batching: String, Sendable { case on, off, untested }
    public var batching: Batching
    public var msPerRequest: Double?
    public var fullRefreshMs: Double?

    public init(batching: Batching, msPerRequest: Double? = nil, fullRefreshMs: Double? = nil) {
        self.batching = batching
        self.msPerRequest = msPerRequest
        self.fullRefreshMs = fullRefreshMs
    }
}

private struct SnapshotMapping: Sendable {
    var key: MetricKey?
    var tier: Mode22Tier
    var conv: (@Sendable (Double, (Int) -> Double?) -> Double?)?
}

private let boost: @Sendable (Double, (Int) -> Double?) -> Double? = { v, val in val(0x4201).map { (v - $0) / 10 } }

private let snapshotMap: [Int: SnapshotMapping] = [
    0x4402: .init(key: .oilTempC, tier: .medium),
    0x4650: .init(key: .transmissionOilTempC, tier: .slow),
    0x586f: .init(key: .oilPressureBar, tier: .medium, conv: { v, _ in v / 1000 }),
    0x4201: .init(tier: .slow), // ambient pressure, the reference for the two boost values
    0x4205: .init(key: .boostActualKpa, tier: .fast, conv: boost),
    0x4ab0: .init(key: .boostSetpointKpa, tier: .medium, conv: boost),
    0x58ef: .init(key: .fuelRailBar, tier: .medium, conv: { v, _ in v * 10 }),
    0x58f3: .init(key: .lowPressureFuelBar, tier: .medium, conv: { v, _ in v / 100 }),
    0x4506: .init(key: .vanosIntakeDeg, tier: .medium),
    0x4507: .init(key: .vanosExhaustDeg, tier: .medium),
    0x4abc: .init(key: .mafKgh, tier: .fast),
    0x460f: .init(key: .batterySocPct, tier: .slow),
    0x4a49: .init(key: .timingMode22Deg, tier: .fast),
    0x4600: .init(key: .throttleMode22Pct, tier: .fast),
    0x480b: .init(key: .pedalMode22Pct, tier: .fast),
    0x4300: .init(key: .coolantMode22C, tier: .slow),
    0x5817: .init(key: .ambientMode22C, tier: .slow),
]

private func formula(_ r: Mode22Row) -> String {
    let base = r.size == 1 ? "A" : r.size == 2 ? "(A*256+B)" : "(A*2^24+B*2^16+C*256+D)"
    let add = r.add == 0 ? "" : " \(r.add < 0 ? "-" : "+") \(jsNumber(abs(r.add)))"
    return "\(r.signed ? "signed " : "")\(base)*\(jsNumber(r.mul))\(add)"
}

private func decodeRow(_ r: Mode22Row, _ bytes: [Int]) -> Double? {
    guard bytes.count >= r.size else { return nil }
    var raw = bytes.prefix(r.size).reduce(0) { $0 * 256 + $1 }
    if r.signed && raw >= 1 << (8 * r.size - 1) { raw -= 1 << (8 * r.size) }
    return Double(raw) * r.mul + r.add
}

public enum Mode22 {
    public static let tierMs: [Mode22Tier: Double] = [.fast: 500, .medium: 2000, .slow: 5000, .rare: 30_000]
    public static let retryMs: Double = 30_000
    public static let tripSlowMs: Double = 15_000
    public static let rediscoverMs: Double = 12_000
    public static let minDiscoverGapMs: Double = 3000
    /// OFF: the define request needs ISO-TP, which a plain ELM327 cannot send.
    public static let dynamicFallbackEnabled = false
    public static let groups = ["oil", "boost", "fuel", "ignition", "valvetrain", "temps", "electrical", "drivetrain", "other", "experimental"]

    public static let allDefs: [Mode22Def] = mode22Table.map(makeDef)

    private static func makeDef(_ r: Mode22Row) -> Mode22Def {
        let hex = String(r.did, radix: 16, uppercase: true)
        let m: SnapshotMapping? = snapshotMap[r.did]
        // Oil temperature keeps its plausibility window and one-byte fallback.
        let decode: @Sendable ([Int]) -> Double? = { bytes in
            r.did == 0x4402 ? OBDFrameParser.bmwOilTempLegacy4402C(bytes) : decodeRow(r, bytes)
        }
        let tier: Mode22Tier = m?.tier ?? .rare
        return Mode22Def(id: "m" + hex, did: r.did, nameKey: "m22." + hex.lowercased(), group: r.group, size: r.size, unit: r.unit,
                         tier: tier, poll: m != nil, single: r.group == "experimental", formula: formula(r), key: m?.key,
                         decode: decode, toSnapshot: m?.conv)
    }

    /// Values a vehicle profile's `pidPack` enables. Universal profiles have none.
    public static func defs(pidPack: String?) -> [Mode22Def] {
        pidPack == "bmwFSeries" || pidPack == "bmwF30N13" ? allDefs : []
    }

    /// The simulator always gets the N13 table, a real adapter follows the vehicle profile.
    public static func platform(simulated: Bool, pidPack: String, vehiclePlatform: String) -> String {
        if simulated { return "bmwF30N13" }
        return pidPack != "universal" ? pidPack : vehiclePlatform
    }

    public static func addressingPlan(_ declared: Mode22Addressing? = nil) -> [Mode22Addressing] {
        declared.map { [.functional, $0] } ?? [.functional, .physical, .bmwExt]
    }

    public static func request(did: Int) -> String { "22" + hexString(did, width: 4) }

    public static func setupCommands(_ a: Mode22Addressing) -> [String] {
        switch a {
        case .functional: ["ATSH7DF"]
        case .physical: ["ATSH7E0"]
        case .bmwExt: ["ATSH6F1", "ATCEA12", "ATCRA612", "ATFCSH6F1", "ATFCSD12300000", "ATFCSM1"]
        }
    }

    /// Back to normal OBD.
    public static func restoreCommands(_ a: Mode22Addressing) -> [String] {
        a == .bmwExt ? ["ATCEA", "ATAR", "ATFCSM0", "ATSH7DF"] : ["ATAR", "ATSH7DF"]
    }

    public static func header(of a: Mode22Addressing) -> String {
        switch a {
        case .functional: "7DF"
        case .physical: "7E0"
        case .bmwExt: "6F1"
        }
    }

    /// Looks at every ECU's message: a positive value wins over a refusal from another ECU.
    public static func parseReply(_ raw: String, did: Int, sentCommand: String? = nil) -> Mode22Reply {
        let hi = (did >> 8) & 0xff
        let lo = did & 0xff
        var negative: Mode22Reply?
        var pending = false
        var last = ExtractedReply(messages: [], noData: false)
        for extended in [false, true] {
            last = extractMessages(raw, sentCommand: sentCommand, extended: extended)
            for m in last.messages where m.complete {
                let b = m.bytes
                func at(_ i: Int) -> Int? { i < b.count ? b[i] : nil }
                // The marker may follow an extended-address byte and a PCI byte.
                if let v = (0...3).first(where: { at($0) == 0x62 && at($0 + 1) == hi && at($0 + 2) == lo }) {
                    return .value(Array(b.dropFirst(v + 3)))
                }
                if let n = (0...3).first(where: { at($0) == 0x7f && at($0 + 1) == 0x22 && at($0 + 2) != nil }) {
                    if b[n + 2] == 0x78 { pending = true } else if negative == nil { negative = .negative(nrc: b[n + 2]) }
                }
            }
        }
        if pending { return .pending }
        if let negative { return negative }
        if last.errorText == "?" { return .unsupported }
        if last.errorText != nil { return .error }
        return last.noData || last.messages.isEmpty ? .noData : .error
    }

    /// Walks a batched positive reply `62 (hi lo data...)...`; stops at the first mismatch.
    public static func parseBatch(_ raw: String, wanted: [(did: Int, size: Int)], sentCommand: String? = nil) -> [Int: [Int]] {
        var best: [Int: [Int]] = [:]
        for extended in [false, true] {
            for m in extractMessages(raw, sentCommand: sentCommand, extended: extended).messages where m.complete {
                let b = m.bytes
                for start in 0...3 where start < b.count && b[start] == 0x62 {
                    var got: [Int: [Int]] = [:]
                    var pos = start + 1
                    for w in wanted {
                        if pos + 2 + w.size > b.count || b[pos] != w.did >> 8 || b[pos + 1] != w.did & 0xff { break }
                        got[w.did] = Array(b[(pos + 2)..<(pos + 2 + w.size)])
                        pos += 2 + w.size
                    }
                    if got.count > best.count { best = got }
                }
            }
        }
        return best
    }
}
