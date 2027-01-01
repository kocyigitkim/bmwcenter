import XCTest
@testable import DiagCore

final class ProfileResolverTests: XCTestCase {
    private let pack = VehicleProfilePack.bundled

    func testResolution() {
        let chosen = pack.models[3]
        let byId = ProfileResolver.resolve(.init(profileId: chosen.id, make: "Toyota", model: "Corolla", fuel: .gasoline, isTurbo: false))
        XCTAssertEqual(byId.id, chosen.id)
        XCTAssertEqual(byId.thermostatOpenC.value, chosen.tstat)

        let entry = pack.models.first { $0.make != "Universal" }!
        let byModel = ProfileResolver.resolve(.init(make: entry.make, model: entry.model, fuel: entry.fuel ?? .gasoline, isTurbo: true))
        XCTAssertEqual(byModel.make, entry.make)
        XCTAssertEqual(byModel.thermostatOpenC.value, entry.tstat)
        XCTAssertEqual(byModel.thermostatOpenC.source, "service")

        let brand = pack.brands[0]
        let byBrand = ProfileResolver.resolve(.init(make: brand.make, model: "Some Model That Does Not Exist", fuel: .gasoline, isTurbo: false))
        XCTAssertEqual(byBrand.make, brand.make)
        XCTAssertEqual(byBrand.thermostatOpenC.value, brand.tstat)
        XCTAssertEqual(byBrand.thermostatOpenC.source, "brand")

        let none = ProfileResolver.resolve(.init(make: "Nonexistent Motors", model: "Ghost", fuel: .diesel, isTurbo: true))
        XCTAssertEqual(none.overallConfidence, .c)
        XCTAssertEqual(none.thermostatOpenC.source, "archetype")
        XCTAssertEqual(none.archetype, .dieselDPF)

        XCTAssertEqual(ProfileResolver.resolve(.init(make: "vw", model: "Golf", fuel: .gasoline, isTurbo: true)).make.lowercased(), "volkswagen")
        XCTAssertEqual(ProfileResolver.resolve(.init(fuel: .gasoline, isTurbo: false, obdHints: .init(sawZeroRpmWhileMoving: true))).archetype, .hybridFHEV)
    }

    func testThermalEnvelope() {
        let cool = ProfileResolver.resolve(.init(fuel: .diesel, isTurbo: true))
        let hot = ProfileResolver.resolve(.init(fuel: .gasoline, isTurbo: true))
        XCTAssertEqual(cool.coolantNormalTopC, 95)
        XCTAssertEqual(hot.coolantNormalTopC, 103)
        XCTAssertLessThan(cool.coolantAlarmC, hot.coolantAlarmC)
        XCTAssertEqual(cool.warmupTargetC, 79)

        let euro = ProfileResolver.resolve(.init(make: "Nonexistent Motors", fuel: .gasoline, isTurbo: true, obdHints: .init(boostOverBaroKpa: 50)))
        XCTAssertFalse(euro.mapControlledThermostat.value)
        let mapped = pack.models.first(where: \.mapControlled)!
        XCTAssertEqual(ProfileResolver.resolve(.init(profileId: mapped.id, fuel: .gasoline, isTurbo: true)).coolantNormalTopC, 108)

        for entry in pack.models {
            let p = ProfileResolver.resolve(.init(profileId: entry.id, fuel: entry.fuel ?? .gasoline, isTurbo: true))
            XCTAssertLessThanOrEqual(p.coolantCriticalC, p.boilingCeilingC)
            XCTAssertLessThan(p.coolantAlarmC, p.coolantCriticalC)
        }
    }
}

final class MetricHistoryTests: XCTestCase {
    func testRingBuffer() {
        var b = MetricRingBuffer(capacity: 3, minIntervalMs: 0)
        for i in 1...5 { b.record(Double(i) * 1000, Double(i)) }
        XCTAssertEqual(b.size, 3)
        XCTAssertEqual(b.samples.map(\.value), [3, 4, 5])
        b.clear()
        XCTAssertEqual(b.size, 0)
        b.record(3000, 3)
        XCTAssertEqual(b.samples, [MetricSample(t: 3000, value: 3)])

        var wrap = MetricRingBuffer(capacity: 4, minIntervalMs: 0)
        for i in 0..<1000 { wrap.record(Double(i), Double(i)) }
        XCTAssertEqual(wrap.samples.map(\.t), [996, 997, 998, 999])

        var slow = MetricRingBuffer(capacity: 10, minIntervalMs: 1000)
        XCTAssertTrue(slow.record(0, 1))
        XCTAssertFalse(slow.record(400, 2))
        XCTAssertFalse(slow.record(900, 3))
        XCTAssertTrue(slow.record(1000, 4))
        XCTAssertEqual(slow.samples.map(\.value), [1, 4])

        var strict = MetricRingBuffer(capacity: 10, minIntervalMs: 0)
        strict.record(5000, 1)
        XCTAssertFalse(strict.record(4000, 2))
        XCTAssertFalse(strict.record(6000, .nan))
        XCTAssertFalse(strict.record(7000, .infinity))
        XCTAssertEqual(strict.size, 1)
    }

    func testHistory() {
        var h = MetricHistory(capacity: 10, minIntervalMs: 0)
        h.record([.rpm: 800, .coolantC: 20, .oilTempC: 90], t: 1000)
        h.record([.coolantC: 60, .rpm: 900], t: 2000)
        h.record([.coolantC: 100], t: 3000)
        XCTAssertEqual(Set(h.recorded), [.rpm, .coolantC, .oilTempC])
        XCTAssertNil(h.series(.boostActualKpa))
        XCTAssertEqual(h.series(.oilTempC)?.samples.count, 1)
        XCTAssertEqual(h.series(.rpm)?.samples.count, 2)
        let s = h.series(.coolantC)!
        XCTAssertEqual([s.min, s.max, s.avg, s.first, s.last], [20, 100, 60, 20, 100])
        h.clear()
        XCTAssertTrue(h.recorded.isEmpty)
        XCTAssertNil(h.series(.rpm))
    }

    func testAxisDownsampleSummarize() {
        let (lo, hi) = MetricHistory.axisBounds(20, 100)
        XCTAssertLessThan(lo, 20)
        XCTAssertGreaterThan(hi, 100)
        let flat = MetricHistory.axisBounds(14.2, 14.2)
        XCTAssertLessThan(flat.0, 14.2)
        XCTAssertGreaterThan(flat.1, 14.2)
        XCTAssertTrue(MetricHistory.axisBounds(.infinity, -.infinity) == (0, 1))

        let short = [MetricSample(t: 1, value: 1), MetricSample(t: 2, value: 2)]
        XCTAssertEqual(MetricHistory.downsample(short, maxPoints: 10), short)
        let ramp = (0..<100).map { MetricSample(t: Double($0), value: Double($0)) }
        let reduced = MetricHistory.downsample(ramp, maxPoints: 10)
        XCTAssertEqual(reduced.count, 10)
        XCTAssertEqual(reduced[0].value, 4.5, accuracy: 1e-5)
        XCTAssertEqual(reduced[9].value, 94.5, accuracy: 1e-5)
        let spike = (0..<100).map { MetricSample(t: Double($0), value: $0 == 50 ? 200 : 0) }
        XCTAssertGreaterThan(MetricHistory.downsample(spike, maxPoints: 10).map(\.value).max()!, 0)
        let wave = (0..<500).map { MetricSample(t: Double($0) * 1000, value: sin(Double($0))) }
        let w = MetricHistory.downsample(wave, maxPoints: 60)
        XCTAssertTrue(zip(w, w.dropFirst()).allSatisfy { $0.t < $1.t })

        let empty = MetricHistory.summarize(.rpm, [])
        XCTAssertEqual([empty.avg, empty.first, empty.last], [0, 0, 0])
    }

    func testMode22CSV() {
        let csv = CSVExporter.mode22([Mode22CsvRow(ts: 0, did: 0x4402, value: 90.25, raw: "00B8")]) { _ in ("Oil temperature", "°C") }
        XCTAssertEqual(csv, "ts,did,name,value,unit,raw\n1970-01-01T00:00:00.000Z,4402,\"Oil temperature\",90.25,\"°C\",00B8")
    }
}
