import Foundation

func hexInt(_ s: String) -> Int? {
    s.lowercased().hasPrefix("0x") ? Int(s.dropFirst(2), radix: 16) : Int(s)
}

public struct MapScale: Codable, Sendable, Equatable {
    public var factor: Double, offset: Double
    public init(factor: Double = 1, offset: Double = 0) { (self.factor, self.offset) = (factor, offset) }
}

public struct AxisDefinition: Codable, Sendable, Equatable {
    public var address: String?
    public var count: Int?
    public var type: CellType?
    public var scale: MapScale?
    public var unit: String?
    public var values: [Double]?
}

public struct ChecksumDefinition: Codable, Sendable, Equatable {
    public let type: String
    public let range: [String]
    public let store: String
}

public struct CellIndex: Hashable, Sendable { public let row: Int, col: Int }

public enum MapError: Error, Equatable, Sendable { case readOnly(String), outOfLimits, outOfImage, badFile(String) }

public struct MapDefinition: Codable, Sendable, Equatable {
    public var id: String, name: String, address: String
    public var type: CellType
    public var category: String?, kind: String?, order: String?, unit: String?, note: String?
    public var rows: Int?, cols: Int?, decimals: Int?
    public var scale: MapScale?
    public var min: Double?, max: Double?
    public var x: AxisDefinition?, y: AxisDefinition?
    public var readOnly: Bool?
    /// Set by the file loader.
    public var base = 0
    public var bigEndian = true

    enum CodingKeys: String, CodingKey { case id, name, address, type, category, kind, order, unit, note, rows, cols, decimals, scale, min, max, x, y, readOnly }

    public var rowCount: Int { rows ?? 1 }
    public var colCount: Int { cols ?? 1 }
    public var isReadOnly: Bool { readOnly == true || CalibrationDenyList.reason(self) != nil }

    private func offset(_ r: Int, _ c: Int) -> Int? {
        guard let a = hexInt(address) else { return nil }
        let n = order == "col" ? c * rowCount + r : r * colCount + c
        return a - base + n * type.size
    }

    private func physical(_ raw: Double) -> Double { raw * (scale?.factor ?? 1) + (scale?.offset ?? 0) }

    public func cells(in image: BinaryImage) -> [[Double]] {
        (0..<rowCount).map { r in (0..<colCount).map { c in
            offset(r, c).flatMap { image.read($0, type, bigEndian: bigEndian) }.map(physical) ?? .nan
        } }
    }

    public func axis(_ a: AxisDefinition?, in image: BinaryImage) -> [Double] {
        guard let a else { return [] }
        if let v = a.values { return v }
        guard let start = a.address.flatMap(hexInt), let n = a.count, let t = a.type else { return [] }
        return (0..<n).map { i in
            image.read(start - base + i * t.size, t, bigEndian: bigEndian).map { $0 * (a.scale?.factor ?? 1) + (a.scale?.offset ?? 0) } ?? .nan
        }
    }

    public func set(row: Int, col: Int, physical value: Double, in image: inout BinaryImage) throws {
        if let reason = CalibrationDenyList.reason(self) { throw MapError.readOnly(reason) }
        if readOnly == true { throw MapError.readOnly(note ?? "read-only") }
        guard (0..<rowCount).contains(row), (0..<colCount).contains(col), let at = offset(row, col) else { throw MapError.outOfImage }
        if let lo = min, value < lo { throw MapError.outOfLimits }
        if let hi = max, value > hi { throw MapError.outOfLimits }
        let f = scale?.factor ?? 1
        guard f != 0, image.write(at, type, type == .f32 ? (value - (scale?.offset ?? 0)) / f : ((value - (scale?.offset ?? 0)) / f).rounded(), bigEndian: bigEndian) else { throw MapError.outOfLimits }
    }

    public func changedCells(in image: BinaryImage) -> Set<CellIndex> {
        let before = BinaryImage(data: Data(image.original), name: image.name)
        let (a, b) = (cells(in: before), cells(in: image))
        var out = Set<CellIndex>()
        for r in 0..<rowCount { for c in 0..<colCount where a[r][c].bitPattern != b[r][c].bitPattern { out.insert(CellIndex(row: r, col: c)) } }
        return out
    }
}

/// Format 1 JSON; unknown keys are ignored.
public struct MapDefinitionFile: Codable, Sendable {
    public struct Image: Codable, Sendable { public var size: Int?, baseAddress: String?, byteOrder: String? }
    public struct Match: Codable, Sendable {
        public struct ASCII: Codable, Sendable { public let offset: String, text: String }
        public let ascii: ASCII?
    }
    public var format: Int
    public var name: String
    public var image: Image?
    public var match: Match?
    public var checksums: [ChecksumDefinition]?
    public var maps: [MapDefinition]

    public static func load(_ data: Data) throws -> MapDefinitionFile {
        var file: MapDefinitionFile
        do { file = try JSONDecoder().decode(MapDefinitionFile.self, from: data) } catch { throw MapError.badFile("\(error)") }
        guard file.format == 1 else { throw MapError.badFile("unsupported format \(file.format)") }
        let base = file.image?.baseAddress.flatMap(hexInt) ?? 0, big = file.image?.byteOrder != "little"
        for i in file.maps.indices { (file.maps[i].base, file.maps[i].bigEndian) = (base, big) }
        return file
    }

    public func matches(_ image: BinaryImage) -> Bool {
        if let size = self.image?.size, size != image.bytes.count { return false }
        guard let a = match?.ascii, let at = hexInt(a.offset) else { return true }
        let t = Array(a.text.utf8)
        return at >= 0 && at + t.count <= image.bytes.count && Array(image.bytes[at..<at + t.count]) == t
    }
}

public enum MapExport {
    public static func csv(_ m: MapDefinition, _ i: BinaryImage) -> String {
        m.cells(in: i).map { $0.map { String(format: "%.\(m.decimals ?? 2)f", $0) }.joined(separator: ",") }.joined(separator: "\n")
    }
}
