import DiagCore
import Foundation

/// Mode 22 polling state for one vehicle: discovery, tiered batching and fallbacks.
/// Over an ELM adapter it manages addressing with AT commands; other channels address the DME directly.
public actor Mode22Session {
    public struct StepOptions: Sendable {
        public var protocolNumber: String?
        public var forceAll: Bool
        /// A recording is running: the raw-only DIDs are polled slowly too.
        public var trip: Bool
        /// Milliseconds.
        public var now: Double?

        public init(protocolNumber: String? = nil, forceAll: Bool = false, trip: Bool = false, now: Double? = nil) {
            self.protocolNumber = protocolNumber
            self.forceAll = forceAll
            self.trip = trip
            self.now = now
        }
    }

    public struct Read: Sendable {
        public let timestamp: Double
        public let did: Int
        public let value: Double
        public let raw: String
    }

    private static let maxSends = 3
    public let key: String
    /// The addressing the DME answered on.
    public private(set) var worked: Mode22Addressing?
    public private(set) var status = Mode22Status(state: .idle)
    public private(set) var lastError: String?
    public private(set) var results: [String: Mode22Result] = [:]
    /// Why the 2C request was refused; once set, 2C is not sent again.
    public private(set) var dynamicRefused: String?

    private let delayMs: @Sendable (Int) async -> Void
    private let dynamicEnabled: Bool
    private let onRead: (@Sendable (Read) -> Void)?
    private var prepared = false
    private var header: String?
    private var lastDme1003 = 0.0
    private var lastDiscover = -Double.infinity
    private var lastAttempt: [String: Double] = [:]
    private var fails: [String: Int] = [:]
    private var badAdapter: [(Mode22Addressing, Mode22Status)] = []
    private var lastNrc: Int?
    private var needs1003 = false
    private var batchOk = false
    private var batchBroken = false
    private var msPerRequest: Double?
    private var fullRefreshMs: Double?
    private var cycleStart = 0.0
    private var seen: Set<String> = []

    public init(key: String,
                delay: @escaping @Sendable (Int) async -> Void = { try? await Task.sleep(for: .milliseconds($0)) },
                dynamicEnabled: Bool = Mode22.dynamicFallbackEnabled,
                onRead: (@Sendable (Read) -> Void)? = nil) {
        self.key = key
        delayMs = delay
        self.dynamicEnabled = dynamicEnabled
        self.onRead = onRead
    }

    public var stats: Mode22Stats {
        Mode22Stats(batching: batchOk ? .on : batchBroken ? .off : .untested, msPerRequest: msPerRequest, fullRefreshMs: fullRefreshMs)
    }

    private static func nowMs() -> Double { Date().timeIntervalSince1970 * 1000 }

    @discardableResult
    private func send(_ io: any DiagChannel, _ cmd: String, _ timeout: TimeInterval = 3) async -> String {
        let t0 = Self.nowMs()
        let text: String
        do {
            if let elm = io.elm {
                text = try await elm.writeAndRead(cmd, timeout: timeout)
            } else if cmd.hasPrefix("AT") {
                text = "OK"
            } else {
                text = try await io.request(.module(0x12), hexBytes(cmd), timeout: timeout).text
            }
        } catch {
            text = "NO DATA"
        }
        if cmd.hasPrefix("22") {
            let ms = Self.nowMs() - t0
            msPerRequest = msPerRequest.map { ($0 * 0.8 + ms * 0.2).rounded() } ?? ms
        }
        return text
    }

    private func prepare(_ io: any DiagChannel) async {
        if prepared { return }
        prepared = true
        guard io.elm != nil else { return }
        let dpn = await send(io, "ATDPN").uppercased().filter(\.isHexDigit)
        if !dpn.contains(where: { "67A".contains($0) }) { await send(io, "ATSP6") }
        for c in ["ATAL", "ATE0", "ATH0", "ATAR"] { await send(io, c) }
    }

    /// Direct `22 hi lo`, with `7F 22 78` (still working) asked again a few times.
    private func direct(_ io: any DiagChannel, _ d: Mode22Def) async -> (Mode22Reply, String) {
        let cmd = Mode22.request(did: d.did)
        var reply = Mode22Reply.noData
        var text = ""
        for _ in 0..<Self.maxSends {
            text = await send(io, cmd, 3.5)
            reply = Mode22.parseReply(text, did: d.did, sentCommand: cmd)
            if reply != .pending { break }
            await delayMs(300)
        }
        return (reply, text)
    }

    /// Reads one DID through dynamic identifier F300.
    private func dynamic(_ io: any DiagChannel, _ d: Mode22Def) async -> (Mode22Reply, String)? {
        let did = Mode22.request(did: d.did).dropFirst(2)
        for cmd in ["2C03F300", "2C01F300\(did)01\(hexByte(UInt8(d.size)))"] {
            let text = await send(io, cmd, 3.5).uppercased().split(whereSeparator: { $0.isNewline || $0 == ">" }).joined(separator: " ")
            if let match = text.firstMatch(of: /7F\s*2C\s*([0-9A-F]{2})/) {
                dynamicRefused = "7F 2C \(match.1)"
                return nil
            }
            if text.contains("?") {
                dynamicRefused = "?"
                return nil
            }
        }
        let text = await send(io, "22F300", 3.5)
        var reply = Mode22.parseReply(text, did: 0xf300, sentCommand: "22F300")
        if case .value(let bytes) = reply { reply = .value(Array(bytes.prefix(d.size))) }
        return (reply, text)
    }

    private func request(_ io: any DiagChannel, _ d: Mode22Def, _ header: String, _ now: Double, _ patch: inout [MetricKey: Double]) async {
        var (reply, text) = await direct(io, d)
        var method = "direct"
        if case .negative = reply, dynamicEnabled, dynamicRefused == nil,
           let dyn = await dynamic(io, d), case .value = dyn.0 {
            (reply, text) = dyn
            method = "dynamic"
        }
        record(d, reply, text, method, header, now, &patch)
    }

    private func record(_ d: Mode22Def, _ reply: Mode22Reply, _ text: String, _ method: String, _ header: String, _ now: Double,
                        _ patch: inout [MetricKey: Double]) {
        lastAttempt[d.id] = now
        seen.insert(d.id)
        var r = results[d.id] ?? Mode22Result(state: .waiting)
        r.state = .waiting
        r.nrc = nil
        r.rawText = String(text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .replacingOccurrences(of: ">", with: "").trimmingCharacters(in: .whitespaces).prefix(120))
        r.header = header
        r.triedAt = now
        switch reply {
        case .value(let bytes):
            r.raw = bytes
            if let value = d.decode(bytes) {
                r.state = .ok
                r.value = value
                r.okAt = now
                r.method = method
            } else {
                r.state = .error
            }
        case .negative(let nrc):
            r.state = .negative
            r.nrc = nrc
            lastNrc = nrc
        case .noData, .pending: r.state = .noData
        default: r.state = .error
        }
        results[d.id] = r
        let ok = r.state == .ok
        fails[d.id] = ok ? 0 : (fails[d.id] ?? 0) + 1
        lastError = ok ? nil : "\(Mode22.request(did: d.did)): \(r.state.rawValue)\(r.nrc.map { " " + String($0, radix: 16) } ?? "") \(r.rawText ?? "")"
        guard ok, let value = r.value else { return }
        onRead?(Read(timestamp: Self.nowMs(), did: d.did, value: value, raw: (r.raw ?? []).map { hexByte(UInt8(truncatingIfNeeded: $0)) }.joined()))
        guard let key = d.key else { return }
        let snapshot = results
        let other: (Int) -> Double? = { did in Mode22.allDefs.first { $0.did == did }.flatMap { snapshot[$0.id]?.value } }
        if let convert = d.toSnapshot {
            if let v = convert(value, other) { patch[key] = v }
        } else {
            patch[key] = value
        }
    }

    /// Tries each addressing on 4402, first without 1003; only if that is silent, with 1003.
    private func discover(_ io: any DiagChannel, _ plan: [Mode22Addressing], _ protocolNumber: String?, _ now: Double,
                          _ patch: inout [MetricKey: Double]) async {
        lastDiscover = now
        guard let oil = Mode22.allDefs.first(where: { $0.did == 0x4402 }) else { return }
        for addr in plan {
            if badAdapter.contains(where: { $0.0 == addr }) { continue }
            if addr == .bmwExt, let p = protocolNumber, p != "6" {
                badAdapter.append((addr, Mode22Status(state: .protocolMismatch, addressing: addr)))
                continue
            }
            var refused = false
            for cmd in Mode22.setupCommands(addr) {
                if await send(io, cmd).contains("?") {
                    refused = true // a clone without ATCEA / ATFC*
                    break
                }
            }
            var found = false
            if refused {
                badAdapter.append((addr, Mode22Status(state: .adapterUnsupported, addressing: addr)))
            } else {
                header = Mode22.header(of: addr)
                for with1003 in [false, true] where !found {
                    if with1003 {
                        await send(io, "1003")
                        lastDme1003 = now
                    }
                    await request(io, oil, Mode22.header(of: addr), now, &patch)
                    if results[oil.id]?.state == .ok {
                        needs1003 = with1003
                        worked = addr
                        status = Mode22Status(state: .ok, addressing: addr)
                        found = true
                    }
                }
            }
            // Functional 7DF is the normal Mode 01 header: nothing to undo there.
            if addr != .functional {
                for cmd in Mode22.restoreCommands(addr) { await send(io, cmd) }
                header = "7DF"
            }
            if found { return }
        }
        status = failureStatus()
    }

    private func failureStatus() -> Mode22Status {
        if let lastNrc { return Mode22Status(state: .negative, nrc: lastNrc) }
        return badAdapter.last?.1 ?? Mode22Status(state: .noReply)
    }

    private func due(_ d: Mode22Def, _ now: Double, _ forceAll: Bool) -> Bool {
        if forceAll { return true }
        if !d.poll { return false }
        guard let last = lastAttempt[d.id] else { return true }
        let healthy = results[d.id]?.okAt != nil && (fails[d.id] ?? 0) < 3
        return now - last >= (healthy ? Mode22.tierMs[d.tier]! : Mode22.retryMs)
    }

    private func dueSlow(_ d: Mode22Def, _ now: Double) -> Bool {
        guard let last = lastAttempt[d.id] else { return true }
        return now - last >= ((fails[d.id] ?? 0) < 3 ? Mode22.tripSlowMs : Mode22.retryMs)
    }

    /// Most overdue first; ties keep table order.
    private func byAge(_ list: [Mode22Def]) -> [Mode22Def] {
        list.enumerated().sorted {
            (lastAttempt[$0.element.id] ?? 0, $0.offset) < (lastAttempt[$1.element.id] ?? 0, $1.offset)
        }.map(\.element)
    }

    /// At most `budget` requests of up to `per` DIDs each; unverified ones go alone.
    private func pack(_ list: [Mode22Def], _ budget: Int, _ per: Int) -> [[Mode22Def]] {
        var out: [[Mode22Def]] = []
        var open: Int?
        for d in list {
            if d.single {
                if out.count < budget { out.append([d]) }
            } else if let i = open, out[i].count < per {
                out[i].append(d)
            } else if out.count < budget {
                out.append([d])
                open = out.count - 1
            }
        }
        return out
    }

    private func readBatch(_ io: any DiagChannel, _ batch: [Mode22Def], _ header: String, _ now: Double, _ patch: inout [MetricKey: Double]) async {
        if batch.count == 1 || batchBroken || batch.contains(where: \.single) {
            for d in batch { await request(io, d, header, now, &patch) }
            return
        }
        let cmd = "22" + batch.map { String(Mode22.request(did: $0.did).dropFirst(2)) }.joined()
        var text = ""
        for _ in 0..<Self.maxSends {
            text = await send(io, cmd, 3.5)
            if Mode22.parseReply(text, did: batch[0].did, sentCommand: cmd) != .pending { break }
            await delayMs(300)
        }
        let got = Mode22.parseBatch(text, wanted: batch.map { ($0.did, $0.size) }, sentCommand: cmd)
        var missed: [Mode22Def] = []
        for d in batch {
            if let bytes = got[d.did] {
                record(d, .value(bytes), text, "direct", header, now, &patch)
            } else {
                missed.append(d)
            }
        }
        if missed.isEmpty {
            batchOk = true
            return
        }
        for d in missed { await request(io, d, header, now, &patch) }
        // Batching is only judged broken when every missed DID answers fine on its own.
        if !batchOk && missed.allSatisfy({ results[$0.id]?.state == .ok }) { batchBroken = true }
    }

    /// One poll step: up to 2 batched requests of 3 DIDs (4 when `forceAll`). Returns only the values it read.
    public func step(_ io: any DiagChannel, defs: [Mode22Def], plan: [Mode22Addressing], options: StepOptions = StepOptions()) async -> [MetricKey: Double] {
        let now = options.now ?? Self.nowMs()
        let forceAll = options.forceAll
        var patch: [MetricKey: Double] = [:]
        await prepare(io)
        guard let worked else {
            if now - lastDiscover >= (forceAll ? Mode22.minDiscoverGapMs : Mode22.rediscoverMs) {
                await discover(io, plan, options.protocolNumber, now, &patch)
            }
            return patch
        }
        let per = batchBroken ? 1 : 3
        let todo = byAge(defs.filter { due($0, now, forceAll) })
        let extra = options.trip && !forceAll ? byAge(defs.filter { !$0.poll && dueSlow($0, now) }) : []
        if todo.isEmpty && extra.isEmpty { return patch }
        let target = Mode22.header(of: worked)
        if header != target {
            for cmd in Mode22.setupCommands(worked) { await send(io, cmd) }
            header = target
        }
        if needs1003 && now - lastDme1003 > 4000 {
            lastDme1003 = now
            await send(io, "1003")
        }
        if seen.isEmpty { cycleStart = Self.nowMs() }
        for batch in pack(todo, forceAll ? 4 : 2, per) { await readBatch(io, batch, target, now, &patch) }
        for batch in pack(extra, 1, per) { await readBatch(io, batch, target, now, &patch) }
        if forceAll && defs.allSatisfy({ seen.contains($0.id) }) {
            fullRefreshMs = Self.nowMs() - cycleStart
            seen = []
        }
        let anyOk = defs.contains { d in results[d.id]?.okAt.map { now - $0 < Mode22.retryMs * 2 } ?? false }
        status = anyOk ? Mode22Status(state: .ok, addressing: worked) : failureStatus()
        if !anyOk { self.worked = nil } // nothing answers any more: rediscover
        if worked != .functional {
            for cmd in Mode22.restoreCommands(worked) { await send(io, cmd) }
            header = "7DF"
        }
        return patch
    }
}
