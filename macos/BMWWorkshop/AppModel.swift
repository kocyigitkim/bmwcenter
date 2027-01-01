import BMWCore
import DiagCore
import DiagTransport
import ECUSimCore
import Observation
import SwiftUI
import WorkshopStore

enum TransportChoice: String, CaseIterable, Identifiable {
    case enet, wifi, ble, serial, classic, mock
    var id: String { rawValue }
}

enum ConnectionState: Equatable {
    case disconnected, connecting, connected
    case lost
}

enum BenchmarkPhase: Equatable {
    case idle, notAtRest, ready, running
}

enum HsfzTarget {
    /// `"127.0.0.1:6802"` -> host without port, port (default 6801).
    static func parse(_ target: String) -> (host: String, port: UInt16) {
        let parts = target.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let port = UInt16(parts[1]) else { return (target, HsfzLink.port) }
        return (String(parts[0]), port)
    }
}

@MainActor @Observable
final class AppModel {
    let store = WorkshopStore()
    var settings: AppSettingsData { didSet {
        Loc.language = settings.language
        store.save(settings)
        if simulated, !adapterText.isEmpty { adapterText = s("Simulator", "Simülatör") }
    } }

    // Connection
    var state = ConnectionState.disconnected
    var errorText: String?
    var adapterText = ""
    var capabilities: TransportCapabilities?
    var enetVehicles: [HsfzVehicle] = []
    var bleDevices: [DiscoveredDevice] = []
    var scanningBLE = false
    var searching = false

    // Vehicle
    var vin = "unknown"
    var profileId: String?
    var supportedPIDs: [Int] = []
    var protocolNumber: String?
    var snapshot = VehicleSnapshot()
    var mode22Results: [String: Mode22Result] = [:]
    var mode22Status: Mode22Status?
    var voltage: Double?
    var cues: [CareCue] = []

    // Diagnostics
    var busy = false
    var dtcResults: [DTCStatus: DTCReadResult] = [:]
    var readiness: ReadinessStatus?
    var readinessRead = false
    var freezeFrame: FreezeFrameValues?
    var freezeRead = false
    var care = CareState()
    var healthRecords: [HealthRecord] = []

    // Live data, benchmark, log
    var history = MetricHistory()
    var mode22History: [String: MetricRingBuffer] = [:]
    var recording = false
    var recorded: [(t: Double, key: MetricKey, value: Double)] = []
    var recordedMode22: [Mode22CsvRow] = []
    var benchmarkPhase = BenchmarkPhase.idle
    var benchmarkSpeed = 0.0
    var benchmarks: [BenchmarkRecord] = []
    var log: [SessionEntry] = []

    // BMW
    var codingPlan: CodingPlan?
    var codingMessage: String?
    /// TCP host of the connection; only a loopback one can be the simulator.
    private var tcpHost: String?
    var modules: [ModuleInfo] = []
    var vehicleOrder: (ecu: UInt8, data: [UInt8])?
    var dumps: [UInt8: CodingDump] = [:]
    var recipes: [(file: String, recipe: Recipe)] = []
    var features: [FeatureState] = []
    var backups: [(url: URL, ok: Bool?)] = []
    var twinPort: UInt16?
    var backupDiff: [BlockDiff]?
    var relayed: [UInt16: Double] = [:]
    var identities: [UInt8: ModuleIdentity] = [:]
    var batch: [BatchResult] = []
    var requestedScreen: Screen?
    var requestedFeatureTab: Int?
    var flashPlan: FlashPlan?
    var flashStep: FlashStep?
    var flashMessage: String?
    var flashFailed = false
    var lastFlashRead: URL?
    var moduleDTCs: [UInt8: [UDSDTC]] = [:]
    private let twin = TwinHost()
    private var channel: (any DiagChannel)?
    private var bmwTask: Task<Void, Never>?

    private var service: ObdService?
    private var closeLink: (() async -> Void)?
    private var readVoltage: (() async -> Double?)?
    private var pollTask: Task<Void, Never>?
    private var logTask: Task<Void, Never>?
    private var benchmarkTask: Task<Void, Never>?
    private var bleTask: Task<Void, Never>?
    private let scanner = BLEScanner()
    private var sessionLog = SessionLog()
    private var sessionStarted = Date()
    private var learner = BaselineLearner()
    private var overheat = OverheatWatchdog()
    private var thermostat = ThermostatWatch()
    private var fuelTrim = FuelTrimMonitor()
    private var battery = BatteryGuardian()
    private var okAt: [String: Double] = [:]
    private var simulated = false

    init() {
        settings = store.settings()
        Loc.language = settings.language
        loadVehicle("unknown")
    }

    var isConnected: Bool { state == .connected }

    var profile: VehicleDiagnosticProfile {
        let entry = VehicleProfilePack.bundled.models.first { $0.id == profileId }
        return entry.map { ProfileResolver.profile(from: $0) } ?? VehicleProfiles.archetype(.gasolineTurboDI, fuel: .gasoline)
    }

    var mode22Platform: String { Mode22.platform(simulated: simulated, pidPack: profile.pidPack, vehiclePlatform: "universal") }

    // MARK: Discovery

    func discoverENET() {
        searching = true
        Task {
            enetVehicles = await HsfzDiscovery.discover(host: settings.enetHost.isEmpty ? nil : settings.enetHost)
            searching = false
        }
    }

    func scanBLE() {
        stopBLE()
        scanningBLE = true
        let stream = scanner.scan()
        bleTask = Task {
            for await list in stream { bleDevices = list }
            scanningBLE = false
        }
    }

    func stopBLE() {
        scanner.stop()
        scanningBLE = false
    }

    // MARK: Connection

    /// `target`: ENET host, BLE peripheral UUID, serial path or classic BT address.
    func connect(_ choice: TransportChoice, target: String = "") {
        guard state != .connecting else { return }
        stopBLE()
        state = .connecting
        Task {
            await disconnect()
            state = .connecting
            errorText = nil
            sessionLog = SessionLog()
            sessionStarted = Date()
            log = []
            let updates = await sessionLog.updates()
            logTask = Task {
                for await entry in updates {
                    log.append(entry)
                    if log.count > 2000 { log.removeFirst(log.count - 2000) }
                }
            }
            do {
                try await open(choice, target)
            } catch {
                errorText = "\(error)"
                state = .disconnected
            }
        }
    }

    private func open(_ choice: TransportChoice, _ target: String) async throws {
        simulated = choice == .mock
        let hsfz = HsfzTarget.parse(target)
        tcpHost = choice == .enet ? hsfz.host : choice == .wifi ? settings.wifiHost : nil
        let channel: any DiagChannel
        switch choice {
        case .enet:
            let link = HsfzLink(host: hsfz.host, port: hsfz.port)
            try await link.connect()
            closeLink = { await link.disconnect() }
            readVoltage = nil
            channel = LoggingChannel(HsfzDiagChannel(link), log: sessionLog)
            adapterText = "ENET / HSFZ \(target)"
            capabilities = .enet
        case .mock:
            let io = MockTransport()
            closeLink = nil
            readVoltage = { 14.1 }
            channel = ElmChannel(LoggingIO(io, log: sessionLog))
            adapterText = s("Simulator", "Simülatör")
            capabilities = .elmPro
        case .wifi, .ble, .serial, .classic:
            let link: any ByteLink
            switch choice {
            case .wifi: link = TCPLink(host: settings.wifiHost, port: UInt16(clamping: settings.wifiPort))
            case .serial: link = SerialLink(path: target)
            case .classic: link = RFCOMMLink(address: target)
            default:
                guard let id = UUID(uuidString: target) else { throw LinkError.notFound }
                link = BLELink(peripheralID: id)
            }
            let adapter = ElmAdapter(link: link, log: sessionLog)
            let identity = try await adapter.connect()
            closeLink = { await adapter.disconnect() }
            readVoltage = { await adapter.readVoltage() }
            channel = ElmChannel(adapter)
            adapterText = [identity.name, identity.ati, identity.sti].compactMap { $0 }.joined(separator: " · ")
            capabilities = identity.capabilities
        }
        self.channel = channel
        let service = ObdService(channel: channel)
        self.service = service
        await service.prepare()
        supportedPIDs = await service.supportedPIDs.sorted()
        protocolNumber = await service.protocolNumber
        // Mode 09 VIN goes to the DME (OBD "functional" has no other meaning over HSFZ):
        // on a gateway where the DME never answers, fall back to the UDS VIN DID on
        // whichever other module responds, the same way the module scan already does.
        var identifiedVIN = await service.readVIN()
        if identifiedVIN == nil, choice == .enet { identifiedVIN = await identifyVINViaModules(channel) }
        loadVehicle(identifiedVIN ?? "unknown")
        await applyVehicle()
        voltage = await readVoltage?()
        state = .connected
        startPolling()
    }

    func disconnect() async {
        bmwTask?.cancel()
        await bmwTask?.value
        bmwTask = nil
        benchmarkTask?.cancel()
        await benchmarkTask?.value
        benchmarkTask = nil
        benchmarkPhase = .idle
        pollTask?.cancel()
        await pollTask?.value
        pollTask = nil
        if service != nil { await endSession() }
        await closeLink?()
        closeLink = nil
        service = nil
        channel = nil
        logTask?.cancel()
        capabilities = nil
        adapterText = ""
        supportedPIDs = []
        snapshot = VehicleSnapshot()
        mode22Results = [:]
        mode22Status = nil
        recording = false
        state = .disconnected
    }

    private func endSession() async {
        cues += fuelTrim.onTripEnded(id: String(Int(sessionStarted.timeIntervalSince1970)), durationS: Date().timeIntervalSince(sessionStarted))
        await persist()
    }

    private func lost() async {
        await endSession()
        await closeLink?()
        closeLink = nil
        service = nil
        channel = nil
        pollTask = nil
        recording = false
        benchmarkPhase = .idle
        state = .lost
    }

    // MARK: Vehicle

    /// Asks the UDS VIN DID (0xF190) of each known BMW module directly, bypassing the
    /// DME-only OBD path. Used when `readVIN()` found nothing, e.g. a gateway whose DME
    /// does not answer at all but whose other modules do.
    private func identifyVINViaModules(_ channel: any DiagChannel) async -> String? {
        let scanner = ModuleScanner(channel: channel)
        for module in BMWModules.known {
            guard let bytes = try? await scanner.read(module.address, BMWDID.vin) else { continue }
            let text = String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            if !text.isEmpty { return text }
        }
        return nil
    }

    private func loadVehicle(_ newVIN: String) {
        vin = newVIN
        let record = store.vehicle(vin)
        profileId = record?.profileId
        care = store.care(vin)
        healthRecords = store.healthHistory(vin)
        benchmarks = store.benchmarks(vin)
        dtcResults = [:]
        readiness = nil
        readinessRead = false
        freezeFrame = nil
        freezeRead = false
        modules = []
        vehicleOrder = nil
        dumps = [:]
        features = []
        resetCoding()
        loadBackups()
        cues = []
        recorded = []
        recordedMode22 = []
        okAt = [:]
        history = MetricHistory()
        mode22History = [:]
        for (name, samples) in care.history {
            guard let key = MetricKey(rawValue: name) else { continue }
            for sample in samples { history.record([key: sample.value], t: sample.t) }
        }
        learner = BaselineLearner(metrics: care.baselines)
        overheat = OverheatWatchdog()
        thermostat = ThermostatWatch(learner: learner)
        fuelTrim = FuelTrimMonitor(learner: learner)
        battery = BatteryGuardian()
        let onEvent: (ProtectionEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated { self?.care.events.append(event) }
        }
        overheat.onEvent = onEvent
        thermostat.onEvent = onEvent
        fuelTrim.onEvent = onEvent
        battery.onEvent = onEvent
        battery.onCrank = { [weak self] crank in
            MainActor.assumeIsolated { self?.care.cranks.append(crank) }
        }
        if vin != "unknown" { store.save(VehicleRecord(vin: vin, profileId: profileId)) }
    }

    func selectProfile(_ id: String?) {
        profileId = id
        store.save(VehicleRecord(vin: vin, profileId: id))
        Task { await applyVehicle() }
    }

    private func applyVehicle() async {
        await service?.setVehicle(.init(mode22Platform: mode22Platform, mode22Addressing: profile.mode22Addressing))
    }

    func setMode22ForceAll(_ on: Bool) {
        Task { await service?.setMode22ForceAll(on) }
    }

    private func persist() async {
        care.baselines = learner.metrics
        care.history = Dictionary(uniqueKeysWithValues: history.recorded.compactMap { key in
            history.series(key).map { (key.rawValue, $0.samples) }
        })
        care.events = Array(care.events.suffix(500))
        care.cranks = Array(care.cranks.suffix(200))
        store.save(care, vin: vin)
        let entries = await sessionLog.entries
        if !entries.isEmpty { store.saveSession(entries, vin: vin, started: sessionStarted) }
    }

    // MARK: Polling

    private func startPolling() {
        guard let service else { return }
        pollTask = Task {
            var first = true
            var lastSave = Date()
            while !Task.isCancelled {
                do {
                    let patch = try await service.pollOnce(forceAll: first)
                    first = false
                    await consume(patch, service)
                } catch {
                    if !Task.isCancelled { await lost() }
                    return
                }
                if Date().timeIntervalSince(lastSave) > 30 {
                    lastSave = Date()
                    await persist()
                }
                try? await Task.sleep(for: .milliseconds(Int(PollScheduler.fastIntervalMs)))
            }
        }
    }

    private func consume(_ patch: [MetricKey: Double], _ service: ObdService) async {
        snapshot = await service.snapshot
        let session = await service.mode22
        mode22Results = await session?.results ?? [:]
        mode22Status = await session?.status
        let now = Date().timeIntervalSince1970 * 1000
        history.record(patch, t: now)
        for (id, r) in mode22Results {
            guard let value = r.value, let at = r.okAt else { continue }
            mode22History[id, default: MetricRingBuffer(capacity: MetricHistory.defaultCapacity,
                                                        minIntervalMs: MetricHistory.defaultMinIntervalMs)].record(at, value)
        }
        if recording {
            recorded += patch.map { (now, $0.key, $0.value) }
            for def in Mode22.allDefs {
                guard let r = mode22Results[def.id], let value = r.value, let at = r.okAt, okAt[def.id] != at else { continue }
                okAt[def.id] = at
                recordedMode22.append(Mode22CsvRow(ts: at, did: def.did, value: value, raw: (r.raw ?? []).map { String(format: "%02X", $0) }.joined()))
            }
        }
        guard !patch.isEmpty else { return }
        // Watchdogs judge only values read in this cycle's session, never an empty frame.
        let context = CareContext(now: now, vehicle: profile, ambientC: snapshot.ambientC)
        var frame = snapshot
        frame.timestamp = now
        let new = overheat.evaluate(frame, context) + thermostat.evaluate(frame, context)
            + fuelTrim.evaluate(frame, context) + battery.evaluate(frame, context)
        for cue in new where !cues.contains(where: { $0.id == cue.id }) { cues.append(cue) }
    }

    // MARK: Diagnostics

    private func diagnostic(_ body: @escaping @MainActor (ObdService) async -> Void) {
        guard let service, !busy else { return }
        busy = true
        Task {
            await body(service)
            busy = false
        }
    }

    private func loadDTCs(_ service: ObdService) async {
        for status in [DTCStatus.stored, .pending, .permanent] { dtcResults[status] = await service.readDTCs(status) }
    }

    func readDTCs() { diagnostic { await self.loadDTCs($0) } }

    func clearDTCs() {
        diagnostic { service in
            do {
                try await service.clearDTCs(confirmed: true)
                self.errorText = nil
                self.freezeFrame = nil
                self.freezeRead = false
                self.readiness = nil
                self.readinessRead = false
                await self.loadDTCs(service)
            } catch {
                self.errorText = "\(error)"
            }
        }
    }

    func readReadiness() {
        diagnostic {
            self.readiness = await $0.readReadiness()
            self.readinessRead = true
        }
    }

    func readFreezeFrame() {
        diagnostic {
            self.freezeFrame = await $0.readFreezeFrame()
            self.freezeRead = true
        }
    }

    func refreshVoltage() {
        Task { voltage = await readVoltage?() }
    }

    func scanHealth() {
        diagnostic { service in
            await self.loadDTCs(service)
            self.readiness = await service.readReadiness()
            self.readinessRead = true
            var codes: [HealthInput.Code] = []
            var answered = self.readiness != nil
            for result in self.dtcResults.values {
                guard case .ok(let list, _) = result else { continue }
                answered = true
                codes += list.map { HealthInput.Code(code: $0.code, status: $0.status) }
            }
            // A failed scan must not score as a clean car.
            guard answered else { self.errorText = s("The car did not answer the scan.", "Araç taramaya yanıt vermedi."); return }
            self.errorText = nil
            let supported = self.readiness?.monitors.filter(\.supported).count ?? 0
            let input = HealthInput(
                now: Date().timeIntervalSince1970 * 1000, dtcs: codes,
                protectionEvents: self.care.events.map { .init(type: $0.type, severity: $0.severity, t: $0.t) },
                cranks: self.care.cranks.map { .init(date: $0.date, minVoltage: $0.minVoltage) },
                readiness: self.readiness.map { .init(incompleteCount: $0.incompleteCount, supportedCount: supported, milOn: $0.milOn) },
                hasScanned: true)
            self.healthRecords.append(HealthRecord(date: Date(), report: HealthScore.compute(input)))
            self.healthRecords = Array(self.healthRecords.suffix(100))
            self.store.saveHealth(self.healthRecords, vin: self.vin)
        }
    }

    // MARK: BMW

    /// Polling pauses: ELM module addressing changes adapter headers.
    private func bmw(_ body: @escaping @MainActor (ModuleScanner) async throws -> Void) {
        guard let channel, state == .connected, !busy, benchmarkPhase == .idle || benchmarkPhase == .notAtRest else { return }
        busy = true
        bmwTask = Task {
            pollTask?.cancel()
            await pollTask?.value
            var linkLost = false
            do {
                try await body(ModuleScanner(channel: channel))
                errorText = nil
            } catch is CancellationError {
            } catch LinkError.disconnected {
                linkLost = true
            } catch {
                errorText = "\(error)"
            }
            busy = false
            if linkLost { await lost() } else if !Task.isCancelled { startPolling() }
        }
    }

    func scanModules() {
        bmw { scanner in
            self.dumps = [:]
            self.modules = try await scanner.scan()
            self.vehicleOrder = try await scanner.vehicleOrder(self.modules)
        }
    }

    func dumpCoding(_ ecu: UInt8) {
        bmw { self.dumps[ecu] = try await $0.dump(ecu) }
    }

    func loadRecipes() {
        recipes = store.recipes().compactMap { item in (try? Recipe.load(item.data)).map { (item.file, $0) } }
    }

    func importRecipe(_ data: Data?, fileName: String) {
        do {
            guard let data else { throw CocoaError(.fileReadUnknown) }
            _ = try Recipe.load(data)
            try store.saveRecipe(data, fileName: fileName)
            errorText = nil
            features = []
            loadRecipes()
        } catch {
            errorText = "\(error)"
        }
    }

    func readFeatures(_ recipe: Recipe) {
        features = []
        bmw { self.features = try await $0.features(recipe) }
    }

    func loadBackups() { backups = store.backups(vin).map { ($0, nil) } }

    func verifyBackup(_ url: URL) {
        guard let i = backups.firstIndex(where: { $0.url == url }) else { return }
        backups[i].ok = store.verifyBackup(url)
    }

    func createBackup() {
        loadRecipes()
        var extra: [UInt8: Set<UInt16>] = [:]
        for entry in recipes.flatMap(\.recipe.entries) { extra[entry.ecuAddress, default: []].insert(entry.didNumber) }
        let vin = vin
        bmw { scanner in
            let backup = try await scanner.backup(vin: vin, extra: extra)
            try self.store.saveBackup(JSONEncoder().encode(backup), vin: vin)
            self.loadBackups()
            let missing = backup.modules.flatMap { m in (m.failed ?? []).map { "\(m.address)/\($0)" } }
            if !missing.isEmpty { throw IncompleteBackup(missing: missing) }
        }
    }

    // MARK: Twin, recipes, backups, module faults

    func startTwin(_ url: URL?) {
        Task {
            do {
                let port = try await twin.start(twinJSON: url)
                twinPort = port
                connect(.enet, target: "127.0.0.1:\(port)")
            } catch { errorText = "\(error)" }
        }
    }

    func stopTwin() {
        Task {
            await disconnect()
            twin.stop()
            twinPort = nil
        }
    }

    func deleteRecipe(_ file: String) {
        do { try store.deleteRecipe(file); features = []; loadRecipes() } catch { errorText = "\(error)" }
    }

    func deleteBackup(_ url: URL) {
        do { try store.deleteBackup(url); loadBackups() } catch { errorText = "\(error)" }
    }

    func loadBackupFile(_ url: URL) -> CodingBackup? {
        store.loadBackup(url).flatMap { try? JSONDecoder().decode(CodingBackup.self, from: $0) }
    }

    /// `other == nil`: compare with the live car (reads every module of the backup).
    func compareBackup(_ url: URL, with other: URL?) {
        backupDiff = nil
        guard let a = loadBackupFile(url) else { errorText = s("Backup failed the SHA256 check.", "Yedek SHA256 kontrolünü geçemedi."); return }
        if let other {
            guard let b = loadBackupFile(other) else { errorText = s("Backup failed the SHA256 check.", "Yedek SHA256 kontrolünü geçemedi."); return }
            backupDiff = BackupCompare.compare(a, b)
            return
        }
        bmw { scanner in
            var live: [UInt8: CodingDump] = [:]
            for ecu in a.addresses { live[ecu] = try await scanner.dump(ecu) }
            self.backupDiff = BackupCompare.compare(a, live: live)
        }
    }

    /// One-module block restore recipe from a backup (goes through CodingWizard / CodingEngine like any restore).
    func moduleRestoreRecipe(_ url: URL, ecu: UInt8) -> Recipe? {
        guard let backup = loadBackupFile(url), let dump = backup.dump(ecu),
              let m = backup.modules.first(where: { $0.address.hasPrefix(String(format: "%02X", ecu)) }),
              let raw = m.svk, let cafd = RecipeFactory.cafd(for: SVKEntry.parse(hexBytes(raw)))
        else { return nil }
        let blocks = dump.blocks.filter { (0x3000...0x30FF).contains($0.key) }
        return RecipeFactory.blockRestore(module: ecu, blocks: blocks, cafd: cafd, names: Dictionary(uniqueKeysWithValues: blocks.keys.map { ($0, catalogNames(ecu, $0)) }))
    }

    /// Catalog fields of the coding catalog, loaded once.
    @ObservationIgnored private(set) lazy var catalogFields: [CatalogField] = {
        Bundle.main.url(forResource: "gizli-ozellikler-katalog", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.map(CodingCatalog.load) ?? []
    }()

    /// Field names and value labels of a DID; they go into recipe titles so CodingDenyList sees the block's content.
    func catalogNames(_ ecu: UInt8, _ did: UInt16) -> [String] {
        Array(Set(CodingCatalog.fields(catalogFields, module: ecu, did: did).flatMap { [$0.name] + $0.values.flatMap { $0.label.values } })).sorted()
    }

    func cafd(_ ecu: UInt8) -> String? {
        RecipeFactory.cafd(for: identities[ecu]?.svk ?? modules.first { $0.address == ecu }?.svk ?? [])
    }

    func identify(_ ecu: UInt8) { bmw { self.identities[ecu] = try await $0.identify(ecu) } }

    /// Identity + coding blocks + faults of every module; per-module failures are listed, a lost link is not.
    func readAll() {
        bmw { scanner in
            if self.modules.isEmpty { self.modules = try await scanner.scan() }
            var results: [BatchResult] = []
            for m in self.modules {
                do {
                    self.identities[m.address] = try await scanner.identify(m.address)
                    let d = try await scanner.dump(m.address)
                    self.dumps[m.address] = d
                    if let l = try await scanner.readDTCs(m.address) { self.moduleDTCs[m.address] = l }
                    results.append(BatchResult(ecu: m.address, ok: d.failed.isEmpty, detail: "\(d.blocks.count) " + s("blocks", "blok")))
                } catch is CancellationError { throw CancellationError()
                } catch LinkError.disconnected { throw LinkError.disconnected
                } catch { results.append(BatchResult(ecu: m.address, ok: false, detail: "\(error)")) }
            }
            self.batch = results
        }
    }

    // MARK: Flash (simulator only; every gate lives in FlashEngine)

    func readDMEIdentity() { identify(0x12) }

    private func flashEngine() -> FlashEngine? {
        guard let channel, let capabilities else { return nil }
        let (store, vin) = (store, vin)
        return FlashEngine(channel: channel, host: tcpHost, capabilities: capabilities, persist: { try store.saveFlashImage($0, vin: vin, name: $1) })
    }

    private func flash(_ body: @escaping @MainActor (FlashEngine) async throws -> String) {
        flashMessage = nil
        flashFailed = false
        guard let engine = flashEngine() else { return }
        bmw { _ in
            do { self.flashMessage = try await body(engine) } catch let e as FlashError { self.flashMessage = self.flashText(e); self.flashFailed = true }
            self.flashStep = nil
        }
    }

    func readFlash(_ ecu: UInt8) {
        flash { engine in
            let r = try await engine.readFlash(ecu)
            self.lastFlashRead = r.url
            return s("Flash read and saved: ", "Flaş okundu ve kaydedildi: ") + r.url.lastPathComponent
        }
    }

    func planFlash(_ ecu: UInt8, image: [UInt8]) {
        flashPlan = nil
        flash { engine in
            self.flashPlan = try await engine.plan(ecu, image: image)
            return s("Backup taken; review the changes.", "Yedek alındı; değişiklikleri inceleyin.")
        }
    }

    func executeFlash(confirmed: Bool) {
        guard let plan = flashPlan else { return }
        flash { engine in
            try await engine.execute(plan, confirmed: confirmed) { step in Task { @MainActor in self.flashStep = step } }
            self.flashPlan = nil
            self.identify(plan.ecu)
            return s("Flashed and verified by reading back.", "Flaşlandı ve geri okunarak doğrulandı.")
        }
    }

    func recoverFlash() {
        guard let plan = flashPlan else { return }
        flash { engine in
            try await engine.recover(plan)
            self.flashPlan = nil
            return s("Backup image written back.", "Yedek imaj geri yazıldı.")
        }
    }

    func flashText(_ e: FlashError) -> String {
        func lock(_ l: FlashLock) -> String {
            switch l {
            case .notSimulator: s("Not the simulator: flashing a real car is not possible.", "Simülatör değil: gerçek araca flaş atılamaz.")
            case .noFlashMarker: s("The target ECU has no simulator flash marker.", "Hedef ECU'da simülatör flaş işareti yok.")
            case .adapter: s("This adapter cannot flash.", "Bu adaptör flaş atamaz.")
            case .lowVoltage(let v): s("Voltage too low: ", "Voltaj düşük: ") + String(format: "%.1f V < %.1f V", v, FlashEngine.minimumVoltage)
            case .noRegion: s("No flash region reported by the ECU.", "ECU flaş bölgesi bildirmedi.")
            case .incompatibleImage(let why): s("Image not compatible: ", "İmaj uyumsuz: ") + why
            }
        }
        return switch e {
        case .locked(let l): l.map(lock).joined(separator: "\n")
        case .backupFailed(let w): s("Backup failed, nothing written: ", "Yedek başarısız, hiçbir şey yazılmadı: ") + w
        case .sizeMismatch: s("Image size differs from the flash region.", "İmaj boyutu flaş bölgesinden farklı.")
        case .securityAccessUnavailable: s("The ECU requires security access; flashing is blocked.", "ECU güvenlik erişimi istiyor; flaş engellendi.")
        case .negative(let step, let nrc): s("Refused at ", "Reddedildi: ") + step + String(format: " (NRC %02X)", nrc)
        case .noResponse(let step): s("No response at ", "Yanıt yok: ") + step
        case .checkFailed: s("Memory check failed.", "Bellek kontrolü başarısız.")
        case .verifyMismatch: s("Read-back differs from the image.", "Geri okuma imajdan farklı.")
        case .notConfirmed: s("Not confirmed.", "Onaylanmadı.")
        case .interrupted(let backup, let step): s("Interrupted at ", "Kesildi: ") + step + s(". Use Recover from backup: ", ". Yedekten kurtar'ı kullanın: ") + backup.lastPathComponent
        }
    }

    func compareAllWithBackup(_ url: URL) { compareBackup(url, with: nil) }

    func exportECUReport() -> String {
        let mods: [[String: Any]] = modules.map { m in
            let svk = (identities[m.address]?.svk ?? m.svk).map { "\($0.sgbmID)" }
            return ["address": String(format: "%02X", m.address), "name": m.name, "svk": svk,
                    "blocks": Dictionary(uniqueKeysWithValues: (dumps[m.address]?.blocks ?? [:]).map { (String(format: "%04X", $0.key), hex($0.value)) }),
                    "dtc": (moduleDTCs[m.address] ?? []).map(\.hex)]
        }
        let data = try? JSONSerialization.data(withJSONObject: ["vin": vin, "modules": mods], options: [.prettyPrinted, .sortedKeys])
        return data.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    var vehicleOrderParsed: VehicleOrder? { vehicleOrder.flatMap { VehicleOrder.parse(bytes: $0.data) } }

    /// Local file only; the FA is never written to the car.
    func saveFA(_ fa: VehicleOrder, name: String) {
        do { _ = try store.saveFA(Data(fa.text.utf8), vin: vin, name: name) } catch { errorText = "\(error)" }
    }

    func loadFA(_ url: URL) -> VehicleOrder? {
        (try? String(contentsOf: url, encoding: .utf8)).flatMap(VehicleOrder.parse)
    }

    func readRelayedEngine() {
        bmw { scanner in
            var out: [UInt16: Double] = [:]
            for did in EGSRelay.dids {
                if let b = try await scanner.read(0x18, did), let v = EGSRelay.decode(did, b) { out[did] = v }
            }
            self.relayed = out
        }
    }

    /// nil = every scanned module (scans first when none is known).
    func readModuleDTCs(_ ecu: UInt8?) {
        bmw { scanner in
            if self.modules.isEmpty { self.modules = try await scanner.scan() }
            var out = self.moduleDTCs
            for address in ecu.map({ [$0] }) ?? self.modules.map(\.address) {
                if let list = try await scanner.readDTCs(address) { out[address] = list } else { out[address] = nil }
            }
            self.moduleDTCs = out
        }
    }

    /// Simulator only: ModuleService refuses unless SimulatorIdentity matches.
    func clearModuleDTCs(_ ecu: UInt8) {
        guard let channel else { return }
        let host = tcpHost
        bmw { scanner in
            do { try await ModuleService.clearDTCs(channel: channel, host: host, ecu: ecu) } catch let e as CodingError { self.codingMessage = codingText(e) }
            if let list = try await scanner.readDTCs(ecu) { self.moduleDTCs[ecu] = list }
        }
    }

    // MARK: Coding (simulator only in this version)

    func resetCoding() {
        codingPlan = nil
        codingMessage = nil
    }

    private func coding(_ recipe: Recipe, _ body: @escaping @MainActor (CodingEngine) async throws -> Void) {
        guard let channel, let capabilities else { return }
        codingMessage = nil
        let store = store
        // No SecurityAccessProvider ships with the app: ECUs that demand 0x27 stay locked.
        let engine = CodingEngine(channel: channel, host: tcpHost, capabilities: capabilities, recipe: recipe,
                                  recipeVerified: { store.isSimulatorVerified($0) },
                                  persist: { try store.saveBackup($0, vin: $1) })
        bmw { _ in
            do { try await body(engine) } catch let error as CodingError { self.codingMessage = codingText(error) }
            self.loadBackups()
        }
    }

    func planCoding(_ recipe: Recipe, _ entry: Recipe.Entry, _ value: Recipe.Value) {
        codingPlan = nil
        coding(recipe) { self.codingPlan = try await $0.plan(entry, value: value) }
    }

    func planRestore(_ recipe: Recipe, _ file: URL) {
        codingPlan = nil
        coding(recipe) { self.codingPlan = try await $0.restorePlan(from: file) }
    }

    func executeCoding(_ recipe: Recipe, confirmed: Bool) {
        guard let plan = codingPlan else { return }
        coding(recipe) { engine in
            self.codingPlan = nil
            try await engine.execute(plan, confirmed: confirmed)
            plan.entries.forEach { self.store.markSimulatorVerified($0) }
            self.features = []
            self.codingMessage = s("Written and verified by reading back.", "Yazıldı ve geri okunarak doğrulandı.")
        }
    }

    // MARK: Benchmark

    /// Waits for standstill, then records from the launch to 120 km/h, a stop, or 30 s.
    func armBenchmark() {
        guard let service, !busy, benchmarkPhase == .idle || benchmarkPhase == .notAtRest else { return }
        benchmarkTask = Task {
            pollTask?.cancel()
            await pollTask?.value
            var samples: [(Date, Double)] = []
            var launched: Date?
            do {
                guard try await service.readPID(0x0d) == 0 else {
                    benchmarkPhase = .notAtRest
                    startPolling()
                    return
                }
                benchmarkPhase = .ready
                while !Task.isCancelled {
                    guard let speed = try await service.readPID(0x0d) else {
                        try await Task.sleep(for: .milliseconds(50))
                        continue
                    }
                    let now = Date()
                    benchmarkSpeed = speed
                    if let launched {
                        samples.append((now, speed))
                        if speed >= 120 || speed == 0 || now.timeIntervalSince(launched) > 30 { break }
                    } else if speed > 0 {
                        launched = now
                        benchmarkPhase = .running
                        samples.append((now, speed))
                    } else {
                        samples = [(now, speed)]
                    }
                    // Real adapters pace themselves; this only keeps instant replies from spinning.
                    try await Task.sleep(for: .milliseconds(10))
                }
            } catch is CancellationError {
            } catch {
                await lost()
                return
            }
            guard !Task.isCancelled else { return }
            if let first = samples.first?.0, samples.count > 1 {
                benchmarks.append(BenchmarkRecord(result: AccelTestRunner.compute(samples: samples),
                                                  times: samples.map { $0.0.timeIntervalSince(first) }, speeds: samples.map(\.1)))
                store.saveBenchmarks(benchmarks, vin: vin)
            }
            benchmarkPhase = .idle
            startPolling()
        }
    }

    func cancelBenchmark() {
        guard benchmarkPhase != .idle else { return }
        let task = benchmarkTask
        task?.cancel()
        benchmarkPhase = .idle
        if state == .connected {
            Task {
                await task?.value
                if service != nil { startPolling() }
            }
        }
    }

    func deleteBenchmark(_ id: UUID) {
        benchmarks.removeAll { $0.id == id }
        store.saveBenchmarks(benchmarks, vin: vin)
    }
}

private func hexBytes(_ s: String) -> [UInt8] {
    let c = Array(s.filter(\.isHexDigit))
    return stride(from: 0, to: c.count - 1, by: 2).compactMap { UInt8(String(c[$0...$0 + 1]), radix: 16) }
}

private struct IncompleteBackup: Error, CustomStringConvertible {
    let missing: [String]
    // Saved, but the user must know it is partial.
    var description: String { "Backup saved but INCOMPLETE / Yedek kaydedildi ama EKSİK (ECU/DID): " + missing.joined(separator: ", ") }
}
