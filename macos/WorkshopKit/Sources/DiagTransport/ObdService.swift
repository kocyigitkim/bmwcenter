import DiagCore
import Foundation

public enum DiagnosticOperationKind: Sendable, Equatable { case readOnly, serviceWrite, codingWrite, securitySensitive }

/// A non-read-only operation was invoked without `confirmed: true`.
public struct DiagnosticConfirmationRequired: Error, Equatable, Sendable {
    public let operation: String
}

public enum ObdError: Error, Equatable, Sendable { case clearRefused(String) }

/// ATDPN prints the protocol number, prefixed with `A` when it was found by auto-search.
public func parseProtocol(_ raw: String) -> String? {
    for line in raw.uppercased().split(whereSeparator: \.isNewline) {
        let l = line.replacingOccurrences(of: ">", with: "").trimmingCharacters(in: .whitespaces)
        if let m = l.wholeMatch(of: /A?([0-9A-C])/), m.1 != "0" { return String(m.1) }
    }
    return nil
}

/// ISO 15765 (CAN) is protocol 6-9 and A-C; 1-5 are the older buses.
public func busKind(_ protocolNumber: String?) -> OBDBusKind? {
    guard let protocolNumber else { return nil }
    return ["1", "2", "3", "4", "5"].contains(protocolNumber) ? .nonCan : .can
}

/// OBD services over any DiagChannel. Operations are serialized so polling never interleaves with a read.
public actor ObdService {
    public struct Vehicle: Sendable, Equatable {
        /// "universal" disables Mode 22.
        public var mode22Platform: String
        public var mode22Addressing: Mode22Addressing?
        public init(mode22Platform: String = "universal", mode22Addressing: Mode22Addressing? = nil) {
            self.mode22Platform = mode22Platform
            self.mode22Addressing = mode22Addressing
        }
    }

    private let channel: any DiagChannel
    private let lock = AsyncLock()
    private var vehicle: Vehicle
    private var scheduler = PollScheduler()
    private var polling: Task<Void, Never>?
    private var mode22ForceAll = false
    public private(set) var supportedPIDs: Set<Int> = []
    public private(set) var protocolNumber: String?
    public private(set) var snapshot = VehicleSnapshot()
    public private(set) var freshness = Freshness()
    public private(set) var mode22: Mode22Session?

    public init(channel: any DiagChannel, vehicle: Vehicle = Vehicle()) {
        self.channel = channel
        self.vehicle = vehicle
    }

    public func setVehicle(_ vehicle: Vehicle) {
        self.vehicle = vehicle
        mode22 = nil
    }

    /// The raw Mode 22 screen polls every DID.
    public func setMode22ForceAll(_ on: Bool) { mode22ForceAll = on }

    private func locked<T: Sendable>(_ body: () async throws -> T) async rethrows -> T {
        await lock.acquire()
        do {
            let result = try await body()
            await lock.release()
            return result
        } catch {
            await lock.release()
            throw error
        }
    }

    private func send(_ command: String, _ timeout: TimeInterval) async throws -> String {
        try await channel.request(.functional, hexBytes(command), timeout: timeout).text
    }

    /// Reads supported PIDs and the bus protocol. The adapter must already be initialized.
    public func prepare() async {
        await locked {
            var merged = Set<Int>()
            for page in [0x00, 0x20, 0x40] {
                let command = ELM327Commands.mode01(page)
                guard let raw = try? await send(command, 2),
                      case .value(let bytes) = OBDFrameParser.parse(raw, expectedPID: page, byteCount: 4, sentCommand: command)
                else { break }
                merged.formUnion(OBDPIDCatalog.parseSupportedBitmask(bytes, base: page))
            }
            supportedPIDs = merged
            if let elm = channel.elm {
                protocolNumber = parseProtocol((try? await elm.writeAndRead("ATDPN", timeout: 1.5)) ?? "")
            } else {
                protocolNumber = "6"
            }
            scheduler = PollScheduler()
            freshness.reset()
            mode22 = nil
        }
    }

    /// One poll cycle. Returns only what this cycle actually read.
    @discardableResult
    public func pollOnce(forceAll: Bool = false) async throws -> [MetricKey: Double] {
        try await locked {
            var patch: [MetricKey: Double] = [:]
            let now = Date().timeIntervalSince1970 * 1000
            for number in scheduler.next(now: now, forceAll: forceAll, supported: supportedPIDs) {
                guard let def = OBDPIDCatalog.pid(for: number), let key = OBDPIDCatalog.metricKey(for: number) else { continue }
                let command = ELM327Commands.mode01(number)
                do {
                    let raw = try await send(command, 2)
                    if case .value(let bytes) = OBDFrameParser.parse(raw, expectedPID: number, byteCount: def.byteCount, sentCommand: command),
                       let value = def.parse(bytes) {
                        patch[key] = value
                    }
                } catch LinkError.disconnected {
                    throw LinkError.disconnected
                } catch {
                    // skip this PID this cycle
                }
            }
            patch.merge(await mode22Patch()) { _, new in new }
            freshness.markRead(patch.keys, now: now)
            snapshot.apply(patch)
            snapshot.timestamp = now
            return patch
        }
    }

    private func mode22Patch() async -> [MetricKey: Double] {
        let defs = Mode22.defs(pidPack: vehicle.mode22Platform)
        if defs.isEmpty { return [:] }
        let session = mode22 ?? Mode22Session(key: vehicle.mode22Platform)
        mode22 = session
        return await session.step(channel, defs: defs, plan: Mode22.addressingPlan(vehicle.mode22Addressing),
                                  options: .init(protocolNumber: protocolNumber, forceAll: mode22ForceAll))
    }

    /// One Mode 01 PID, for high-rate sampling. Nil when this read gave no value; throws on disconnect.
    public func readPID(_ number: Int) async throws -> Double? {
        try await locked {
            guard let def = OBDPIDCatalog.pid(for: number) else { return nil }
            let command = ELM327Commands.mode01(number)
            do {
                let raw = try await send(command, 2)
                guard case .value(let bytes) = OBDFrameParser.parse(raw, expectedPID: number, byteCount: def.byteCount, sentCommand: command) else { return nil }
                return def.parse(bytes)
            } catch LinkError.disconnected {
                throw LinkError.disconnected
            } catch {
                return nil
            }
        }
    }

    /// Polls until `stop()` or disconnect. The stream finishes then.
    public func start() -> AsyncStream<VehicleSnapshot> {
        polling?.cancel()
        let (stream, output) = AsyncStream.makeStream(of: VehicleSnapshot.self, bufferingPolicy: .bufferingNewest(1))
        polling = Task {
            var first = true
            while !Task.isCancelled {
                do { try await pollOnce(forceAll: first) } catch { break }
                first = false
                output.yield(snapshot)
                try? await Task.sleep(for: .milliseconds(Int(PollScheduler.fastIntervalMs)))
            }
            output.finish()
        }
        return stream
    }

    public func stop() {
        polling?.cancel()
        polling = nil
    }

    /// Mode 09 PID 02.
    public func readVIN() async -> String? {
        await locked { (try? await send("0902", 4)).flatMap(OBDFrameParser.parseVIN) }
    }

    /// Mode 01 PID 01.
    public func readReadiness() async -> ReadinessStatus? {
        await locked { await readinessUnlocked() }
    }

    private func readinessUnlocked() async -> ReadinessStatus? {
        let command = ELM327Commands.mode01(0x01)
        guard let raw = try? await send(command, 3),
              case .value(let bytes) = OBDFrameParser.parse(raw, expectedPID: 0x01, byteCount: 4, sentCommand: command)
        else { return nil }
        return Readiness.parse(bytes)
    }

    /// Mode 03 / 07 / 0A. A failed read is reported as such, never as "no codes".
    public func readDTCs(_ service: DTCStatus) async -> DTCReadResult {
        await locked {
            let command = switch service {
            case .stored: ELM327Commands.readDTCs
            case .pending: ELM327Commands.readPendingDTCs
            case .permanent: ELM327Commands.readPermanentDTCs
            }
            func read() async -> DTCReadResult {
                guard let raw = try? await send(command, 4) else { return .failed(.noData) }
                return OBDFrameParser.parseDTCReply(raw, service: service, bus: busKind(protocolNumber), sentCommand: command)
            }
            let first = await read()
            guard service == .stored, case .ok(let codes, _) = first, !codes.isEmpty else { return first }
            // PID 01 counts stored codes; if it says none while 03 listed some, ask again.
            if let r = await readinessUnlocked(), r.dtcCount == 0, !r.milOn { return await read() }
            return first
        }
    }

    /// Mode 04: erases codes and resets readiness monitors. Requires explicit confirmation.
    public func clearDTCs(confirmed: Bool) async throws {
        guard confirmed else { throw DiagnosticConfirmationRequired(operation: "clearDTCs") }
        try await locked {
            let reply = try await channel.request(.functional, [0x04], timeout: 5)
            guard reply.payloads.contains(where: { $0.first == 0x44 }) else { throw ObdError.clearRefused(reply.text) }
        }
    }

    /// Mode 02: the ECU's snapshot from when the fault set.
    public func readFreezeFrame() async -> FreezeFrameValues? {
        await locked {
            var values = FreezeFrameValues()
            for entry in FreezeFrame.pids {
                // One unsupported PID must not abandon the rest of the frame.
                guard let raw = try? await send(FreezeFrame.command(pid: entry.pid), 2.5),
                      let bytes = FreezeFrame.extractBytes(raw, pid: entry.pid, byteCount: entry.byteCount) else { continue }
                entry.apply(bytes, &values)
            }
            return values.hasAnyValue ? values : nil
        }
    }
}
