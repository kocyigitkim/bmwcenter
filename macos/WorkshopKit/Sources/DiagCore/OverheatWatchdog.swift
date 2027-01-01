/// Coolant overheat watchdog; thresholds come from the vehicle profile.
public final class OverheatWatchdog {
    private typealias Sample = (t: Double, c: Double)
    private static let hotRestartSoakMs = 20.0 * 60 * 1000
    private static let confirmMs = 3000.0
    private static let maxDeltaCPerS = 3.0

    private enum Level { case watch, alarm, critical }

    public var onEvent: ((ProtectionEvent) -> Void)?
    private var history: [Sample] = []
    private var lastLevel: Level?
    private var fanAnnounced = false
    private var unstableAnnounced = false
    private var wasEngineRunning = false
    private var engineStartedAt: Double?
    private var engineStoppedAt: Double?
    private var lastAccepted: Sample?
    private var criticalStreakStart: Double?
    private var alarmStreakStart: Double?

    public init(onEvent: ((ProtectionEvent) -> Void)? = nil) { self.onEvent = onEvent }

    public func evaluate(_ snapshot: VehicleSnapshot, _ context: CareContext) -> [CareCue] {
        guard let coolant = snapshot.coolantC else { return [] }
        let now = context.now
        let running = snapshot.isEngineRunning
        if running && !wasEngineRunning { engineStartedAt = now }
        else if !running && wasEngineRunning { engineStoppedAt = now }
        wasEngineRunning = running

        if !running {
            criticalStreakStart = nil
            alarmStreakStart = nil
            return []
        }
        if let last = lastAccepted {
            let dt = (now - last.t) / 1000
            if dt > 0 && abs(coolant - last.c) / dt > Self.maxDeltaCPerS { return [] }
        }
        lastAccepted = (now, coolant)

        let offset = context.sensitivityOffsetC
        let profile = context.vehicle
        let thermostatOpenC = profile.warmupTargetC + 3
        let watchC = profile.coolantWatchC + offset
        let alarmC = profile.coolantAlarmC + offset
        let criticalC = profile.coolantCriticalC + offset
        let fanTemp = profile.effectiveFanOnC

        let sinceStart = engineStartedAt.map { now - $0 } ?? .infinity
        let wasHotRestart = engineStoppedAt.map { now - $0 < Self.hotRestartSoakMs } ?? false
        let startupGraceMs: Double = wasHotRestart ? 90_000 : 45_000
        let inStartupGrace = sinceStart < startupGraceMs || coolant < thermostatOpenC
        let speed = snapshot.speedKmh ?? 0

        history.append((now, coolant))
        history.removeAll { now - $0.t > 600_000 }

        var cues: [CareCue] = []
        let isWarmedUp = coolant >= thermostatOpenC

        if !inStartupGrace, coolant >= thermostatOpenC + 5, let first = history.first(where: { now - $0.t <= 30_000 }), coolant - first.c >= 8 {
            cues.append(alarmCue)
            log("alarm", coolant, alarmC)
            lastLevel = .alarm
            return cues
        }

        if speed < 5, isWarmedUp, coolant >= fanTemp, let first = history.first(where: { now - $0.t <= 90_000 }), coolant - first.c >= 5, !fanAnnounced {
            fanAnnounced = true
            cues.append(CareCue(id: "overheat.fan", text: "Cooling fan may not be engaging — keep an eye on temperature at idle.", severity: .protective))
        }

        if speed > 40, !unstableAnnounced, oscillationCount(history, amplitude: 8) >= 3 {
            unstableAnnounced = true
            cues.append(CareCue(id: "overheat.unstable", text: "Coolant temperature is oscillating — possible thermostat issue.", severity: .protective))
        }

        if inStartupGrace {
            criticalStreakStart = nil
            alarmStreakStart = nil
        } else if coolant >= criticalC {
            alarmStreakStart = nil
            let start = criticalStreakStart ?? now
            criticalStreakStart = start
            if now - start >= Self.confirmMs {
                if lastLevel != .critical {
                    cues.append(CareCue(id: "overheat.critical", text: "Engine overheating — pull over and let it cool.", severity: .critical))
                    log("critical", coolant, criticalC)
                }
                lastLevel = .critical
            }
        } else if coolant >= alarmC {
            criticalStreakStart = nil
            let start = alarmStreakStart ?? now
            alarmStreakStart = start
            if now - start >= Self.confirmMs {
                if lastLevel != .alarm && lastLevel != .critical {
                    cues.append(alarmCue)
                    log("alarm", coolant, alarmC)
                }
                lastLevel = .alarm
            }
        } else {
            criticalStreakStart = nil
            alarmStreakStart = nil
            lastLevel = coolant >= watchC ? .watch : nil
        }
        return cues
    }

    public func resetTrip() {
        fanAnnounced = false
        unstableAnnounced = false
        lastLevel = nil
        wasEngineRunning = false
        engineStartedAt = nil
        lastAccepted = nil
        criticalStreakStart = nil
        alarmStreakStart = nil
    }

    private var alarmCue: CareCue {
        CareCue(id: "overheat.alarm", text: "Coolant temperature is high — ease off and watch the gauge.", severity: .protective)
    }

    private func log(_ severity: String, _ value: Double, _ threshold: Double) {
        onEvent?(ProtectionEvent(type: "overheat", severity: severity, t: nowMs(), value: value, thresholdUsed: threshold))
    }

    /// Counts genuine direction reversals of at least `amplitude`.
    private func oscillationCount(_ samples: [Sample], amplitude: Double) -> Int {
        guard samples.count >= 4 else { return 0 }
        let vals = samples.map(\.c)
        guard vals.max()! - vals.min()! >= amplitude else { return 0 }
        var reversals = 0
        var dir = 0
        var high = vals[0]
        var low = vals[0]
        for v in vals {
            high = max(high, v)
            low = min(low, v)
            if dir >= 0 && high - v >= amplitude {
                if dir > 0 { reversals += 1 }
                dir = -1
                low = v
                high = v
            } else if dir <= 0 && v - low >= amplitude {
                if dir < 0 { reversals += 1 }
                dir = 1
                high = v
                low = v
            }
        }
        return reversals
    }
}
