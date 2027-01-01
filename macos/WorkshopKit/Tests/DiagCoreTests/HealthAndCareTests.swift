import XCTest
@testable import DiagCore

private let now = 1_700_000_000_000.0

final class HealthScoreTests: XCTestCase {
    private func compute(dtcs: [HealthInput.Code] = [], events: [HealthInput.Event] = [], cranks: [HealthInput.Crank] = [],
                         readiness: HealthInput.Monitors? = nil, scanned: Bool = false) -> HealthReport {
        HealthScore.compute(HealthInput(now: now, dtcs: dtcs, protectionEvents: events, cranks: cranks, readiness: readiness, hasScanned: scanned))
    }

    func testCategoryForCode() {
        let expected: [String: HealthCategory] = ["P0171": .fuelSystem, "P0301": .engine, "P0420": .emissions, "P0700": .transmission,
                                                  "P0128": .cooling, "P0217": .cooling, "P0480": .cooling, "U0100": .battery, "B1234": .battery]
        for (code, c) in expected { XCTAssertEqual(HealthScore.category(forCode: code), c, code) }
    }

    func testScores() {
        let empty = compute()
        XCTAssertEqual(empty.overallGrade, .unknown)
        XCTAssertNil(empty.overallScore)
        XCTAssertEqual(empty.unknownCount, empty.categories.count)
        XCTAssertTrue(empty.categories.allSatisfy { $0.score == nil })

        let clean = compute(scanned: true)
        XCTAssertEqual(clean.overallScore, 100)
        XCTAssertEqual(clean.overallGrade, .good)
        XCTAssertEqual(clean.unknownCount, 0)

        let permanent = compute(dtcs: [.init(code: "P0420", status: .permanent)], scanned: true)
        let pending = compute(dtcs: [.init(code: "P0420", status: .pending)], scanned: true)
        XCTAssertLessThan(permanent.category(.emissions).score!, pending.category(.emissions).score!)

        let misfire = compute(dtcs: [.init(code: "P0301", status: .stored)], scanned: true)
        XCTAssertNotEqual(misfire.category(.engine).grade, .good)
        XCTAssertEqual(misfire.category(.cooling).score, 100)

        let many = (0..<10).map { HealthInput.Code(code: "P030\($0)", status: .permanent) }
        XCTAssertEqual(compute(dtcs: many, scanned: true).category(.engine).score, 0)
    }

    func testEvents() {
        let old = compute(events: [.init(type: "overheat", severity: "alarm", t: now - 200 * 24 * 3600_000)], scanned: true)
        XCTAssertEqual(old.category(.cooling).score, 100)
        func cooling(_ n: Int) -> Int {
            compute(events: (0..<n).map { .init(type: "overheat", severity: "alarm", t: now - Double($0) * 1000) }, scanned: true).category(.cooling).score!
        }
        XCTAssertLessThan(cooling(3), cooling(1))
        XCTAssertEqual(cooling(20), cooling(10))
        XCTAssertGreaterThan(cooling(20), 0)
        for type in HealthScore.protectionEventTypes {
            let affected = compute(events: [.init(type: type, severity: "warn", t: now)], scanned: true).categories.filter { !$0.evidence.isEmpty }
            XCTAssertEqual(affected.first?.evidence.first?.key, "health.evidence.event.\(type)")
        }
        let low = compute(events: [.init(type: "lowVoltage", severity: "warn", t: now)], scanned: true)
        XCTAssertLessThan(low.category(.battery).score!, 100)
        XCTAssertEqual(low.category(.engine).score, 100)
    }

    func testBatteryAndEmissions() {
        func battery(_ v: Double) -> Int { compute(cranks: [.init(date: now, minVoltage: v)]).category(.battery).score! }
        XCTAssertLessThan(battery(8.6), battery(9.3))
        XCTAssertLessThan(battery(9.3), 100)
        XCTAssertEqual(battery(10.8), 100)
        let cranks = (0..<6).map { HealthInput.Crank(date: now - Double($0) * 86_400_000, minVoltage: 10.5) }
        XCTAssertEqual(compute(cranks: cranks).category(.battery).confidence, .high)
        XCTAssertEqual(compute().category(.emissions).confidence, .low)
        XCTAssertEqual(compute(readiness: .init(incompleteCount: 0, supportedCount: 8, milOn: false), scanned: true).category(.emissions).confidence, .high)
        let bad = compute(readiness: .init(incompleteCount: 3, supportedCount: 8, milOn: true), scanned: true).category(.emissions)
        XCTAssertLessThan(bad.score!, 60)
        XCTAssertTrue(Set(bad.evidence.map(\.key)).isSuperset(of: ["health.evidence.milOn", "health.evidence.monitorsIncomplete"]))
        let only = compute(cranks: [.init(date: now, minVoltage: 8.5)])
        XCTAssertGreaterThan(only.unknownCount, 0)
        XCTAssertEqual(only.overallScore, only.category(.battery).score)
    }
}

private let dieselProfile = ProfileResolver.resolve(.init(fuel: .diesel, isTurbo: true))
private let euroTurboProfile = ProfileResolver.resolve(.init(fuel: .gasoline, isTurbo: true, obdHints: .init(boostOverBaroKpa: 50)))

private func context(_ profile: VehicleDiagnosticProfile, _ t: Double) -> CareContext {
    CareContext(now: t, vehicle: profile, ambientC: 20)
}

private func driving(_ coolant: Double, speed: Double = 60) -> VehicleSnapshot {
    VehicleSnapshot([.rpm: 1500, .speedKmh: speed, .engineLoadPct: 40, .coolantC: coolant])
}

final class ThermalWatchdogTests: XCTestCase {
    private func run(_ watchdog: OverheatWatchdog, _ p: VehicleDiagnosticProfile, _ coolant: Int, _ start: Double) -> [String] {
        var cues: [String] = []
        var t = start
        for c in Array(60...coolant) + Array(repeating: coolant, count: 4) {
            t += 30_000
            cues += watchdog.evaluate(driving(Double(c)), context(p, t)).map(\.id)
        }
        return cues
    }

    func testOverheatThresholds() {
        XCTAssertLessThan(dieselProfile.coolantAlarmC, 108)
        XCTAssertGreaterThan(euroTurboProfile.coolantAlarmC, 108)
        XCTAssertTrue(run(OverheatWatchdog(), dieselProfile, 108, 1_000_000).contains("overheat.alarm"))
        let turbo = run(OverheatWatchdog(), euroTurboProfile, 108, 5_000_000)
        XCTAssertFalse(turbo.contains("overheat.alarm"))
        XCTAssertFalse(turbo.contains("overheat.critical"))
        for (p, c) in [(dieselProfile, 92), (euroTurboProfile, 105)] {
            let cues = run(OverheatWatchdog(), p, c, 10_000_000)
            XCTAssertFalse(cues.contains("overheat.alarm"))
            XCTAssertFalse(cues.contains("overheat.unstable"))
        }
    }

    func testHuntingThermostat() {
        let watchdog = OverheatWatchdog()
        var cues: [String] = []
        var t = 60_000_000.0
        for c in 60...95 {
            t += 30_000
            cues += watchdog.evaluate(driving(Double(c)), context(dieselProfile, t)).map(\.id)
        }
        for _ in 0..<3 {
            for c in Array(stride(from: 95, through: 80, by: -1)) + Array(80...95) {
                t += 5000
                cues += watchdog.evaluate(driving(Double(c)), context(dieselProfile, t)).map(\.id)
            }
        }
        XCTAssertTrue(cues.contains("overheat.unstable"))
    }

    func testSlowWarmup() {
        func drive(_ p: VehicleDiagnosticProfile, _ coolant: Double, _ minutes: Int) -> [String] {
            let watch = ThermostatWatch()
            return (1...(minutes * 30)).flatMap { i in
                watch.evaluate(driving(coolant, speed: 90), context(p, 50_000_000 + Double(i) * 2000)).map(\.id)
            }
        }
        XCTAssertTrue(drive(dieselProfile, 60, 15).contains("thermostat.slowWarmup"))
        XCTAssertFalse(drive(dieselProfile, 85, 15).contains("thermostat.slowWarmup"))
        XCTAssertFalse(drive(euroTurboProfile, 85, 15).contains("thermostat.slowWarmup"))
        XCTAssertFalse(drive(dieselProfile, 60, 3).contains("thermostat.slowWarmup"))
        XCTAssertEqual(drive(dieselProfile, 60, 25).filter { $0 == "thermostat.slowWarmup" }.count, 1)
    }
}

final class FuelTrimMonitorTests: XCTestCase {
    private var monitor = FuelTrimMonitor()
    private var tripCounter = 0

    private func snapshot(_ over: [MetricKey: Double]) -> VehicleSnapshot {
        let base: [MetricKey: Double] = [.coolantC: 92, .fuelLevelPct: 70, .ltftBank1: 0, .stftBank1: 0, .engineLoadPct: 40, .speedKmh: 60, .rpm: 2000]
        return VehicleSnapshot(timestamp: now, base.merging(over) { $1 })
    }
    private func drive(_ ltft: Double, _ over: [MetricKey: Double] = [:]) {
        for i in 0..<10 {
            monitor.evaluate(snapshot(over.merging([.ltftBank1: ltft]) { $1 }), CareContext(now: now + Double(i) * 1000))
        }
    }
    private func end(_ durationS: Double = 900) -> [CareCue] {
        tripCounter += 1
        return monitor.onTripEnded(id: "trip-\(tripCounter)", durationS: durationS)
    }
    private let idle: [MetricKey: Double] = [.speedKmh: 0, .engineLoadPct: 10]

    private func threeTrips(_ ltft: Double, _ over: [MetricKey: Double] = [:]) -> [[CareCue]] {
        monitor = FuelTrimMonitor()
        return (0..<3).map { _ in
            monitor.resetTrip()
            drive(ltft, over)
            return end()
        }
    }

    func testIgnoredReadings() {
        var noTrim = snapshot([:])
        noTrim.ltftBank1 = nil
        XCTAssertTrue(monitor.evaluate(noTrim, CareContext(now: now)).isEmpty)
        let cases: [[MetricKey: Double]] = [[.coolantC: 60], [.fuelLevelPct: 10], [.engineLoadPct: 2, .rpm: 2500]]
        for over in cases {
            drive(30, over)
            XCTAssertTrue(end().isEmpty)
        }
        drive(30, idle)
        XCTAssertTrue(end(30).isEmpty)
    }

    func testDriftPatterns() {
        XCTAssertTrue(threeTrips(5).allSatisfy(\.isEmpty))
        monitor = FuelTrimMonitor()
        drive(30, idle)
        XCTAssertTrue(end().isEmpty)

        let lean = threeTrips(30, idle)
        XCTAssertTrue(lean[0].isEmpty && lean[1].isEmpty)
        XCTAssertEqual(lean[2].map(\.id), ["trim.drift"])
        XCTAssertEqual(lean[2].first?.severity, .coach)
        // The very next trip with the same drift must not say it again.
        monitor.resetTrip()
        drive(30, idle)
        XCTAssertTrue(end().isEmpty)

        monitor = FuelTrimMonitor()
        let rich = (0..<3).map { _ -> [CareCue] in
            monitor.resetTrip()
            drive(-30, idle)
            drive(-30)
            return end()
        }
        XCTAssertEqual(rich[2].map(\.id), ["trim.drift"])
        XCTAssertTrue(threeTrips(-30).allSatisfy(\.isEmpty))

        monitor = FuelTrimMonitor()
        drive(30, idle)
        monitor.resetTrip()
        XCTAssertTrue(end().isEmpty)

        XCTAssertEqual(threeTrips(12, idle.merging([.stftBank1: 12]) { $1 })[2].map(\.id), ["trim.drift"])
    }
}

final class BatteryGuardianTests: XCTestCase {
    private func snap(_ rpm: Double, _ volts: Double?) -> VehicleSnapshot {
        var s = VehicleSnapshot(timestamp: now, [.rpm: rpm])
        s.voltage = volts
        return s
    }
    private func ctx(_ offset: Double = 0, ambient: Double = 20) -> CareContext { CareContext(now: now + offset, ambientC: ambient) }

    private func crankAfterResting(_ volts: Double) -> [CareCue] {
        let g = BatteryGuardian()
        for i in 0..<6 { g.evaluate(snap(0, volts), ctx(Double(i) * 100)) }
        return g.evaluate(snap(900, 13.8), ctx(1000))
    }

    func testCranking() {
        XCTAssertTrue(crankAfterResting(12.7).isEmpty)
        XCTAssertEqual(crankAfterResting(12.35).first { $0.id == "battery.warn" }?.severity, .coach)
        let deep = crankAfterResting(12.0)
        XCTAssertEqual(deep.first { $0.id == "battery.deep" }?.severity, .protective)
        XCTAssertFalse(deep.contains { $0.id == "battery.warn" })

        let g = BatteryGuardian()
        g.evaluate(snap(0, 12.0), ctx())
        XCTAssertFalse(g.evaluate(snap(900, 13.8), ctx(1000)).isEmpty)
        XCTAssertFalse(g.evaluate(snap(900, 13.8), ctx(2000)).contains { $0.id == "battery.deep" })

        let noVolts = BatteryGuardian()
        noVolts.evaluate(snap(0, nil), ctx())
        noVolts.evaluate(snap(900, nil), ctx(1000))
    }

    func testCrankRecordedWhenPreviousSampleIsMidCrank() {
        var records: [CrankRecord] = []
        let g = BatteryGuardian(onCrank: { records.append($0) })
        for (rpm, v, at) in [(0.0, 12.6, 0.0), (0, 12.6, 1000), (120, 9.8, 2000), (900, 13.9, 3000)] {
            g.evaluate(snap(rpm, v), ctx(at))
        }
        XCTAssertEqual(records.count, 1)
        XCTAssertEqual(records[0].minVoltage, 9.8, accuracy: 0.005)
    }

    func testCharging() {
        func hold(_ volts: Double, _ ms: Double, rpm: Double = 2000, ambient: Double = 20) -> [CareCue] {
            let g = BatteryGuardian()
            g.evaluate(snap(rpm, volts), ctx(ambient: ambient))
            return g.evaluate(snap(rpm, volts), ctx(ms, ambient: ambient))
        }
        XCTAssertTrue(hold(14.1, 120_000).isEmpty)
        XCTAssertTrue(hold(12.8, 90_000).contains { $0.id == "battery.chargingLow" })
        XCTAssertTrue(hold(12.8, 20_000).isEmpty)
        XCTAssertTrue(hold(12.8, 90_000, rpm: 700).isEmpty)
        XCTAssertTrue(hold(15.6, 90_000).contains { $0.id == "battery.overcharge" })
        XCTAssertTrue(hold(15.2, 90_000, ambient: -10).isEmpty)
        XCTAssertTrue(hold(15.2, 90_000, ambient: 30).contains { $0.id == "battery.overcharge" })

        let g = BatteryGuardian()
        g.evaluate(snap(2000, 12.8), ctx())
        XCTAssertTrue(g.evaluate(snap(2000, 12.8), ctx(90_000)).contains { $0.id == "battery.chargingLow" })
        XCTAssertFalse(g.evaluate(snap(2000, 12.8), ctx(120_000)).contains { $0.id == "battery.chargingLow" })

        let reset = BatteryGuardian()
        reset.evaluate(snap(2000, 12.8), ctx())
        reset.resetTrip()
        XCTAssertTrue(reset.evaluate(snap(2000, 12.8), ctx(90_000)).isEmpty)
    }
}
