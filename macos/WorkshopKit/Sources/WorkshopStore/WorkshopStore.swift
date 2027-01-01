import DiagCore
import DiagTransport
import Foundation

public struct AppSettingsData: Codable, Sendable, Equatable {
    public var language = "en"
    public var transport = "mock"
    public var enetHost = ""
    public var wifiHost = "192.168.0.10"
    public var wifiPort = 35000
    public init() {}
}

public struct VehicleRecord: Codable, Sendable, Equatable {
    public var vin: String
    /// vehicleProfilePack model id chosen by the user.
    public var profileId: String?
    public var lastSeen: Date
    public init(vin: String, profileId: String? = nil, lastSeen: Date = Date()) {
        self.vin = vin
        self.profileId = profileId
        self.lastSeen = lastSeen
    }
}

public struct HealthRecord: Codable, Sendable {
    public var date: Date
    public var report: HealthReport
    public init(date: Date, report: HealthReport) { self.date = date; self.report = report }
}

public struct BenchmarkRecord: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var date: Date
    public var result: AccelResult
    /// Seconds from the first sample, km/h.
    public var times: [Double]
    public var speeds: [Double]
    public init(result: AccelResult, times: [Double], speeds: [Double], date: Date = Date()) {
        id = UUID()
        self.date = date
        self.result = result
        self.times = times
        self.speeds = speeds
    }
}

/// Protection events, cranks, learned baselines and metric history of one vehicle.
public struct CareState: Codable, Sendable {
    public var events: [ProtectionEvent] = []
    public var cranks: [CrankRecord] = []
    public var baselines: [String: BaselineLearner.Metric] = [:]
    public var history: [String: [MetricSample]] = [:]
    public init() {}
}

/// JSON files under Application Support/BMWWorkshop.
public struct WorkshopStore: Sendable {
    public let root: URL

    public init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "BMWWorkshop")
        try? FileManager.default.createDirectory(at: self.root.appending(path: "recipes"), withIntermediateDirectories: true)
    }

    private func directory(_ vin: String) -> URL {
        let safe = vin.filter { $0.isLetter || $0.isNumber }
        return root.appending(path: "vehicles/\(safe.isEmpty ? "unknown" : safe)")
    }

    private func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    private func write(_ value: some Encodable, _ url: URL) {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } catch {
            NSLog("WorkshopStore: \(url.lastPathComponent): \(error)")
        }
    }

    public func settings() -> AppSettingsData { read(AppSettingsData.self, root.appending(path: "settings.json")) ?? AppSettingsData() }
    public func save(_ settings: AppSettingsData) { write(settings, root.appending(path: "settings.json")) }

    public func vehicle(_ vin: String) -> VehicleRecord? { read(VehicleRecord.self, directory(vin).appending(path: "vehicle.json")) }
    public func save(_ vehicle: VehicleRecord) { write(vehicle, directory(vehicle.vin).appending(path: "vehicle.json")) }

    public func healthHistory(_ vin: String) -> [HealthRecord] { read([HealthRecord].self, directory(vin).appending(path: "health/reports.json")) ?? [] }
    public func saveHealth(_ records: [HealthRecord], vin: String) { write(records, directory(vin).appending(path: "health/reports.json")) }

    public func care(_ vin: String) -> CareState { read(CareState.self, directory(vin).appending(path: "health/care.json")) ?? CareState() }
    public func save(_ care: CareState, vin: String) { write(care, directory(vin).appending(path: "health/care.json")) }

    public func benchmarks(_ vin: String) -> [BenchmarkRecord] { read([BenchmarkRecord].self, directory(vin).appending(path: "benchmarks/runs.json")) ?? [] }
    public func saveBenchmarks(_ runs: [BenchmarkRecord], vin: String) { write(runs, directory(vin).appending(path: "benchmarks/runs.json")) }

    public func saveSession(_ entries: [SessionEntry], vin: String, started: Date) {
        write(entries, directory(vin).appending(path: "sessions/\(Int(started.timeIntervalSince1970)).json"))
    }
}
