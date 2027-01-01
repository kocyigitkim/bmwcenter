public enum CueSeverity: Int, Sendable, Comparable, Codable {
    case celebration, coach, protective, critical
    public static func < (a: CueSeverity, b: CueSeverity) -> Bool { a.rawValue < b.rawValue }
}

public struct CareCue: Sendable, Equatable {
    public var id: String
    public var text: String
    public var severity: CueSeverity
}

public struct CareContext: Sendable {
    /// Milliseconds since 1970.
    public var now: Double
    public var vehicle: VehicleDiagnosticProfile
    public var ambientC: Double?
    public var sensitivityOffsetC: Double

    public init(now: Double, vehicle: VehicleDiagnosticProfile = VehicleProfiles.archetype(.gasolineNA, fuel: .gasoline),
                ambientC: Double? = nil, sensitivityOffsetC: Double = 0) {
        self.now = now; self.vehicle = vehicle; self.ambientC = ambientC; self.sensitivityOffsetC = sensitivityOffsetC
    }
}

public struct ProtectionEvent: Sendable, Equatable, Codable {
    public var type: String
    public var severity: String
    public var t: Double
    public var value: Double
    public var thresholdUsed: Double
}

public struct CrankRecord: Sendable, Equatable, Codable {
    public var date: Double
    public var minVoltage: Double
    public var restingVoltage: Double
    public var recoveryVoltage: Double
    public var ambientC: Double?
}

public func bucketAmbient(_ c: Double?) -> String {
    guard let c else { return "ambient:unknown" }
    if c < 0 { return "ambient:<0" }
    if c < 10 { return "ambient:0-10" }
    if c < 20 { return "ambient:10-20" }
    if c < 30 { return "ambient:20-30" }
    return "ambient:>30"
}
