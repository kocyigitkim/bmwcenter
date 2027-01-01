/// Watches long-term fuel trim for a lean/rich drift pattern across trips.
public final class FuelTrimMonitor {
    private static let thermostatOpenC = 88.0

    public var onEvent: ((ProtectionEvent) -> Void)?
    public let learner: BaselineLearner
    private var bandAccum: [String: (sum: Double, n: Int)] = [:]
    private var sessionHits: [String: (tripIds: Set<String>, durationS: Double)] = [:]

    public init(learner: BaselineLearner = BaselineLearner(), onEvent: ((ProtectionEvent) -> Void)? = nil) {
        self.learner = learner
        self.onEvent = onEvent
    }

    @discardableResult
    public func evaluate(_ snapshot: VehicleSnapshot, _ context: CareContext) -> [CareCue] {
        guard let ltft = snapshot.ltftBank1 else { return [] }
        let total = ltft + (snapshot.stftBank1 ?? 0)
        let coolant = snapshot.coolantC ?? 0
        let fuel = snapshot.fuelLevelPct ?? 100
        let load = snapshot.engineLoadPct ?? 0
        let speed = snapshot.speedKmh ?? 0
        let rpm = snapshot.rpm ?? 0

        if coolant <= Self.thermostatOpenC - 5 || fuel <= 15 { return [] }
        if load < 5 && rpm > 1200 { return [] } // decel fuel cut-off proxy

        let band: String
        if speed <= 3 && load <= 25 { band = "idle" }
        else if load >= 25 && load <= 65 { band = "part" }
        else if load >= 65 { band = "high" }
        else { return [] }

        learner.observe("ltft.\(band)", value: total, minSamples: 60, range: -40...40, now: context.now)
        var acc = bandAccum[band] ?? (0, 0)
        acc.sum += total
        acc.n += 1
        bandAccum[band] = acc
        return []
    }

    public func onTripEnded(id: String, durationS: Double) -> [CareCue] {
        let accum = bandAccum
        bandAccum = [:]
        func avg(_ band: String) -> Double? { accum[band].flatMap { $0.n > 0 ? $0.sum / Double($0.n) : nil } }
        if durationS < 60 { return [] }

        let idle = avg("idle"), part = avg("part"), high = avg("high")
        let pattern: String
        if let i = idle, i > 20, (part ?? 0) <= 10, (high ?? 0) <= 10 { pattern = "lean_idle" }
        else if let i = idle, i > 20, (part ?? 0) > 20 { pattern = "lean_all" }
        else if let h = high, h > 20, (idle ?? 0) <= 10 { pattern = "lean_high" }
        else if let i = idle, i < -20, (part ?? 0) < -20 { pattern = "rich_all" }
        else { return [] }

        var hit = sessionHits[pattern] ?? ([], 0)
        hit.tripIds.insert(id)
        hit.durationS += durationS
        sessionHits[pattern] = hit
        if hit.tripIds.count < 3 || hit.durationS < 20 * 60 { return [] }

        onEvent?(ProtectionEvent(type: "fuelTrim", severity: "alarm", t: nowMs(), value: idle ?? part ?? high ?? 0, thresholdUsed: 20))
        // Cleared once announced, so the pattern has to establish itself again.
        sessionHits[pattern] = nil
        return [CareCue(id: "trim.drift", text: "Fuel trim has been drifting outside normal range across recent trips.", severity: .coach)]
    }

    public func resetTrip() { bandAccum = [:] }
}
