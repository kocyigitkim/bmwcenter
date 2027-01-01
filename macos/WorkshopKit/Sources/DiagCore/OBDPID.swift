public struct OBDPID: Sendable {
    public let mode: Int
    public let pid: Int
    public let byteCount: Int
    public let key: String
    public let parse: @Sendable ([Int]) -> Double?

    init(_ pid: Int, _ byteCount: Int, _ key: String, _ parse: @escaping @Sendable ([Int]) -> Double?) {
        self.mode = 0x01
        self.pid = pid
        self.byteCount = byteCount
        self.key = key
        self.parse = parse
    }
}

private let one: @Sendable ([Int]) -> Double? = { $0.first.map(Double.init) }
private let trim: @Sendable ([Int]) -> Double? = { $0.first.map { Double($0) / 1.28 - 100 } }
private let pct: @Sendable ([Int]) -> Double? = { $0.first.map { Double($0) * 100 / 255 } }
private let temp: @Sendable ([Int]) -> Double? = { $0.first.map { Double($0 - 40) } }
@Sendable private func word(_ b: [Int]) -> Double? { b.count < 2 ? nil : Double(b[0] * 256 + b[1]) }

public enum OBDPIDCatalog {
    public static let engineLoad = OBDPID(0x04, 1, "engineLoad", pct)
    public static let coolant = OBDPID(0x05, 1, "coolant", temp)
    public static let stft1 = OBDPID(0x06, 1, "stft1", trim)
    public static let ltft1 = OBDPID(0x07, 1, "ltft1", trim)
    public static let stft2 = OBDPID(0x08, 1, "stft2", trim)
    public static let ltft2 = OBDPID(0x09, 1, "ltft2", trim)
    public static let fuelPressure = OBDPID(0x0a, 1, "fuelPressure") { $0.first.map { Double($0 * 3) } }
    public static let map = OBDPID(0x0b, 1, "map", one)
    public static let rpm = OBDPID(0x0c, 2, "rpm") { word($0).map { $0 / 4 } }
    public static let speed = OBDPID(0x0d, 1, "speed", one)
    public static let timing = OBDPID(0x0e, 1, "timing") { $0.first.map { Double($0) / 2 - 64 } }
    public static let intakeAir = OBDPID(0x0f, 1, "intakeAir", temp)
    public static let maf = OBDPID(0x10, 2, "maf") { word($0).map { $0 / 100 } }
    public static let throttle = OBDPID(0x11, 1, "throttle", pct)
    public static let runtime = OBDPID(0x1f, 2, "runtime", word)
    public static let distMIL = OBDPID(0x21, 2, "distMIL", word)
    public static let fuelRail = OBDPID(0x23, 2, "fuelRail") { word($0).map { $0 * 10 } }
    public static let egr = OBDPID(0x2c, 1, "egr", pct)
    public static let fuelLevel = OBDPID(0x2f, 1, "fuelLevel", pct)
    public static let distClear = OBDPID(0x31, 2, "distClear", word)
    public static let baro = OBDPID(0x33, 1, "baro", one)
    public static let catalyst = OBDPID(0x3c, 2, "catalyst") { word($0).map { $0 / 10 - 40 } }
    public static let voltage = OBDPID(0x42, 2, "voltage") { word($0).map { $0 / 1000 } }
    public static let relativeThrottle = OBDPID(0x45, 1, "relThrottle", pct)
    public static let ambient = OBDPID(0x46, 1, "ambient", temp)
    public static let pedal = OBDPID(0x49, 1, "pedal", pct)
    public static let oilTemp = OBDPID(0x5c, 1, "oilTemp", temp)
    public static let fuelRate = OBDPID(0x5e, 2, "fuelRate") { word($0).map { $0 / 20 } }

    public static let all: [OBDPID] = [
        engineLoad, coolant, stft1, ltft1, stft2, ltft2, fuelPressure, map, rpm, speed, timing, intakeAir, maf, throttle,
        runtime, distMIL, fuelRail, egr, fuelLevel, distClear, baro, catalyst, voltage, relativeThrottle, ambient, pedal,
        oilTemp, fuelRate,
    ]

    public static func pid(for value: Int) -> OBDPID? { all.first { $0.pid == value } }

    private static let snapshotKeys: [Int: MetricKey] = [
        0x04: .engineLoadPct, 0x05: .coolantC, 0x06: .stftBank1, 0x07: .ltftBank1, 0x08: .stftBank2, 0x09: .ltftBank2,
        0x0b: .mapKpa, 0x0c: .rpm, 0x0d: .speedKmh, 0x0e: .timingAdvance, 0x0f: .intakeAirC, 0x10: .mafGs,
        0x11: .throttlePct, 0x1f: .runtimeS, 0x21: .distanceWithMILKm, 0x23: .fuelRailKpa, 0x2f: .fuelLevelPct,
        0x31: .distanceSinceClearKm, 0x33: .baroKpa, 0x3c: .catalystC, 0x42: .voltage, 0x45: .throttlePct,
        0x46: .ambientC, 0x49: .pedalPct, 0x5c: .oilTempC, 0x5e: .engineFuelRateLh,
    ]

    public static func metricKey(for pid: Int) -> MetricKey? { snapshotKeys[pid] }

    public static func apply(_ value: Double, pid: Int, to snapshot: inout VehicleSnapshot) {
        if let key = snapshotKeys[pid] { snapshot[key] = value }
    }

    public static func parseSupportedBitmask(_ bytes: [Int], base: Int) -> Set<Int> {
        var result = Set<Int>()
        guard bytes.count >= 4 else { return result }
        for i in 0..<4 {
            for bit in 0..<8 where bytes[i] & (0x80 >> bit) != 0 {
                result.insert(base + i * 8 + bit + 1)
            }
        }
        return result
    }
}
