public enum FuelType: String, Sendable, Codable { case gasoline, diesel, lpg }

/// How trustworthy a profile field is. `c` values are archetype priors.
public enum Confidence: String, Sendable, Codable {
    case a, b, c
    public var rank: Int { self == .a ? 2 : self == .b ? 1 : 0 }
    public static func parse(_ raw: String) -> Confidence { Confidence(rawValue: raw.trimmed.lowercased()) ?? .c }
}

public enum VehicleArchetype: String, Sendable, Codable, CaseIterable {
    case gasolineNA, gasolineTurboDI, gasolineTurboEuro, dieselDPF, dieselHeavy, hybridFHEV, mildHybrid48V, ev
    public var defaultFuel: FuelType { self == .dieselDPF || self == .dieselHeavy ? .diesel : .gasoline }
    public var defaultIsTurbo: Bool { !(self == .gasolineNA || self == .hybridFHEV || self == .ev) }
}

public enum Aspiration: String, Sendable, Codable { case na, turbo, twinTurbo, supercharged }
public enum BatteryChem: String, Sendable, Codable { case flooded, efb, agm, lithium }
public enum OilGrade: String, Sendable, Codable { case w0_20, w5_30, w5_40 }

public struct ProfileField<T: Sendable & Equatable & Codable>: Sendable, Equatable, Codable {
    public var value: T
    public var confidence: Confidence
    public var source: String
}

/// Per-vehicle diagnostic constants.
public struct VehicleDiagnosticProfile: Sendable, Equatable, Codable {
    public var id: String
    public var make: String
    public var model: String
    public var modelYear: Int
    public var archetype: VehicleArchetype
    public var overallConfidence: Confidence
    public var engineLabel: String
    public var fuel: FuelType
    public var aspiration: Aspiration
    public var displacementL: Double
    public var redlineRpm: Double
    public var idleRpmNominal: Double
    public var tankCapacityL: Double
    public var thermostatOpenC: ProfileField<Double>
    public var mapControlledThermostat: ProfileField<Bool>
    public var fanOnC: ProfileField<Double>
    public var capPressureBar: ProfileField<Double>
    public var hasAuxElectricCoolantPump: ProfileField<Bool>
    public var turboWaterCooled: Bool
    public var oilGrade: OilGrade
    public var hasDPF: Bool
    public var hasEGR: Bool
    public var hasGlowPlugs: Bool
    public var batteryChem: BatteryChem
    public var batteryAh: Double
    public var smartAlternator: Bool
    public var hasStartStop: Bool
    public var dcdcConverter: Bool
    /// "universal", "bmwF30N13" or "bmwFSeries".
    public var pidPack: String
    public var mode22Addressing: Mode22Addressing?
    public var flags: Set<String>

    // Derived thermal envelope
    public var coolantNormalTopC: Double { mapControlledThermostat.value ? 108 : thermostatOpenC.value + 13 }
    /// Boiling ceiling for a 50% glycol mix at the cap pressure.
    public var boilingCeilingC: Double { 108 + capPressureBar.value * 12 }
    public var coolantWatchC: Double { coolantNormalTopC + 3 }
    public var coolantAlarmC: Double { min(coolantNormalTopC + 8, boilingCeilingC - 6) }
    public var coolantCriticalC: Double { min(coolantNormalTopC + 14, boilingCeilingC) }
    public var effectiveFanOnC: Double { fanOnC.value > 0 ? fanOnC.value : thermostatOpenC.value + 12 }
    public var warmupTargetC: Double { thermostatOpenC.value - 3 }
    public var oilWarmC: Double { oilGrade == .w0_20 ? 75 : 80 }
    public var hasNoICE: Bool { flags.contains("noICE") || archetype == .ev }
}

private struct ArchetypeSpec {
    var aspiration: Aspiration
    var thermostatC: Double
    var mapControlled: Bool
    var fanOnC: Double
    var capBar: Double
    var batteryChem: BatteryChem
    var smartAlternator: Bool
    var trimEnabled: Bool
    var turboWaterCooled = false
    var hasAuxPump = false
    var hasDPF = false
    var hasEGR = false
    var glowPlugs = false
    var dcdc = false
    var flags: [String] = []
    var fuel: FuelType?
}

private func spec(_ a: VehicleArchetype) -> ArchetypeSpec {
    switch a {
    case .gasolineNA:
        ArchetypeSpec(aspiration: .na, thermostatC: 87, mapControlled: false, fanOnC: 99, capBar: 1.1, batteryChem: .flooded, smartAlternator: false, trimEnabled: true, fuel: .gasoline)
    case .gasolineTurboDI:
        ArchetypeSpec(aspiration: .turbo, thermostatC: 90, mapControlled: false, fanOnC: 102, capBar: 1.4, batteryChem: .efb, smartAlternator: true, trimEnabled: true, turboWaterCooled: true, fuel: .gasoline)
    case .gasolineTurboEuro:
        ArchetypeSpec(aspiration: .turbo, thermostatC: 95, mapControlled: true, fanOnC: 104, capBar: 2.0, batteryChem: .agm, smartAlternator: true, trimEnabled: true, turboWaterCooled: true, fuel: .gasoline)
    case .dieselDPF:
        ArchetypeSpec(aspiration: .turbo, thermostatC: 82, mapControlled: false, fanOnC: 95, capBar: 1.4, batteryChem: .efb, smartAlternator: true, trimEnabled: false, turboWaterCooled: true, hasDPF: true, hasEGR: true, glowPlugs: true, fuel: .diesel)
    case .dieselHeavy:
        ArchetypeSpec(aspiration: .turbo, thermostatC: 80, mapControlled: false, fanOnC: 93, capBar: 1.4, batteryChem: .flooded, smartAlternator: false, trimEnabled: false, hasDPF: true, hasEGR: true, glowPlugs: true, fuel: .diesel)
    case .hybridFHEV:
        ArchetypeSpec(aspiration: .na, thermostatC: 82, mapControlled: false, fanOnC: 96, capBar: 1.1, batteryChem: .agm, smartAlternator: false, trimEnabled: true, dcdc: true, flags: ["iceIntermittent", "noThermalShockModule", "noIdleModule"], fuel: .gasoline)
    case .mildHybrid48V:
        ArchetypeSpec(aspiration: .turbo, thermostatC: 90, mapControlled: true, fanOnC: 102, capBar: 1.4, batteryChem: .agm, smartAlternator: true, trimEnabled: true, turboWaterCooled: true, hasAuxPump: true, flags: ["startStopFrequent"])
    case .ev:
        ArchetypeSpec(aspiration: .na, thermostatC: 0, mapControlled: false, fanOnC: 38, capBar: 1.2, batteryChem: .lithium, smartAlternator: false, trimEnabled: false, dcdc: true, flags: ["noICE"], fuel: .gasoline)
    }
}

/// Archetype inference from OBD behaviour.
public struct OBDPowertrainHints: Sendable {
    public var sawZeroRpmWhileMoving: Bool?
    public var boostOverBaroKpa: Double?
    public var idleRpm: Double?
    public var maxObservedRpm: Double?
    public var hasFuelSystemStatusPID: Bool?
    public var hasRpmPID: Bool?

    public init(sawZeroRpmWhileMoving: Bool? = nil, boostOverBaroKpa: Double? = nil, idleRpm: Double? = nil,
                maxObservedRpm: Double? = nil, hasFuelSystemStatusPID: Bool? = nil, hasRpmPID: Bool? = nil) {
        self.sawZeroRpmWhileMoving = sawZeroRpmWhileMoving; self.boostOverBaroKpa = boostOverBaroKpa; self.idleRpm = idleRpm
        self.maxObservedRpm = maxObservedRpm; self.hasFuelSystemStatusPID = hasFuelSystemStatusPID; self.hasRpmPID = hasRpmPID
    }
}

public enum VehicleProfiles {
    /// Fallback when the catalog cannot identify the car; every field is confidence `c`.
    public static func archetype(_ archetype: VehicleArchetype, fuel: FuelType) -> VehicleDiagnosticProfile {
        let s = spec(archetype)
        var flags = Set(s.flags)
        if !s.trimEnabled { flags.insert("fuelTrimDisabled") }
        let fuel = s.fuel ?? fuel
        func field<T>(_ v: T) -> ProfileField<T> { ProfileField(value: v, confidence: .c, source: "archetype") }
        return VehicleDiagnosticProfile(
            id: "archetype.\(archetype.rawValue)", make: "generic", model: archetype.rawValue, modelYear: 0, archetype: archetype,
            overallConfidence: .c, engineLabel: archetype.rawValue, fuel: fuel, aspiration: s.aspiration, displacementL: 1.6,
            redlineRpm: fuel == .diesel ? 4500 : 7000, idleRpmNominal: 800, tankCapacityL: 50,
            thermostatOpenC: field(s.thermostatC), mapControlledThermostat: field(s.mapControlled), fanOnC: field(s.fanOnC),
            capPressureBar: field(s.capBar), hasAuxElectricCoolantPump: field(s.hasAuxPump), turboWaterCooled: s.turboWaterCooled,
            oilGrade: .w5_30, hasDPF: s.hasDPF, hasEGR: s.hasEGR, hasGlowPlugs: s.glowPlugs, batteryChem: s.batteryChem, batteryAh: 60,
            smartAlternator: s.smartAlternator, hasStartStop: s.smartAlternator, dcdcConverter: s.dcdc, pidPack: "universal",
            mode22Addressing: nil, flags: flags)
    }

    public static func inferArchetype(_ h: OBDPowertrainHints) -> VehicleArchetype {
        if h.hasRpmPID == false { return .ev }
        if h.sawZeroRpmWhileMoving == true { return .hybridFHEV }
        let isTurbo = (h.boostOverBaroKpa ?? 0) > 30
        let isDiesel = h.hasFuelSystemStatusPID == false || ((h.idleRpm ?? 900) < 900 && (h.maxObservedRpm ?? 6000) < 5000)
        if isDiesel { return .dieselDPF }
        return isTurbo ? .gasolineTurboDI : .gasolineNA
    }

    public static func fallbackArchetype(fuel: FuelType, isTurbo: Bool) -> VehicleArchetype {
        if fuel == .diesel { return .dieselDPF }
        return isTurbo ? .gasolineTurboDI : .gasolineNA
    }
}
