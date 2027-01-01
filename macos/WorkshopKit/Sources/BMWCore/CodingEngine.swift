import CryptoKit
import DiagTransport
import Foundation

public struct CodingChange: Sendable, Equatable, Identifiable {
    public let ecu: UInt8
    public let did: UInt16
    public let old: [UInt8]
    public let new: [UInt8]
    let routine: UInt16?
    public var id: String { "\(ecu)/\(did)" }
    public var changedOffsets: [Int] { old.indices.filter { old[$0] != new[$0] } }
}

/// Result of the dry run. Only CodingEngine can build one, and only after a verified backup.
public struct CodingPlan: Sendable, Equatable {
    public let changes: [CodingChange]
    /// Recipe entries behind the changes.
    public let entries: [Recipe.Entry]
    public let backup: URL
}

public enum CodingError: Error, Equatable, Sendable {
    case locked([CodingLock])
    case denied(String)
    case notInRecipe
    case versionMismatch
    case unknownValue
    case nothingToChange
    case backupFailed(String)
    case backupMismatch(String)
    case notConfirmed
    /// The car changed since the dry run.
    case stale
    case securityAccessUnavailable
    /// The write failed and the old data is back, verified.
    case rolledBack(String)
    /// The old data could not be restored or verified; use the backup.
    case rollbackFailed(backup: URL, String)
}

/// The only write path: locks, verified backup, dry run, confirmation, 0x2E (+0x31), read back, rollback.
public struct CodingEngine: Sendable {
    private let channel: any DiagChannel
    private let host: String?
    private let capabilities: TransportCapabilities
    private let recipe: Recipe
    private let security: (any SecurityAccessProvider)?
    private let recipeVerified: @Sendable (Recipe.Entry) -> Bool
    private let persist: @Sendable (Data, String) throws -> URL
    private let timeout: TimeInterval

    /// `persist` stores backup data for a VIN with its `.sha256` sidecar and returns the file.
    public init(channel: any DiagChannel, host: String?, capabilities: TransportCapabilities, recipe: Recipe,
                security: (any SecurityAccessProvider)? = nil, timeout: TimeInterval = 2,
                recipeVerified: @escaping @Sendable (Recipe.Entry) -> Bool = { _ in false },
                persist: @escaping @Sendable (Data, String) throws -> URL) {
        self.channel = channel
        self.host = host
        self.capabilities = capabilities
        self.recipe = recipe
        self.security = security
        self.timeout = timeout
        self.recipeVerified = recipeVerified
        self.persist = persist
    }

    private var scanner: ModuleScanner { ModuleScanner(channel: channel, timeout: timeout) }
    private func client(_ ecu: UInt8) -> UdsClient { UdsClient(channel: channel, ecu: ecu, timeout: timeout) }

    /// Control module voltage (OBD 0x42); nil when the engine ECU is silent.
    private func voltage() async -> Double? {
        let reply = try? await channel.request(.engine, [0x01, 0x42], timeout: timeout)
        guard let b = reply?.payloads.first(where: { $0.count >= 4 && $0.starts(with: [0x41, 0x42]) }) else { return nil }
        return Double(Int(b[2]) << 8 | Int(b[3])) / 1000
    }

    /// Throws when any lock applies; returns the car's own VIN.
    private func preflight(_ entries: [Recipe.Entry]) async throws -> String {
        for entry in entries {
            guard recipe.entries.contains(entry) else { throw CodingError.notInRecipe }
            if let reason = CodingDenyList.reason(entry) { throw CodingError.denied(reason) }
        }
        let simulator = await SimulatorIdentity.matches(channel: channel, host: host, timeout: timeout)
        let vin = (try? await client(SimulatorIdentity.gateway).readData(BMWDID.vin)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        let locks = CodingLock.evaluate(simulator: simulator, recipeVerified: entries.allSatisfy(recipeVerified),
                                        capabilities: capabilities, vin: vin, voltage: await voltage())
        if !locks.isEmpty { throw CodingError.locked(locks) }
        return vin
    }

    private func fullBackup(_ vin: String) async throws -> (backup: CodingBackup, url: URL) {
        var extra: [UInt8: Set<UInt16>] = [:]
        for e in recipe.entries { extra[e.ecuAddress, default: []].insert(e.didNumber) }
        let backup = try await scanner.backup(vin: vin, extra: extra)
        // Never write on top of a partial backup.
        guard backup.modules.allSatisfy({ $0.failed?.isEmpty ?? true }) else { throw CodingError.backupFailed("some DIDs did not answer") }
        do {
            let data = try JSONEncoder().encode(backup)
            let url = try persist(data, vin)
            guard Self.verified(url) == data else { throw CodingError.backupFailed("SHA256 verification failed") }
            return (backup, url)
        } catch let error as CodingError {
            throw error
        } catch {
            throw CodingError.backupFailed("\(error)")
        }
    }

    /// The file's bytes, only when they match the sidecar.
    private static func verified(_ url: URL) -> Data? {
        guard let data = try? Data(contentsOf: url),
              let sidecar = try? String(contentsOf: url.appendingPathExtension("sha256"), encoding: .utf8),
              sidecar.split(separator: " ").first.map(String.init) == SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined()
        else { return nil }
        return data
    }

    private func svk(_ ecu: UInt8) async throws -> [SVKEntry] {
        SVKEntry.parse(try await scanner.read(ecu, BMWDID.svk) ?? [])
    }

    /// Dry run of one recipe value. Writes nothing.
    public func plan(_ entry: Recipe.Entry, value: Recipe.Value) async throws -> CodingPlan {
        guard recipe.entries.contains(entry) else { throw CodingError.notInRecipe }
        guard entry.values.contains(value) else { throw CodingError.unknownValue }
        let vin = try await preflight([entry])
        guard entry.matches(try await svk(entry.ecuAddress)) else { throw CodingError.versionMismatch }
        let (backup, url) = try await fullBackup(vin)
        guard let old = block(backup, entry.ecuAddress, entry.didNumber), let current = entry.current(in: old),
              let mask = Self.bytes(entry.mask), let bits = Self.bytes(value.value)
        else { throw CodingError.backupFailed("the block to change is not in the backup") }
        if current == bits { throw CodingError.nothingToChange }
        var new = old
        for i in mask.indices { new[entry.offset + i] = new[entry.offset + i] & ~mask[i] | bits[i] }
        let change = CodingChange(ecu: entry.ecuAddress, did: entry.didNumber, old: old, new: new, routine: routine(entry))
        return CodingPlan(changes: [change], entries: [entry], backup: url)
    }

    /// Dry run of putting back the recipe DIDs of a backup file. Writes nothing.
    public func restorePlan(from file: URL) async throws -> CodingPlan {
        guard let data = Self.verified(file), let source = try? JSONDecoder().decode(CodingBackup.self, from: data)
        else { throw CodingError.backupMismatch("SHA256 or format check failed") }
        let allowed = recipe.entries.filter { CodingDenyList.reason($0) == nil }
        let vin = try await preflight(allowed)
        guard source.vin == vin else { throw CodingError.backupMismatch("backup belongs to another VIN") }
        let (backup, url) = try await fullBackup(vin)
        var changes: [CodingChange] = [], used: [Recipe.Entry] = []
        for entry in allowed {
            let ecu = entry.ecuAddress, did = entry.didNumber
            guard let wanted = block(source, ecu, did), let old = block(backup, ecu, did), wanted != old else { continue }
            guard entry.matches(try await svk(ecu)) else { throw CodingError.versionMismatch }
            guard wanted.count == old.count else { throw CodingError.backupMismatch("block length differs") }
            used.append(entry)
            if !changes.contains(where: { $0.ecu == ecu && $0.did == did }) {
                changes.append(CodingChange(ecu: ecu, did: did, old: old, new: wanted, routine: routine(entry)))
            }
        }
        if changes.isEmpty { throw CodingError.nothingToChange }
        return CodingPlan(changes: changes, entries: used, backup: url)
    }

    /// Writes a planned change. Runs to the end even if the caller is cancelled.
    public func execute(_ plan: CodingPlan, confirmed: Bool) async throws {
        guard confirmed else { throw CodingError.notConfirmed }
        try await Task { try await write(plan) }.value
    }

    private func write(_ plan: CodingPlan) async throws {
        _ = try await preflight(plan.entries)
        guard Self.verified(plan.backup) != nil else { throw CodingError.backupFailed("backup file changed") }
        for c in plan.changes where try await client(c.ecu).readData(c.did) != c.old { throw CodingError.stale }
        var touched: [CodingChange] = []
        do {
            for c in plan.changes {
                try await client(c.ecu).startSession(.extended)
                touched.append(c)
                try await put(c, c.new)
            }
        } catch {
            for c in touched.reversed() {
                do {
                    try await client(c.ecu).startSession(.extended)
                    // A refused write leaves the old data; do not write again then.
                    if try await client(c.ecu).readData(c.did) != c.old { try await put(c, c.old) }
                } catch let failure {
                    throw CodingError.rollbackFailed(backup: plan.backup, "\(error); rollback: \(failure)")
                }
            }
            if let error = error as? CodingError, error == .securityAccessUnavailable { throw error }
            throw CodingError.rolledBack("\(error)")
        }
        for c in plan.changes { try? await client(c.ecu).startSession(.standard) }
    }

    private struct ReadBackMismatch: Error {}

    /// 0x2E (unlocking with 0x27 only when asked), optional 0x31, read back.
    private func put(_ c: CodingChange, _ data: [UInt8]) async throws {
        let ecu = client(c.ecu)
        do {
            try await ecu.writeData(c.did, data)
        } catch UdsError.negative(_, let code) where code.rawValue == 0x33 {
            guard let security else { throw CodingError.securityAccessUnavailable }
            try await ecu.securityAccess(provider: security)
            try await ecu.writeData(c.did, data)
        }
        if let routine = c.routine { try await ecu.routine(.start, routine) }
        guard try await ecu.readData(c.did) == data else { throw ReadBackMismatch() }
    }

    private func routine(_ entry: Recipe.Entry) -> UInt16? { entry.routine.flatMap { UInt16($0, radix: 16) } }

    private func block(_ backup: CodingBackup, _ ecu: UInt8, _ did: UInt16) -> [UInt8]? {
        backup.modules.first { $0.address == String(format: "%02X", ecu) }?.blocks[String(format: "%04X", did)].flatMap(Self.bytes)
    }

    private static func bytes(_ hex: String) -> [UInt8]? {
        let c = Array(hex)
        guard c.count % 2 == 0 else { return nil }
        let out = stride(from: 0, to: c.count, by: 2).compactMap { UInt8(String(c[$0...$0 + 1]), radix: 16) }
        return out.count == c.count / 2 ? out : nil
    }
}
