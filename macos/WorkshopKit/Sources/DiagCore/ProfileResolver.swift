import Foundation

public struct VehicleProfilePack: Sendable, Decodable {
    public struct Model: Sendable, Decodable {
        public var id, make, model: String
        public var matchModel, matchEngine: [String]
        public var archetype: VehicleArchetype
        public var tstat: Double
        public var mapControlled: Bool
        public var capBar: Double
        public var batteryChem: BatteryChem
        public var smartAlternator: Bool
        public var confidence: String
        public var flags: [String]?
        public var engineLabel: String?
        public var yearFrom, yearTo: Int?
        public var tankL, displacementL: Double?
        public var fuel: FuelType?
        public var pidPack: String?
        public var mode22Addressing: Mode22Addressing?

        public var displayEngineLabel: String {
            if let l = engineLabel, !l.isEmpty { return l }
            return matchEngine.first.map { $0.uppercased() } ?? archetype.rawValue
        }
    }

    public struct Brand: Sendable, Decodable {
        public var make: String
        public var archetype: VehicleArchetype
        public var tstat: Double
        public var mapControlled: Bool
        public var capBar: Double
        public var batteryChem: BatteryChem
        public var smartAlternator: Bool
        public var confidence: String
    }

    public var schemaVersion: Int
    public var packVersion: String
    public var models: [Model]
    public var brands: [Brand]

    public static let bundled: VehicleProfilePack = {
        do { return try JSONDecoder().decode(VehicleProfilePack.self, from: bundledData("vehicleProfilePack")) }
        catch { fatalError("vehicleProfilePack.json: \(error)") }
    }()

    public var allMakes: [String] {
        Set(models.map(\.make) + brands.map(\.make)).sorted { $0.localizedCompare($1) == .orderedAscending }
    }

    public func models(forMake make: String) -> [Model] { models.filter { $0.make.lowercased() == make.lowercased() } }
}

public struct ProfileResolveInput: Sendable {
    /// An explicitly chosen catalog entry always wins.
    public var profileId: String?
    public var make: String?
    public var model: String?
    public var engineCode: String?
    public var fuel: FuelType
    public var isTurbo: Bool
    public var obdHints: OBDPowertrainHints?

    public init(profileId: String? = nil, make: String? = nil, model: String? = nil, engineCode: String? = nil,
                fuel: FuelType, isTurbo: Bool, obdHints: OBDPowertrainHints? = nil) {
        self.profileId = profileId; self.make = make; self.model = model; self.engineCode = engineCode
        self.fuel = fuel; self.isTurbo = isTurbo; self.obdHints = obdHints
    }
}

public enum ProfileResolver {
    private static let makeAliases: [String: String] = [
        "ford europe": "Ford", "bmw m": "BMW", "bmw i": "BMW", "citroen": "Citroën", "mercedes": "Mercedes-Benz",
        "daimler": "Mercedes-Benz", "vw": "Volkswagen", "landrover": "Land Rover", "alfa": "Alfa Romeo",
    ]

    private static func normalize(_ s: String) -> String { s.trimmed.lowercased() }

    public static func canonicalMake(_ raw: String, pack: VehicleProfilePack? = nil) -> String {
        let aliased = makeAliases[raw.trimmed.lowercased()] ?? raw.trimmed
        return pack?.allMakes.first { $0.lowercased() == aliased.lowercased() } ?? aliased
    }

    private static func matches(_ candidates: [String], _ target: String) -> Bool {
        candidates.contains { let c = normalize($0); return c == target || target.contains(c) }
    }

    private static func findModel(_ pack: VehicleProfilePack, make: String?, model: String?, engineCode: String?) -> VehicleProfilePack.Model? {
        guard let model, !normalize(model).isEmpty else { return nil }
        let target = normalize(model)
        let candidates = pack.models.filter {
            (make == nil || normalize($0.make) == normalize(make!)) && (normalize($0.model) == target || matches($0.matchModel, target))
        }
        // An engine-code match is more specific than a model-only match.
        let byEngine = candidates.first { entry in
            guard let engineCode else { return false }
            return engineCode.isEmpty || matches(entry.matchEngine, normalize(engineCode))
        }
        return byEngine ?? candidates.first
    }

    /// Layers the catalog's verified fields over the archetype prior.
    public static func profile(from e: VehicleProfilePack.Model, fuel override: FuelType? = nil) -> VehicleDiagnosticProfile {
        let fuel = override ?? e.fuel ?? e.archetype.defaultFuel
        var p = VehicleProfiles.archetype(e.archetype, fuel: fuel)
        let c = Confidence.parse(e.confidence)
        p.id = e.id
        p.make = e.make
        p.model = e.model
        p.engineLabel = e.displayEngineLabel
        p.fuel = fuel
        p.displacementL = e.displacementL ?? p.displacementL
        p.tankCapacityL = e.tankL ?? p.tankCapacityL
        p.pidPack = e.pidPack ?? "universal"
        p.mode22Addressing = e.mode22Addressing
        p.overallConfidence = c
        p.thermostatOpenC = .init(value: e.tstat, confidence: c, source: "service")
        p.mapControlledThermostat = .init(value: e.mapControlled, confidence: c, source: "service")
        p.capPressureBar = .init(value: e.capBar, confidence: c, source: "service")
        p.batteryChem = e.batteryChem
        p.smartAlternator = e.smartAlternator
        if let y = e.yearFrom { p.modelYear = y }
        p.flags.formUnion(e.flags ?? [])
        return p
    }

    public static func profile(from e: VehicleProfilePack.Brand, fuel override: FuelType? = nil) -> VehicleDiagnosticProfile {
        let fuel = override ?? e.archetype.defaultFuel
        var p = VehicleProfiles.archetype(e.archetype, fuel: fuel)
        let c = Confidence.parse(e.confidence)
        p.id = "brand." + normalize(e.make).replacingOccurrences(of: " ", with: "-")
        p.make = e.make
        p.fuel = fuel
        p.overallConfidence = c
        p.thermostatOpenC = .init(value: e.tstat, confidence: c, source: "brand")
        p.mapControlledThermostat = .init(value: e.mapControlled, confidence: c, source: "brand")
        p.capPressureBar = .init(value: e.capBar, confidence: c, source: "brand")
        p.batteryChem = e.batteryChem
        p.smartAlternator = e.smartAlternator
        return p
    }

    /// Explicit profile id -> model (+ engine code) -> brand -> archetype.
    public static func resolve(_ input: ProfileResolveInput, pack: VehicleProfilePack = .bundled) -> VehicleDiagnosticProfile {
        if let id = input.profileId, let entry = pack.models.first(where: { $0.id == id }) {
            return profile(from: entry, fuel: input.fuel)
        }
        let make = input.make.flatMap { $0.isEmpty ? nil : canonicalMake($0, pack: pack) }
        if let entry = findModel(pack, make: make, model: input.model, engineCode: input.engineCode) {
            return profile(from: entry, fuel: input.fuel)
        }
        if let make, let brand = pack.brands.first(where: { normalize($0.make) == normalize(make) }) {
            return profile(from: brand, fuel: input.fuel)
        }
        let archetype = input.obdHints.map(VehicleProfiles.inferArchetype)
            ?? VehicleProfiles.fallbackArchetype(fuel: input.fuel, isTurbo: input.isTurbo)
        return VehicleProfiles.archetype(archetype, fuel: input.fuel)
    }
}
