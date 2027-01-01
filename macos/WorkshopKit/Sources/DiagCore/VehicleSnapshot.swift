public enum MetricKey: String, CaseIterable, Sendable, Codable {
    case speedKmh, rpm, coolantC, fuelLevelPct, mafGs, mapKpa, intakeAirC, throttlePct, engineLoadPct, voltage
    case engineFuelRateLh, runtimeS, oilTempC, transmissionOilTempC, oilPressureBar, boostSetpointKpa, boostActualKpa
    case fuelRailBar, radiatorOutletC, intercoolerC, mafKgh, vanosIntakeDeg, vanosExhaustDeg, lowPressureFuelBar
    case alternatorVoltage, batterySocPct
    case coolantMode22C, throttleMode22Pct, pedalMode22Pct, timingMode22Deg, ambientMode22C
    case baroKpa, ambientC, stftBank1, ltftBank1, stftBank2, ltftBank2, catalystC, fuelRailKpa, pedalPct
    case timingAdvance, distanceSinceClearKm, distanceWithMILKm
}

public struct VehicleSnapshot: Sendable, Equatable, Codable {
    public var timestamp: Double
    public var speedKmh, rpm, coolantC, fuelLevelPct, mafGs, mapKpa, intakeAirC, throttlePct, engineLoadPct, voltage: Double?
    public var engineFuelRateLh, runtimeS, oilTempC, transmissionOilTempC, oilPressureBar, boostSetpointKpa, boostActualKpa: Double?
    public var fuelRailBar, radiatorOutletC, intercoolerC, mafKgh, vanosIntakeDeg, vanosExhaustDeg, lowPressureFuelBar: Double?
    public var alternatorVoltage, batterySocPct: Double?
    /// Mode 22 duplicates of Mode 01 metrics. Unverified, so they never replace the Mode 01 field.
    public var coolantMode22C, throttleMode22Pct, pedalMode22Pct, timingMode22Deg, ambientMode22C: Double?
    public var baroKpa, ambientC, stftBank1, ltftBank1, stftBank2, ltftBank2, catalystC, fuelRailKpa, pedalPct: Double?
    public var timingAdvance, distanceSinceClearKm, distanceWithMILKm: Double?

    public init(timestamp: Double? = nil) { self.timestamp = timestamp ?? nowMs() }

    /// Builder for call sites and tests: `VehicleSnapshot(timestamp: t, [.rpm: 800])`.
    public init(timestamp: Double? = nil, _ values: [MetricKey: Double]) {
        self.init(timestamp: timestamp)
        apply(values)
    }

    public mutating func apply(_ patch: [MetricKey: Double]) {
        for (k, v) in patch { self[k] = v }
    }

    public static func keyPath(_ key: MetricKey) -> WritableKeyPath<VehicleSnapshot, Double?> {
        switch key {
        case .speedKmh: \.speedKmh
        case .rpm: \.rpm
        case .coolantC: \.coolantC
        case .fuelLevelPct: \.fuelLevelPct
        case .mafGs: \.mafGs
        case .mapKpa: \.mapKpa
        case .intakeAirC: \.intakeAirC
        case .throttlePct: \.throttlePct
        case .engineLoadPct: \.engineLoadPct
        case .voltage: \.voltage
        case .engineFuelRateLh: \.engineFuelRateLh
        case .runtimeS: \.runtimeS
        case .oilTempC: \.oilTempC
        case .transmissionOilTempC: \.transmissionOilTempC
        case .oilPressureBar: \.oilPressureBar
        case .boostSetpointKpa: \.boostSetpointKpa
        case .boostActualKpa: \.boostActualKpa
        case .fuelRailBar: \.fuelRailBar
        case .radiatorOutletC: \.radiatorOutletC
        case .intercoolerC: \.intercoolerC
        case .mafKgh: \.mafKgh
        case .vanosIntakeDeg: \.vanosIntakeDeg
        case .vanosExhaustDeg: \.vanosExhaustDeg
        case .lowPressureFuelBar: \.lowPressureFuelBar
        case .alternatorVoltage: \.alternatorVoltage
        case .batterySocPct: \.batterySocPct
        case .coolantMode22C: \.coolantMode22C
        case .throttleMode22Pct: \.throttleMode22Pct
        case .pedalMode22Pct: \.pedalMode22Pct
        case .timingMode22Deg: \.timingMode22Deg
        case .ambientMode22C: \.ambientMode22C
        case .baroKpa: \.baroKpa
        case .ambientC: \.ambientC
        case .stftBank1: \.stftBank1
        case .ltftBank1: \.ltftBank1
        case .stftBank2: \.stftBank2
        case .ltftBank2: \.ltftBank2
        case .catalystC: \.catalystC
        case .fuelRailKpa: \.fuelRailKpa
        case .pedalPct: \.pedalPct
        case .timingAdvance: \.timingAdvance
        case .distanceSinceClearKm: \.distanceSinceClearKm
        case .distanceWithMILKm: \.distanceWithMILKm
        }
    }

    public subscript(_ key: MetricKey) -> Double? {
        get { self[keyPath: Self.keyPath(key)] }
        set { self[keyPath: Self.keyPath(key)] = newValue }
    }

    public var isEngineRunning: Bool { (rpm ?? 0) > 300 }
    public var isStale: Bool { nowMs() - timestamp > 3000 }

    /// Turbo boost (relative kPa): MAP - baro from Mode 01; BMW Mode 22 charge pressure only as a fallback.
    public var boostKpa: Double? {
        if let m = mapKpa, let b = baroKpa { return m - b }
        return boostActualKpa
    }
    public var boostBar: Double? { boostKpa.map { $0 / 100 } }
    public var boostActualBar: Double? { boostActualKpa.map { $0 / 100 } }
}

public enum DTCStatus: String, Sendable, Codable { case stored, pending, permanent }

public struct DTC: Sendable, Equatable, Codable {
    public var code: String
    public var status: DTCStatus
    public var descriptionKey: String?
    public var summary: String?
    public var severity: String?
    public var firstSeen: Double

    public init(code: String, status: DTCStatus, firstSeen: Double) {
        self.code = code
        self.status = status
        self.firstSeen = firstSeen
    }
}

/// A shown value older than this (time since its last successful adapter read) counts as stale.
public let staleAfterMs: Double = 10_000

public struct Freshness: Sendable {
    private var lastRead: [MetricKey: Double] = [:]
    public init() {}
    public mutating func markRead(_ fields: some Sequence<MetricKey>, now: Double? = nil) {
        let t = now ?? nowMs()
        for f in fields { lastRead[f] = t }
    }
    public mutating func reset() { lastRead = [:] }
    /// A field never read in this session is not stale.
    public func isStale(_ fields: [MetricKey], now: Double? = nil) -> Bool {
        let t = now ?? nowMs()
        return fields.contains { f in lastRead[f].map { t - $0 > staleAfterMs } ?? false }
    }
}
