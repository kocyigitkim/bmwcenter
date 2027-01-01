import Foundation

/// Linear subset of TunerPro XDF: tables and constants with embedded data and `X*a+b` style equations.
/// Anything else becomes a read-only map with a note. Checksum elements are ignored.
public enum XDFImport {
    public static func parse(_ data: Data) throws -> MapDefinitionFile {
        let p = Parser()
        let xml = XMLParser(data: data)
        xml.delegate = p
        guard xml.parse() else { throw MapError.badFile(xml.parserError?.localizedDescription ?? "invalid XML") }
        return MapDefinitionFile(format: 1, name: "XDF", image: nil, match: nil, checksums: nil, maps: p.maps)
    }

    /// `X`, `X*a`, `X/a`, `X+b`, `X-b`, `X*a+b`, `X*a-b`.
    static func linear(_ eq: String) -> MapScale? {
        let s = eq.filter { !$0.isWhitespace }.uppercased()
        guard let re = try? NSRegularExpression(pattern: #"^X(?:([*/])([0-9.]+))?(?:([+-])([0-9.]+))?$"#),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func g(_ n: Int) -> String? { Range(m.range(at: n), in: s).map { String(s[$0]) } }
        var f = 1.0, o = 0.0
        if let op = g(1), let v = g(2).flatMap(Double.init), v != 0 { f = op == "*" ? v : 1 / v } else if g(1) != nil { return nil }
        if let op = g(3), let v = g(4).flatMap(Double.init) { o = op == "+" ? v : -v } else if g(3) != nil { return nil }
        return MapScale(factor: f, offset: o)
    }

    private struct Axis { var address: Int?, bits = 8, rows = 1, cols = 1, count: Int?, signed = false, equation: String? }

    private final class Parser: NSObject, XMLParserDelegate {
        var maps: [MapDefinition] = []
        var base = 0, little = false
        var isConstant = false, inTable = false, title = "", capture: String?, text = ""
        var axes: [String: Axis] = [:], current = "z"

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
            switch name.uppercased() {
            case "BASEOFFSET": base = Int(a["offset"] ?? "") ?? 0
            case "DEFAULTS": little = ["1", "0x1"].contains(a["lsbfirst"] ?? "")
            case "XDFTABLE", "XDFCONSTANT": inTable = true; isConstant = name.uppercased() == "XDFCONSTANT"; (title, axes, current) = ("", [:], "z")
            case "XDFAXIS": current = a["id"] ?? "z"
            case "TITLE", "INDEXCOUNT": if inTable { capture = name.uppercased(); text = "" }
            case "EMBEDDEDDATA":
                var ax = axes[current] ?? Axis()
                ax.address = a["mmedaddress"].flatMap(hexInt)
                ax.bits = Int(a["mmedelementsizebits"] ?? "") ?? 8
                ax.rows = Int(a["mmedrowcount"] ?? "") ?? 1
                ax.cols = Int(a["mmedcolcount"] ?? "") ?? 1
                ax.signed = (hexInt(a["mmedtypeflags"] ?? "0") ?? 0) & 1 != 0
                axes[current] = ax
            case "MATH": axes[current, default: Axis()].equation = a["equation"]
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters s: String) { if capture != nil { text += s } }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name.uppercased() {
            case "TITLE": if capture == "TITLE", current == "z" { title = text.trimmingCharacters(in: .whitespacesAndNewlines) }; capture = nil
            case "INDEXCOUNT": axes[current, default: Axis()].count = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)); capture = nil
            case "XDFAXIS": current = "z"
            case "XDFTABLE", "XDFCONSTANT": inTable = false; finish()
            default: break
            }
        }

        func finish() {
            guard let z = axes["z"], let addr = z.address, [8, 16, 32].contains(z.bits) else { return }
            let type = [8: z.signed ? CellType.i8 : .u8, 16: z.signed ? .i16 : .u16, 32: z.signed ? .i32 : .u32][z.bits]!
            func axis(_ id: String) -> AxisDefinition? {
                guard let a = axes[id], let ad = a.address, let n = a.count, [8, 16, 32].contains(a.bits) else { return nil }
                let t = [8: CellType.u8, 16: .u16, 32: .u32][a.bits]!
                return AxisDefinition(address: String(ad + base), count: n, type: t, scale: a.equation.flatMap { linear($0) })
            }
            let rows = isConstant ? 1 : (z.rows > 1 ? z.rows : axes["y"]?.count ?? 1)
            let cols = isConstant ? 1 : (z.cols > 1 ? z.cols : axes["x"]?.count ?? 1)
            let scale = z.equation.flatMap { linear($0) }
            let nonLinear = z.equation != nil && scale == nil
            maps.append(MapDefinition(
                id: "xdf_\(maps.count)", name: title.isEmpty ? "xdf_\(maps.count)" : title, address: String(addr + base), type: type, category: "XDF",
                kind: rows * cols == 1 ? "value" : rows == 1 ? "curve" : "map", note: nonLinear ? "non-linear equation: read-only" : nil,
                rows: rows, cols: cols, scale: scale, x: axis("x"), y: axis("y"), readOnly: nonLinear ? true : nil, base: 0, bigEndian: !little))
        }
    }
}
