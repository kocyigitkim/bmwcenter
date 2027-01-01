/// Emissions monitor readiness — Mode 01 PID 01 (SAE J1979).
public enum EngineIgnition: String, Sendable, Codable { case spark, compression }

public struct MonitorStatus: Sendable, Equatable, Codable {
    /// i18n key under obd.monitor.*
    public var key: String
    public var supported: Bool
    /// Meaningless when unsupported.
    public var complete: Bool
}

public struct ReadinessStatus: Sendable, Equatable, Codable {
    public var milOn: Bool
    public var dtcCount: Int
    public var ignition: EngineIgnition
    public var monitors: [MonitorStatus]
    public var incompleteCount: Int
    public var isReady: Bool

    public init(milOn: Bool, dtcCount: Int, ignition: EngineIgnition, monitors: [MonitorStatus], incompleteCount: Int, isReady: Bool) {
        self.milOn = milOn
        self.dtcCount = dtcCount
        self.ignition = ignition
        self.monitors = monitors
        self.incompleteCount = incompleteCount
        self.isReady = isReady
    }
}

public enum ReadinessVerdict: String, Sendable { case ready, almost, notReady }

public enum Readiness {
    private static let continuous = ["misfire", "fuelSystem", "components"]
    private static let spark = ["catalyst", "heatedCatalyst", "evapSystem", "secondaryAir", "acRefrigerant", "oxygenSensor", "oxygenSensorHeater", "egr"]
    private static let compression = ["nmhcCatalyst", "noxScr", "reserved", "boostPressure", "reserved", "exhaustGasSensor", "pmFilter", "egrVvt"]

    public static func parse(_ bytes: [Int]) -> ReadinessStatus? {
        guard bytes.count >= 4 else { return nil }
        let (a, b, c, d) = (bytes[0], bytes[1], bytes[2], bytes[3])
        let ignition: EngineIgnition = b & 0x08 != 0 ? .compression : .spark
        // The readiness bits are inverted: 1 means *not* complete.
        var monitors = continuous.enumerated().map { i, key in
            MonitorStatus(key: key, supported: b & (1 << i) != 0, complete: b & (1 << (i + 4)) == 0)
        }
        for (i, key) in (ignition == .compression ? compression : spark).enumerated() where key != "reserved" {
            monitors.append(MonitorStatus(key: key, supported: c & (1 << i) != 0, complete: d & (1 << i) == 0))
        }
        let incomplete = monitors.filter { $0.supported && !$0.complete }.count
        return ReadinessStatus(milOn: a & 0x80 != 0, dtcCount: a & 0x7f, ignition: ignition, monitors: monitors,
                               incompleteCount: incomplete, isReady: incomplete == 0)
    }

    public static func verdict(_ s: ReadinessStatus) -> ReadinessVerdict {
        if s.milOn { return .notReady }
        if s.incompleteCount == 0 { return .ready }
        return s.incompleteCount <= 2 ? .almost : .notReady
    }
}
