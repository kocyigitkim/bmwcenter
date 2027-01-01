import XCTest
@testable import DiagCore

final class Mode22Tests: XCTestCase {
    private func reply(_ raw: String, _ did: Int) -> Mode22Reply { Mode22.parseReply(raw, did: did) }

    func testParseReply() {
        XCTAssertEqual(reply("62 D3 B0 82\r>", 0xd3b0), .value([0x82]))
        XCTAssertEqual(reply("7E8 04 62 D3 B0 82\r>", 0xd3b0), .value([0x82]))
        XCTAssertEqual(reply("612 F1 04 62 D3 B0 82\r>", 0xd3b0), .value([0x82]))
        XCTAssertEqual(reply("F1 04 62 D3 B0 82\r>", 0xd3b0), .value([0x82]))
        guard case .value = reply("F1 04 62 D3 B0 82 00\r>", 0xd3b0) else { return XCTFail() }
        XCTAssertEqual(reply("006\r0: 62 58 6F 1E AA BB\r>", 0x586f), .value([0x1e, 0xaa, 0xbb]))
        XCTAssertEqual(reply("7F 22 31\r62 44 02 00 B8\r>", 0x4402), .value([0, 0xb8]))
        XCTAssertEqual(reply("62 44 02 00 B8\r7F 22 31\r>", 0x4402), .value([0, 0xb8]))
        XCTAssertEqual(reply("7F 22 31\r7F 22 11\r>", 0x4402), .negative(nrc: 0x31))
        XCTAssertEqual(reply("62 58 6F 1E\r>", 0xd3b0), .error)
        XCTAssertEqual(reply("7F 22 31\r>", 0xd3b0), .negative(nrc: 0x31))
        XCTAssertEqual(reply("612 F1 03 7F 22 31\r>", 0xd3b0), .negative(nrc: 0x31))
        XCTAssertEqual(reply("7F 22 78\r>", 0xd3b0), .pending)
        XCTAssertEqual(reply("NO DATA\r>", 0xd3b0), .noData)
        XCTAssertEqual(reply("?\r>", 0xd3b0), .unsupported)
        XCTAssertEqual(reply("CAN ERROR\r>", 0xd3b0), .error)
    }

    func testCommands() {
        XCTAssertEqual(Mode22.setupCommands(.bmwExt), ["ATSH6F1", "ATCEA12", "ATCRA612", "ATFCSH6F1", "ATFCSD12300000", "ATFCSM1"])
        XCTAssertEqual(Mode22.restoreCommands(.bmwExt), ["ATCEA", "ATAR", "ATFCSM0", "ATSH7DF"])
        XCTAssertEqual(Mode22.setupCommands(.functional), ["ATSH7DF"])
        XCTAssertEqual(Mode22.setupCommands(.physical), ["ATSH7E0"])
        XCTAssertEqual(Mode22.restoreCommands(.physical), ["ATAR", "ATSH7DF"])
        XCTAssertEqual(Mode22.addressingPlan(), [.functional, .physical, .bmwExt])
        XCTAssertEqual(Mode22.addressingPlan(.bmwExt), [.functional, .bmwExt])
        XCTAssertFalse(Mode22.dynamicFallbackEnabled)
    }

    func testDefinitions() {
        XCTAssertTrue(Mode22.defs(pidPack: "universal").isEmpty)
        XCTAssertEqual(Mode22.defs(pidPack: "bmwFSeries").count, 68)
        XCTAssertEqual(Mode22.defs(pidPack: "bmwF30N13").count, 68)
        XCTAssertEqual(Set(Mode22.allDefs.map(\.did)).count, 68)
        func by(_ did: Int) -> Mode22Def { Mode22.allDefs.first { $0.did == did }! }
        XCTAssertEqual(by(0x586f).decode([0xff, 0xfe]), -2)
        XCTAssertEqual(by(0x4300).decode([0xb8]), 90)
        XCTAssertEqual(by(0x4ab4).decode([0, 0, 0x03, 0xe8])!, 100, accuracy: 1e-5)
        XCTAssertNil(by(0x4205).decode([0]))
        XCTAssertEqual(by(0x4402).decode([0, 0xb8])!, 184 * 191.25 / 255 - 48, accuracy: 1e-5)
        XCTAssertEqual(by(0x4402).decode([0x82]), 90)
    }

    func testBatch() {
        let wanted = [(did: 0x4402, size: 2), (did: 0x4300, size: 1), (did: 0x4205, size: 2)]
        XCTAssertEqual(Mode22.parseBatch("62 44 02 00 B8 43 00 7A\r>", wanted: Array(wanted.prefix(2))), [0x4402: [0, 0xb8], 0x4300: [0x7a]])
        XCTAssertEqual(Mode22.parseBatch("00C\r0: 62 44 02 00 B8 43\r1: 00 7A 42 05 7F 00\r>", wanted: wanted),
                       [0x4402: [0, 0xb8], 0x4300: [0x7a], 0x4205: [0x7f, 0]])
        XCTAssertTrue(Mode22.parseBatch("7F 22 13\r>", wanted: wanted).isEmpty)
        XCTAssertEqual(Mode22.parseBatch("62 44 02 00 B8 99 99 7A\r>", wanted: wanted).count, 1)
    }
}
