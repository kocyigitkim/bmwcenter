/// Slow warmup (stuck-open thermostat), highway over-cooling, and post-warmup spikes (stuck-closed).
public final class ThermostatWatch {
    private static let slowWarmupMinDistanceKm = 5.0
    private static let slowWarmupMinMovingMs = 8.0 * 60 * 1000

    public var onEvent: ((ProtectionEvent) -> Void)?
    public let learner: BaselineLearner
    private var warmupStart: Double?
    private var warmupWork = 0.0
    private var lastSampleAt: Double?
    private var warmupDone = false
    private var consecutiveSlow = 0
    private var highwayCoolSince: Double?
    private var lastCoolant: Double?
    private var spikeWatchStart: Double?
    private var spikeWatchBaseC: Double?
    private var movingMs = 0.0
    private var movingDistanceKm = 0.0
    private var slowWarmupAnnounced = false

    public init(learner: BaselineLearner = BaselineLearner(), onEvent: ((ProtectionEvent) -> Void)? = nil) {
        self.learner = learner
        self.onEvent = onEvent
    }

    public func evaluate(_ snapshot: VehicleSnapshot, _ context: CareContext) -> [CareCue] {
        guard let coolant = snapshot.coolantC else { return [] }
        let now = context.now
        let speed = snapshot.speedKmh ?? 0
        let normLoad = snapshot.engineLoadPct ?? 0
        let rpm = snapshot.rpm ?? 0
        let ambient = context.ambientC ?? snapshot.ambientC ?? 15
        let profile = context.vehicle
        let warmupTarget = profile.warmupTargetC
        let thermostatOpen = profile.thermostatOpenC.value
        var cues: [CareCue] = []

        if warmupStart == nil && snapshot.isEngineRunning {
            warmupStart = now
            warmupWork = 0
            lastSampleAt = now
        }

        if !warmupDone, let start = warmupStart {
            let dt = lastSampleAt.map { min(2, (now - $0) / 1000) } ?? 1
            lastSampleAt = now
            warmupWork += normLoad * rpm * dt
            if speed >= 5 {
                movingMs += dt * 1000
                movingDistanceKm += speed / 3600 * dt
            }

            // Deterministic rule, independent of the learned baseline.
            let coldPenaltyKm = min(max((15 - ambient) * 0.25, 0), 4)
            if !slowWarmupAnnounced && movingDistanceKm >= Self.slowWarmupMinDistanceKm + coldPenaltyKm
                && movingMs >= Self.slowWarmupMinMovingMs && coolant < warmupTarget - 10 {
                slowWarmupAnnounced = true
                cues.append(CareCue(id: "thermostat.slowWarmup", text: "Engine still hasn't reached operating temperature after several km — thermostat may be stuck open.", severity: .protective))
                onEvent?(ProtectionEvent(type: "thermostat", severity: "alarm", t: now, value: coolant, thresholdUsed: warmupTarget))
            }

            if coolant >= warmupTarget {
                let wNorm = warmupWork / (1 + max(0, 20 - ambient) * 0.02)
                let bucket = bucketAmbient(ambient)
                let snap = learner.snapshot("warmup.work", bucket: bucket) // judged before this observation
                learner.observe("warmup.work", value: wNorm, bucket: bucket, minSamples: 8, range: 0...5_000_000, now: now)
                if let snap, snap.isMature, wNorm > snap.p50 * 1.6 {
                    consecutiveSlow += 1
                    if consecutiveSlow >= 3 {
                        cues.append(CareCue(id: "thermostat.slow", text: "Engine is taking longer than usual to warm up — possible stuck-open thermostat.", severity: .coach))
                    }
                } else if let snap, wNorm <= snap.p50 {
                    consecutiveSlow = 0
                }
                warmupDone = true
            }

            let openTimeoutMs: Double = (ambient > 5 ? 900 : 1500) * 1000
            if now - start > openTimeoutMs && coolant < warmupTarget - 8 {
                cues.append(CareCue(id: "thermostat.open", text: "Coolant is slow to reach operating temperature — thermostat may be stuck open.", severity: .coach))
            }
        }

        if speed > 80 {
            let since = highwayCoolSince ?? now
            highwayCoolSince = since
            let coldPenalty = min(max((10 - ambient) * 0.6, 0), 8)
            if now - since >= 300_000 && coolant < thermostatOpen - 12 - coldPenalty {
                cues.append(CareCue(id: "thermostat.highway", text: "Engine runs noticeably cooler at highway speed than expected.", severity: .coach))
                highwayCoolSince = now + 600_000
            }
        } else {
            highwayCoolSince = nil
        }

        if warmupDone {
            if let last = lastCoolant, coolant - last > 2, spikeWatchStart == nil {
                spikeWatchStart = now
                spikeWatchBaseC = last
            }
            if let start = spikeWatchStart {
                if let base = spikeWatchBaseC, now - start <= 60_000, coolant - base >= 12, speed >= 5 {
                    cues.append(CareCue(id: "thermostat.closed", text: "Coolant temperature spiked suddenly — thermostat may be stuck closed.", severity: .protective))
                    onEvent?(ProtectionEvent(type: "thermostat", severity: "alarm", t: now, value: coolant, thresholdUsed: 12))
                    spikeWatchStart = nil
                    spikeWatchBaseC = nil
                } else if now - start > 60_000 {
                    spikeWatchStart = nil
                    spikeWatchBaseC = nil
                }
            }
        }

        lastCoolant = coolant
        return cues
    }

    public func resetTrip() {
        warmupStart = nil
        warmupWork = 0
        lastSampleAt = nil
        warmupDone = false
        consecutiveSlow = 0
        highwayCoolSince = nil
        lastCoolant = nil
        spikeWatchStart = nil
        spikeWatchBaseC = nil
        movingMs = 0
        movingDistanceKm = 0
        slowWarmupAnnounced = false
    }
}
