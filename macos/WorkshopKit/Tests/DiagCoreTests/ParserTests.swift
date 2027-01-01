import XCTest
@testable import DiagCore

final class OBDFrameParserTests: XCTestCase {
    private typealias P = OBDFrameParser

    func testParse() {
        XCTAssertEqual(P.parse("41 0C 1A F8\r>", expectedPID: 0x0c, byteCount: 2), .value([0x1a, 0xf8]))
        XCTAssertEqual(P.parse("NO DATA\r>", expectedPID: 0x0c, byteCount: 2), .noData)
        XCTAssertEqual(P.parse("UNABLE TO CONNECT\r>", expectedPID: 0x05, byteCount: 1), .disconnected)
        XCTAssertEqual(P.parse("CAN ERROR\r>", expectedPID: 0x05, byteCount: 1), .retry)
        XCTAssertEqual(P.parse("BUFFER FULL\r>", expectedPID: 0x05, byteCount: 1), .retry)
        XCTAssertEqual(P.parse("010C\r41 0C 1A F8\r>", expectedPID: 0x0c, byteCount: 2, sentCommand: "010C"), .value([0x1a, 0xf8]))
        XCTAssertEqual(P.parse("7E8 03 41 0D 32\r>", expectedPID: 0x0d, byteCount: 1), .value([0x32]))
    }

    func testExtractDataBytes() {
        XCTAssertEqual(P.extractDataBytes("41 0D 32", expectedPID: 0x0d, byteCount: 1), [0x32])
        XCTAssertNil(P.extractDataBytes("41 0D", expectedPID: 0x0d, byteCount: 1))
        XCTAssertEqual(P.extractDataBytes("410D32", expectedPID: 0x0d, byteCount: 1), [0x32])
    }

    func testParseDTCResponse() {
        let one = P.parseDTCResponse("43 01 71\r>")
        XCTAssertEqual(one.map(\.code), ["P0171"])
        XCTAssertEqual(one.first?.status, .stored)
        XCTAssertEqual(P.parseDTCResponse("43 01 71 00 00\r>").map(\.code), ["P0171"])
        XCTAssertTrue(P.parseDTCResponse("NO DATA\r>").isEmpty)
        XCTAssertTrue("PCBU".contains(P.parseDTCResponse("43 41 00\r>")[0].code.first!))
    }

    func testVINAndOilTemp() {
        let vin = "WBA3A5C50DF123456"
        let hex = "490201" + vin.utf8.map { String(format: "%02X", $0) }.joined()
        XCTAssertEqual(P.parseVIN(hex), vin)
        XCTAssertNil(P.parseVIN("NO DATA"))
        XCTAssertEqual(P.bmwOilTempC([100])!, 60, accuracy: 1e-5)
        XCTAssertNil(P.bmwOilTempC([0]))
    }
}

final class DTCReplyTests: XCTestCase {
    private func codes(_ r: DTCReadResult) -> [String] {
        switch r {
        case .ok(let c, _): c.map(\.code)
        case .failed(let reason): ["failed:\(reason.rawValue)"]
        }
    }
    private func stored(_ raw: String, _ bus: OBDBusKind? = nil) -> [String] {
        codes(OBDFrameParser.parseDTCReply(raw, service: .stored, bus: bus))
    }

    func testPhantomCodes() {
        for text in ["SEARCHING...", "BUS INIT: OK", "CAN ERROR", "STOPPED", "BUFFER FULL", "UNABLE TO CONNECT", "?"] {
            guard case .failed = OBDFrameParser.parseDTCReply("\(text)\r>", service: .stored) else { return XCTFail(text) }
        }
        XCTAssertEqual(stored("SEARCHING...\rBUS INIT: OK\r43 01 01 33 00 00 00\r>", .can), ["P0133"])
        XCTAssertEqual(stored("43 00\r43 00\r>"), [])
        XCTAssertEqual(stored("7E8 02 43 00\r7E9 02 43 00\r>"), [])
        let lines = "43 00 00 00 00 00 00\r43 00 00 00 00 00 00\r>"
        XCTAssertEqual(stored(lines, .nonCan), [])
        XCTAssertEqual(stored(lines), [])
        XCTAssertEqual(OBDFrameParser.parseDTCReply("7F 03 12\r>", service: .stored), .failed(.negative))
        XCTAssertEqual(stored("7E8 03 7F 03 12\r>"), ["failed:negative"])
        XCTAssertEqual(OBDFrameParser.parseDTCReply("7F 0A 11\r>", service: .permanent), .ok(codes: [], ecus: 0))
        XCTAssertEqual(OBDFrameParser.parseDTCReply("NO DATA\r>", service: .pending), .ok(codes: [], ecus: 0))
        XCTAssertEqual(OBDFrameParser.parseDTCReply("NO DATA\r>", service: .stored), .failed(.noData))
        XCTAssertEqual(codes(OBDFrameParser.parseDTCReply("47 01 01 43 00 00 00\r>", service: .pending, bus: .can)), ["P0143"])
        XCTAssertEqual(OBDFrameParser.parseDTCReply("43 01 01 33\r>", service: .pending), .failed(.unparseable))
        XCTAssertEqual(stored("43 01 01 33 AA AA AA\r>", .can), ["P0133"])
        XCTAssertEqual(stored("43 00 AA AA AA AA AA\r>", .can), [])
        XCTAssertEqual(stored("43 00 55 55 55 55 55\r>"), [])
        XCTAssertEqual(OBDFrameParser.parseDTCReply("03\r43 00\r>", service: .stored, sentCommand: "03"), .ok(codes: [], ecus: 1))
    }

    func testRealCodes() {
        let four = ["P0133", "P0134", "P0135", "P0136"]
        XCTAssertEqual(stored("43 02 01 33 03 01 00\r>", .can), ["P0133", "P0301"])
        XCTAssertEqual(stored("43 01 01 33 03 01 00\r>", .can), ["P0133"])
        XCTAssertEqual(stored("43 03 01 33\r>", .can), ["failed:unparseable"])
        XCTAssertEqual(stored("43 01 33 03 01 00 00\r>", .nonCan), ["P0133", "P0301"])
        XCTAssertEqual(stored("43 01 71 00 00 00 00\r>"), ["P0171"])
        XCTAssertEqual(stored("43 01 33 03 01 04 20\r43 01 71 00 00 00 00\r>", .nonCan), ["P0133", "P0301", "P0420", "P0171"])
        XCTAssertEqual(stored("43 01 01 33 00 00 00\r>"), ["P0133"])
        XCTAssertEqual(stored("43 01 71 03 00 00 00\r>"), ["P0171", "P0300"])
        XCTAssertEqual(stored("43 04 01 33 41 23 81 23 C1 23\r>", .can), ["P0133", "C0123", "B0123", "U0123"])
        XCTAssertEqual(stored("7E8 06 43 01 01 33 00 00\r>"), ["P0133"])
        XCTAssertEqual(stored("18DAF110 06 43 01 01 33 00 00\r>"), ["P0133"])
        XCTAssertEqual(stored("7E806430101330000\r>"), ["P0133"])
        XCTAssertEqual(stored("48 6B 10 43 01 33 00 00 00 00 CC\r>", .nonCan), ["P0133"])
        XCTAssertEqual(stored("00A\r0: 43 04 01 33\r1: 01 34 01 35 01 36 00\r>"), four)
        XCTAssertEqual(stored("008\r0: 43 03 01 33\r1: 01 34 01 35 AA AA AA\r>"), ["P0133", "P0134", "P0135"])
        XCTAssertEqual(stored("00A\r0: 43 04 01 33\r>"), ["failed:unparseable"])
        XCTAssertEqual(stored("7E8 10 0A 43 04 01 33 01\r7E8 21 34 01 35 01 36 00\r>"), four)
        XCTAssertEqual(stored("7E8 06 43 02 01 33 03 01\r7E9 04 43 01 01 33\r>"), ["P0133", "P0301"])
        XCTAssertEqual(stored("43 01 01 33 00 00 00\r43 01 C1 00 00 00 00\r>", .can), ["P0133", "U0100"])
        XCTAssertEqual(stored("7E8 04 43 01 01 33\r7E9 03 7F 03 12\r>"), ["P0133"])
        guard case .ok(let c, _) = OBDFrameParser.parseDTCReply("47 01 01 33 00 00 00\r>", service: .pending, bus: .can) else { return XCTFail() }
        XCTAssertEqual(c.first?.status, .pending)
    }
}

final class ReadinessTests: XCTestCase {
    private func parse(_ b: [Int]) -> ReadinessStatus { Readiness.parse(b)! }

    func testParse() {
        XCTAssertNil(Readiness.parse([0x00, 0x07]))
        XCTAssertTrue(parse([0x83, 0x07, 0, 0]).milOn)
        XCTAssertEqual(parse([0x83, 0x07, 0, 0]).dtcCount, 3)
        let clean = parse([0, 0x07, 0, 0])
        XCTAssertFalse(clean.milOn)
        XCTAssertEqual(clean.dtcCount, 0)
        for key in ["misfire", "fuelSystem", "components"] {
            let m = clean.monitors.first { $0.key == key }!
            XCTAssertTrue(m.supported && m.complete)
        }
        XCTAssertTrue(clean.isReady)
        let pending = parse([0, 0x77, 0, 0])
        XCTAssertEqual(pending.incompleteCount, 3)
        XCTAssertFalse(pending.isReady)
    }

    func testMonitorSets() {
        let spark = parse([0, 0x07, 0x21, 0])
        func m(_ s: ReadinessStatus, _ k: String) -> MonitorStatus? { s.monitors.first { $0.key == k } }
        XCTAssertEqual(spark.ignition, .spark)
        XCTAssertTrue(m(spark, "catalyst")!.supported)
        XCTAssertTrue(m(spark, "oxygenSensor")!.supported)
        XCTAssertFalse(m(spark, "evapSystem")!.supported)
        let diesel = parse([0, 0x0f, 0x43, 0])
        XCTAssertEqual(diesel.ignition, .compression)
        for k in ["nmhcCatalyst", "noxScr", "pmFilter"] { XCTAssertTrue(m(diesel, k)!.supported) }
        XCTAssertNil(m(diesel, "catalyst"))
        XCTAssertNil(m(diesel, "reserved"))
        let none = parse([0, 0, 0, 0xff])
        XCTAssertEqual(none.incompleteCount, 0)
        XCTAssertTrue(none.isReady)
    }

    func testVerdict() {
        func v(_ n: Int, mil: Bool = false) -> ReadinessVerdict {
            Readiness.verdict(ReadinessStatus(milOn: mil, dtcCount: 0, ignition: .spark, monitors: [], incompleteCount: n, isReady: n == 0))
        }
        XCTAssertEqual(v(0), .ready)
        XCTAssertEqual(v(1), .almost)
        XCTAssertEqual(v(2), .almost)
        XCTAssertEqual(v(3), .notReady)
        XCTAssertEqual(v(0, mil: true), .notReady)
    }
}

final class FreezeFrameTests: XCTestCase {
    private typealias F = FreezeFrame

    func testCommandAndExtract() {
        XCTAssertEqual(F.command(pid: 0x0c), "020C00")
        XCTAssertEqual(F.command(pid: 0x05, frame: 1), "020501")
        XCTAssertEqual(F.extractBytes("42 0C 00 1A F8", pid: 0x0c, byteCount: 2), [0x1a, 0xf8])
        XCTAssertEqual(F.extractBytes("7E8 06 42 0C 00 1A F8", pid: 0x0c, byteCount: 2), [0x1a, 0xf8])
        XCTAssertEqual(F.extractBytes("SEARCHING...\r420C001AF8\r>", pid: 0x0c, byteCount: 2), [0x1a, 0xf8])
        XCTAssertNil(F.extractBytes("42 05 00 5A", pid: 0x0c, byteCount: 2))
        XCTAssertNil(F.extractBytes("42 0C 01 1A F8", pid: 0x0c, byteCount: 2))
        XCTAssertEqual(F.extractBytes("42 0C 01 1A F8", pid: 0x0c, byteCount: 2, frame: 1), [0x1a, 0xf8])
        XCTAssertNil(F.extractBytes("NO DATA", pid: 0x0c, byteCount: 2))
        XCTAssertNil(F.extractBytes("42 0C 00 1A", pid: 0x0c, byteCount: 2))
    }

    func testDecoding() {
        XCTAssertEqual(F.decodeDTC([0x01, 0x33]), "P0133")
        XCTAssertEqual(F.decodeDTC([0x43, 0x21]), "C0321")
        XCTAssertNil(F.decodeDTC([0, 0]))
        func d(_ pid: Int, _ b: [Int]) -> FreezeFrameValues {
            var out = FreezeFrameValues()
            F.pids.first { $0.pid == pid }!.apply(b, &out)
            return out
        }
        XCTAssertEqual(d(0x0c, [0x1a, 0xf8]).rpm!, 1726, accuracy: 0.5)
        XCTAssertEqual(d(0x0d, [0x50]).speedKmh, 80)
        XCTAssertEqual(d(0x05, [0x5a]).coolantC, 50)
        XCTAssertEqual(d(0x06, [128]).fuelTrimShortPct!, 0, accuracy: 1e-5)
        XCTAssertEqual(d(0x06, [192]).fuelTrimShortPct!, 50, accuracy: 1e-5)
        XCTAssertEqual(d(0x07, [64]).fuelTrimLongPct!, -50, accuracy: 1e-5)
        XCTAssertEqual(d(0x04, [255]).engineLoadPct!, 100, accuracy: 1e-5)
        XCTAssertEqual(d(0x11, [0]).throttlePct, 0)
    }
}

final class DTCCatalogTests: XCTestCase {
    func testCatalog() {
        let upper = DTCCatalog.entry(for: "P0420")
        XCTAssertNotNil(upper)
        XCTAssertEqual(DTCCatalog.entry(for: "p0420"), upper)
        XCTAssertEqual(upper?.code, "P0420")
        XCTAssertNil(DTCCatalog.entry(for: "ZZ9999"))
        XCTAssertNil(DTCCatalog.summary(for: "ZZ9999", language: "en"))
        let en = DTCCatalog.summary(for: "P0420", language: "en")
        XCTAssertFalse(en?.isEmpty ?? true)
        XCTAssertFalse(DTCCatalog.summary(for: "P0420", language: "tr")?.isEmpty ?? true)
        XCTAssertEqual(DTCCatalog.summary(for: "P0420", language: "de"), en)
        let all = DTCCatalog.allEntries(language: "en")
        let bmw = DTCCatalog.bmwEntries(language: "en")
        XCTAssertGreaterThan(all.count, 1000)
        XCTAssertGreaterThan(bmw.count, 0)
        XCTAssertLessThan(bmw.count, all.count)
        XCTAssertTrue(bmw.allSatisfy(\.bmw))
    }
}
