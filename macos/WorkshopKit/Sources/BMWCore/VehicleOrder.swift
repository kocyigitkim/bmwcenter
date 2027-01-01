import Foundation

public struct FADiff: Sendable {
    public var added: [String] = []
    public var removed: [String] = []
    public var header: [(field: String, old: String, new: String)] = []
}

/// FA/VO. Community text format `SERIES#TIME*TYPE%PAINT&UPHOLSTERY$SA$SA-EWORD+HOWORD` (UNVERIFIED); `raw` keeps the source.
public struct VehicleOrder: Codable, Equatable, Sendable {
    public var series: String
    public var timeCriterion: String
    public var typeKey: String
    public var paint: String?
    public var upholstery: String?
    public var saCodes: [String]
    public var eWords: [String]
    public var hoWords: [String]
    public var raw: String

    public static func parse(_ text: String) -> VehicleOrder? {
        var fields: [Character: [String]] = [:]
        var marker: Character = " ", token = ""
        func flush() { fields[marker, default: []].append(token); token = "" }
        for c in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            if "#*%&$-+".contains(c) { flush(); marker = c } else { token.append(c) }
        }
        flush()
        guard let series = fields[" "]?.first, !series.isEmpty, let time = fields["#"]?.first else { return nil }
        let nonEmpty = { (m: Character) in (fields[m] ?? []).filter { !$0.isEmpty } }
        return VehicleOrder(series: series, timeCriterion: time, typeKey: fields["*"]?.first ?? "", paint: nonEmpty("%").first,
                            upholstery: nonEmpty("&").first, saCodes: nonEmpty("$"), eWords: nonEmpty("-"), hoWords: nonEmpty("+"), raw: text)
    }

    /// Nil for binary or non-ASCII data.
    public static func parse(bytes: [UInt8]) -> VehicleOrder? {
        var b = bytes
        while let l = b.last, l == 0 || l == 0x20 { b.removeLast() }
        guard !b.isEmpty, b.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return parse(String(decoding: b, as: UTF8.self))
    }

    public var text: String {
        series + "#" + timeCriterion + "*" + typeKey + (paint.map { "%" + $0 } ?? "") + (upholstery.map { "&" + $0 } ?? "")
            + saCodes.sorted().map { "$" + $0 }.joined() + eWords.map { "-" + $0 }.joined() + hoWords.map { "+" + $0 }.joined()
    }

    @discardableResult
    public mutating func add(sa: String) -> Bool {
        let code = sa.uppercased()
        guard code.count == 3, code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), !saCodes.contains(code) else { return false }
        saCodes.append(code)
        return true
    }

    @discardableResult
    public mutating func remove(sa: String) -> Bool {
        guard let i = saCodes.firstIndex(of: sa.uppercased()) else { return false }
        saCodes.remove(at: i)
        return true
    }

    public func diff(_ other: VehicleOrder) -> FADiff {
        var d = FADiff(added: other.saCodes.filter { !saCodes.contains($0) }, removed: saCodes.filter { !other.saCodes.contains($0) })
        let pairs = [("series", series, other.series), ("time", timeCriterion, other.timeCriterion), ("type", typeKey, other.typeKey),
                     ("paint", paint ?? "", other.paint ?? ""), ("upholstery", upholstery ?? "", other.upholstery ?? ""),
                     ("E-words", eWords.joined(separator: ","), other.eWords.joined(separator: ",")),
                     ("HO-words", hoWords.joined(separator: ","), other.hoWords.joined(separator: ","))]
        d.header = pairs.filter { $0.1 != $0.2 }.map { (field: $0.0, old: $0.1, new: $0.2) }
        return d
    }
}
