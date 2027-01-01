/// Crank and charging-voltage watch. EFB rest-voltage bands.
public final class BatteryGuardian {
    private static let restWarn = 12.45
    private static let restDeep = 12.2

    public var onEvent: ((ProtectionEvent) -> Void)?
    public var onCrank: ((CrankRecord) -> Void)?
    private var voltageSamples: [(t: Double, v: Double)] = []
    /// A crank is only judged once the engine has been seen stopped.
    private var engineWasOff = false
    private var restingBuffer: [Double] = []
    private var chargingLowStreakStart: Double?
    private var overchargeStreakStart: Double?
    private var chargingAnnounced = false
    private var crankAnnouncedAt = 0.0

    public init(onEvent: ((ProtectionEvent) -> Void)? = nil, onCrank: ((CrankRecord) -> Void)? = nil) {
        self.onEvent = onEvent
        self.onCrank = onCrank
    }

    @discardableResult
    public func evaluate(_ snapshot: VehicleSnapshot, _ context: CareContext) -> [CareCue] {
        let now = context.now
        let rpm = snapshot.rpm ?? 0
        var cues: [CareCue] = []

        if let v = snapshot.voltage {
            voltageSamples.append((now, v))
            voltageSamples.removeAll { now - $0.t > 30_000 }
            if rpm < 50 {
                restingBuffer.append(v)
                if restingBuffer.count > 20 { restingBuffer.removeFirst() }
            }
        }

        if rpm < 50 { engineWasOff = true }
        if engineWasOff && rpm >= 200 && now - crankAnnouncedAt > 5000 {
            engineWasOff = false
            crankAnnouncedAt = now
            let minVoltage = voltageSamples.filter { now - $0.t <= 3000 }.map(\.v).min() ?? snapshot.voltage ?? 12.6
            let last = restingBuffer.suffix(5)
            let resting = last.isEmpty ? minVoltage : last.reduce(0, +) / Double(last.count)
            onCrank?(CrankRecord(date: now, minVoltage: minVoltage, restingVoltage: resting,
                                 recoveryVoltage: snapshot.voltage ?? resting, ambientC: context.ambientC ?? snapshot.ambientC))
            if resting < Self.restDeep {
                cues.append(CareCue(id: "battery.deep", text: "Battery resting voltage is low — consider a charge or health check.", severity: .protective))
                onEvent?(ProtectionEvent(type: "lowVoltage", severity: "alarm", t: now, value: resting, thresholdUsed: Self.restDeep))
            } else if resting < Self.restWarn {
                cues.append(CareCue(id: "battery.warn", text: "Battery resting voltage is a bit low.", severity: .coach))
            }
        }

        cues += evaluateCharging(snapshot, context)
        return cues
    }

    private func evaluateCharging(_ snapshot: VehicleSnapshot, _ context: CareContext) -> [CareCue] {
        let now = context.now
        let rpm = snapshot.rpm ?? 0
        var cues: [CareCue] = []

        if rpm > 900 && (snapshot.voltage ?? 99) < 13.2 {
            let start = chargingLowStreakStart ?? now
            chargingLowStreakStart = start
            if now - start >= 60_000 && !chargingAnnounced {
                chargingAnnounced = true
                cues.append(CareCue(id: "battery.chargingLow", text: "Charging voltage is low while the engine is running.", severity: .protective))
            }
        } else {
            chargingLowStreakStart = nil
            chargingAnnounced = false
        }

        let ambient = context.ambientC ?? snapshot.ambientC ?? 25
        let limit = 14.7 + min(max((25 - ambient) * 0.02, 0), 0.5)
        if rpm > 900, let v = snapshot.voltage, v > limit + 0.3 {
            let start = overchargeStreakStart ?? now
            overchargeStreakStart = start
            if now - start >= 60_000 {
                cues.append(CareCue(id: "battery.overcharge", text: "Charging voltage looks unusually high.", severity: .protective))
            }
        } else {
            overchargeStreakStart = nil
        }
        return cues
    }

    public func resetTrip() {
        voltageSamples = []
        engineWasOff = false
        chargingLowStreakStart = nil
        overchargeStreakStart = nil
        chargingAnnounced = false
    }
}
