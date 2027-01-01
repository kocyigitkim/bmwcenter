import Foundation

public struct Mode22CsvRow: Sendable {
    public var ts: Double
    public var did: Int
    public var value: Double
    public var raw: String
    public init(ts: Double, did: Int, value: Double, raw: String) { self.ts = ts; self.did = did; self.value = value; self.raw = raw }
}

public enum CSVExporter {
    private static func quote(_ v: String) -> String { "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }

    /// ts (ISO), did (hex), name, value, unit, raw payload hex.
    public static func mode22(_ rows: [Mode22CsvRow], info: (Int) -> (name: String, unit: String)) -> String {
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let lines = rows.map { r in
            let i = info(r.did)
            return [Date(timeIntervalSince1970: r.ts / 1000).formatted(iso), hexString(r.did, width: 4), quote(i.name),
                    jsNumber(r.value), quote(i.unit), r.raw].joined(separator: ",")
        }
        return (["ts,did,name,value,unit,raw"] + lines).joined(separator: "\n")
    }
}
