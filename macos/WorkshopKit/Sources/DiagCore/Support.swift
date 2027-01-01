import Foundation

extension String {
    var hexOnly: String { String(filter(\.isHexDigit)) }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var tokens: [String] { split(whereSeparator: \.isWhitespace).map(String.init) }
    /// Trimmed, non-empty lines; CR, LF and CRLF all separate.
    var replyLines: [String] { split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty } }
}

/// Complete two-character pairs of a hex string, stopping at the first invalid one.
func hexPairs(_ s: String) -> [Int] {
    let c = Array(s)
    var out: [Int] = []
    var i = 0
    while i + 1 < c.count {
        guard let b = Int(String(c[i...i + 1]), radix: 16) else { break }
        out.append(b)
        i += 2
    }
    return out
}

func hexString(_ value: Int, width: Int) -> String {
    let s = String(value, radix: 16, uppercase: true)
    return String(repeating: "0", count: max(0, width - s.count)) + s
}

func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

func bundledData(_ name: String) -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url) else {
        fatalError("missing resource \(name).json")
    }
    return data
}

/// JavaScript-style number text: integral values print without ".0".
func jsNumber(_ v: Double) -> String {
    v == v.rounded() && abs(v) < 1e15 ? String(Int(v)) : String(v)
}
