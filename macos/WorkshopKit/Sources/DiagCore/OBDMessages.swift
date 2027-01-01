/// Turns the raw text an ELM327 prints into per-ECU messages: drops echo, prompt and status text,
/// strips CAN/non-CAN headers, and reassembles multi-frame replies.
public enum OBDBusKind: String, Sendable { case can, nonCan, unknown }

public struct OBDMessage: Sendable, Equatable {
    /// CAN id or ECU address when headers are on; empty otherwise.
    public var ecu: String
    /// Service byte first (e.g. 43), no PCI/header/checksum.
    public var bytes: [Int]
    public var kind: OBDBusKind
    /// False when a multi-frame reply is shorter than its declared length.
    public var complete: Bool
}

public struct ExtractedReply: Sendable {
    public var messages: [OBDMessage]
    public var noData: Bool
    /// First adapter error text seen (`?` included), if any.
    public var errorText: String?
}

private let errorMarkers = ["UNABLE TO CONNECT", "ERROR", "STOPPED", "BUFFER FULL", "BUS BUSY", "LV RESET"]
private let nonCanFirst = ["48", "68", "41", "61"]

private struct LineBytes {
    var ecu: String
    var bytes: [Int]
    /// `can` for a CAN header line (bytes still carry the PCI), `nonCan` for a stripped non-CAN header.
    var header: OBDBusKind?
}

private func isUpperHex(_ s: String) -> Bool { !s.isEmpty && s.allSatisfy { "0123456789ABCDEF".contains($0) } }

private func splitLine(_ line: String) -> LineBytes? {
    let tokens = line.tokens
    guard !tokens.isEmpty, tokens.allSatisfy(isUpperHex) else { return nil }
    if tokens.count == 1 {
        let t = tokens[0]
        if t.count >= 5, t.count % 2 == 1, t.hasPrefix("7") {
            return LineBytes(ecu: String(t.prefix(3)), bytes: hexPairs(String(t.dropFirst(3))), header: .can)
        }
        if t.count >= 12, t.count % 2 == 0, t.hasPrefix("18DA") {
            return LineBytes(ecu: String(t.prefix(8)), bytes: hexPairs(String(t.dropFirst(8))), header: .can)
        }
        return t.count % 2 == 0 ? LineBytes(ecu: "", bytes: hexPairs(t)) : nil
    }
    let rest = tokens.dropFirst()
    if tokens[0].count == 3 || tokens[0].count == 8, rest.allSatisfy({ $0.count == 2 }) {
        return LineBytes(ecu: tokens[0], bytes: rest.map { Int($0, radix: 16)! }, header: .can)
    }
    guard tokens.allSatisfy({ $0.count == 2 }) else { return nil }
    let all = tokens.map { Int($0, radix: 16)! }
    let nonCanHeader = (tokens[1] == "6B" && nonCanFirst.contains(tokens[0]))
        || (tokens[1] == "F1" && (all[0] & 0x80) != 0 && tokens.count > 4)
    if nonCanHeader {
        return LineBytes(ecu: tokens[2], bytes: all.count > 4 ? Array(all[3..<all.count - 1]) : [], header: .nonCan)
    }
    return LineBytes(ecu: "", bytes: all)
}

/// - Parameter extended: replies carry a BMW extended-address byte before the ISO-TP PCI on header lines.
public func extractMessages(_ raw: String, sentCommand: String? = nil, extended: Bool = false) -> ExtractedReply {
    let echo = sentCommand.map { $0.uppercased().tokens.joined() }
    let lines = raw.uppercased().split(whereSeparator: \.isNewline)
        .map { String($0).replacingOccurrences(of: ">", with: "").trimmed }
        .filter { !$0.isEmpty }

    var messages: [OBDMessage] = []
    var noData = false
    var errorText: String?
    var group: (declared: Int, bytes: [Int])?
    var isotp: [(ecu: String, total: Int, bytes: [Int])] = []

    func flushGroup() {
        guard let g = group else { return }
        messages.append(OBDMessage(ecu: "", bytes: Array(g.bytes.prefix(g.declared)), kind: .can, complete: g.bytes.count >= g.declared))
        group = nil
    }
    func isIndexed(_ l: String) -> Bool {
        let c = Array(l.prefix(2))
        return c.count == 2 && c[1] == ":" && isUpperHex(String(c[0]))
    }

    for (i, line) in lines.enumerated() {
        if line.contains("NO DATA") {
            noData = true
            continue
        }
        if isIndexed(line) {
            group?.bytes += hexPairs(String(line.dropFirst(2)).tokens.joined())
            continue
        }
        flushGroup()
        if let echo, !echo.isEmpty, line.tokens.joined() == echo { continue }
        if line.count == 3, isUpperHex(line), i + 1 < lines.count, lines[i + 1].hasPrefix("0:") {
            group = (Int(line, radix: 16)!, [])
            continue
        }
        guard let split = splitLine(line) else {
            if errorText == nil, line == "?" || errorMarkers.contains(where: line.contains) { errorText = line }
            continue
        }
        if split.header == .nonCan {
            messages.append(OBDMessage(ecu: split.ecu, bytes: split.bytes, kind: .nonCan, complete: true))
            continue
        }
        if split.header == .can {
            let b = extended ? Array(split.bytes.dropFirst()) : split.bytes
            guard let pci = b.first else { continue }
            let type = pci >> 4
            if type == 0 {
                let len = pci & 0x0f
                messages.append(OBDMessage(ecu: split.ecu, bytes: Array(b.dropFirst().prefix(len)), kind: .can, complete: b.count - 1 >= len))
            } else if type == 1, b.count >= 2 {
                let entry = (ecu: split.ecu, total: ((pci & 0x0f) << 8) | b[1], bytes: Array(b.dropFirst(2)))
                if let k = isotp.firstIndex(where: { $0.ecu == split.ecu }) { isotp[k] = entry } else { isotp.append(entry) }
            } else if type == 2, let k = isotp.firstIndex(where: { $0.ecu == split.ecu }) {
                isotp[k].bytes += b.dropFirst()
            }
            continue
        }
        messages.append(OBDMessage(ecu: "", bytes: split.bytes, kind: .unknown, complete: true))
    }
    flushGroup()
    for m in isotp {
        messages.append(OBDMessage(ecu: m.ecu, bytes: Array(m.bytes.prefix(m.total)), kind: .can, complete: m.bytes.count >= m.total))
    }
    return ExtractedReply(messages: messages, noData: noData, errorText: errorText)
}
