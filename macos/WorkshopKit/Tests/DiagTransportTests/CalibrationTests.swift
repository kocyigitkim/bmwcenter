@testable import BMWCore
import ECUSimCore
import Foundation
import Testing

private func demo() throws -> (MapDefinitionFile, BinaryImage) {
    let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../BMWWorkshop/Resources/sim-dme-demo.mapdef.json").standardized
    return (try MapDefinitionFile.load(Data(contentsOf: url)), BinaryImage(data: Data(SimFlash.demoImage(swfl: 0x2012, version: [7, 1, 0])), name: "demo"))
}

@Test func binaryImageCells() {
    var i = BinaryImage(data: Data(repeating: 0, count: 16), name: "t")
    #expect(i.write(0, .u16, 0x1234, bigEndian: true) && i.bytes[0] == 0x12)
    #expect(i.write(2, .u16, 0x1234, bigEndian: false) && i.bytes[2] == 0x34 && i.read(2, .u16, bigEndian: false) == 0x1234)
    #expect(i.write(4, .i16, -2, bigEndian: true) && i.read(4, .i16, bigEndian: true) == -2)
    #expect(i.write(8, .f32, 1.5, bigEndian: true) && i.read(8, .f32, bigEndian: true) == 1.5)
    #expect(!i.write(15, .u16, 1, bigEndian: true) && !i.write(0, .u8, 256, bigEndian: true) && i.read(16, .u8, bigEndian: true) == nil)
    #expect(i.diff() == [ByteRange(start: 0, count: 6), ByteRange(start: 8, count: 2)])
}

@Test func mapDefinitionSetAndDenyList() throws {
    let (file, image0) = try demo()
    var image = image0
    #expect(file.matches(image))
    let m = file.maps[0]
    #expect(m.cells(in: image)[0][0] == 0 && m.axis(m.x, in: image).first == 800)
    try m.set(row: 0, col: 0, physical: 0.75, in: &image)
    #expect(m.changedCells(in: image) == [CellIndex(row: 0, col: 0)] && image.bytes[0x1000] == 65)
    #expect(throws: MapError.outOfLimits) { try m.set(row: 0, col: 1, physical: 100, in: &image) }
    func map(_ name: String, readOnly: Bool? = nil) throws -> MapDefinition {
        try JSONDecoder().decode(MapDefinition.self, from: Data(#"{"id":"m","name":"\#(name)","address":"0x1000","type":"u8","readOnly":\#(readOnly.map(String.init) ?? "null")}"#.utf8))
    }
    for name in ["Lambda control", "CAT heating", "EGR rate", "Odometer", "Immo seed"] {
        let d = try map(name)
        #expect(CalibrationDenyList.reason(d) != nil)
        #expect(throws: MapError.self) { try d.set(row: 0, col: 0, physical: 1, in: &image) }
    }
    let (cat, plain) = (try map("Category map"), try map("Demo table A"))
    #expect(CalibrationDenyList.reason(cat) == nil && CalibrationDenyList.reason(plain) == nil)
    #expect(throws: MapError.self) { try map("Plain", readOnly: true).set(row: 0, col: 0, physical: 1, in: &image) }
}

@Test func checksums() throws {
    #expect(CRC32.of(Array("123456789".utf8)) == 0xCBF43926)
    var (file, image) = try demo()
    let crc = try #require(ChecksumDefinition.provider(file.checksums![0]))
    #expect(crc.verify(image))
    image.bytes[0x1000] ^= 1
    #expect(!crc.verify(image))
    try crc.fix(&image)
    #expect(crc.verify(image))
    let sum = Sum16(range: 0...3, store: 4)
    var small = BinaryImage(data: Data([1, 2, 3, 4, 0, 0]), name: "s")
    #expect(!sum.verify(small))
    try sum.fix(&small)
    #expect(small.bytes[5] == 10 && sum.verify(small))
    #expect(ChecksumDefinition.provider(.init(type: "bosch-rsa", range: ["0", "1"], store: "2")) == nil)
}

@Test func xdfLinearImport() throws {
    let xdf = """
    <XDFFORMAT><XDFHEADER><BASEOFFSET offset="0" subtract="0"/><DEFAULTS lsbfirst="0"/></XDFHEADER>
    <XDFTABLE><title>T1</title><XDFAXIS id="x"><indexcount>2</indexcount></XDFAXIS><XDFAXIS id="y"><indexcount>2</indexcount></XDFAXIS>
    <XDFAXIS id="z"><EMBEDDEDDATA mmedaddress="0x1000" mmedelementsizebits="8" mmedrowcount="2" mmedcolcount="2" mmedtypeflags="0x00"/><MATH equation="X*0.75-48"/></XDFAXIS></XDFTABLE>
    <XDFCONSTANT><title>C1</title><EMBEDDEDDATA mmedaddress="0x1100" mmedelementsizebits="8"/><MATH equation="sin(X)"/></XDFCONSTANT></XDFFORMAT>
    """
    let file = try XDFImport.parse(Data(xdf.utf8))
    #expect(file.maps.count == 2 && file.maps[0].name == "T1" && file.maps[0].rows == 2 && file.maps[0].scale == MapScale(factor: 0.75, offset: -48))
    #expect(file.maps[0].isReadOnly == false && file.maps[1].readOnly == true && file.maps[1].kind == "value")
}
