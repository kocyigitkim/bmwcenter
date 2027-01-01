import CryptoKit
import DiagTransport
import Foundation

public struct FlashRegion: Sendable, Equatable {
    public let address: UInt32, size: UInt32
    /// 2501 reply: count u8, then count x (address u32, size u32). Simulator layout; the real one is unverified.
    public static func parseSegments(_ b: [UInt8]) -> [FlashRegion] {
        guard let n = b.first, b.count >= 1 + Int(n) * 8 else { return [] }
        func u32(_ i: Int) -> UInt32 { b[i..<i + 4].reduce(0) { $0 << 8 | UInt32($1) } }
        return (0..<Int(n)).map { FlashRegion(address: u32(1 + $0 * 8), size: u32(5 + $0 * 8)) }
    }
}

public enum FlashLock: Sendable, Equatable { case notSimulator, noFlashMarker, adapter, lowVoltage(Double), noRegion, incompatibleImage(String) }

public enum FlashError: Error, Equatable, Sendable {
    case locked([FlashLock]), backupFailed(String), sizeMismatch, securityAccessUnavailable
    case negative(step: String, nrc: UInt8), noResponse(step: String), checkFailed, verifyMismatch, notConfirmed
    case interrupted(backup: URL, step: String)
}

public enum FlashStep: Sendable { case preflight, backup(Int, Int), session, erase, download(Int, Int), exit, checkMemory, dependencies, reset, verify(Int, Int), done }

public struct FlashPlan: Sendable {
    public let ecu: UInt8
    public let region: FlashRegion
    public let image: [UInt8]
    public let imageSHA: String
    public let backup: URL
    public let backupSHA: String
    public let before: [SVKEntry]
    public let changed: [ByteRange]
}

/// Flashing for the simulator only. The only senders sit behind `clear`, which needs the simulator identity,
/// the flash marker, a flash-capable adapter, voltage and a region. No 0x27, no seed/key, no override.
public struct FlashEngine: Sendable {
    public static let marker = Array("ECUSIM-FLASH".utf8)
    public static let minimumVoltage = 13.0

    private let channel: any DiagChannel
    private let host: String?
    private let capabilities: TransportCapabilities
    private let timeout: TimeInterval
    private let persist: @Sendable (Data, String) throws -> URL

    /// Proof that preflight passed; only `clear` creates one.
    private struct Cleared { let ecu: UInt8; let region: FlashRegion }

    public init(channel: any DiagChannel, host: String?, capabilities: TransportCapabilities, timeout: TimeInterval = 2,
                persist: @escaping @Sendable (Data, String) throws -> URL) {
        (self.channel, self.host, self.capabilities, self.timeout, self.persist) = (channel, host, capabilities, timeout, persist)
    }

    private func sha(_ b: some DataProtocol) -> String { SHA256.hash(data: b).map { String(format: "%02x", $0) }.joined() }
    private func be(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8(truncatingIfNeeded: v >> (24 - 8 * $0)) } }

    private func voltage() async -> Double? {
        let reply = try? await channel.request(.engine, [0x01, 0x42], timeout: timeout)
        guard let b = reply?.payloads.first(where: { $0.count >= 4 && $0.starts(with: [0x41, 0x42]) }) else { return nil }
        return Double(Int(b[2]) << 8 | Int(b[3])) / 1000
    }

    /// Gates, in order: 1 simulator identity (loopback host, 0xFDEC marker, simulator VIN), 2 target 22 FDED == ECUSIM-FLASH,
    /// 3 adapter allows coding writes, 4 OBD 0x42 voltage >= 13.0 V, 5 22 2501 gives a region. The first failure throws.
    private func clear(_ ecu: UInt8) async throws -> Cleared {
        guard await SimulatorIdentity.matches(channel: channel, host: host, timeout: timeout) else { throw FlashError.locked([.notSimulator]) }
        let client = UdsClient(channel: channel, ecu: ecu, timeout: timeout)
        guard (try? await client.readData(0xFDED)) == Self.marker else { throw FlashError.locked([.noFlashMarker]) }
        guard capabilities.codingWrite != .no, capabilities.codingWrite != .forbidden else { throw FlashError.locked([.adapter]) }
        let volts = await voltage() ?? 0
        guard volts >= Self.minimumVoltage else { throw FlashError.locked([.lowVoltage(volts)]) }
        guard let region = (try? await client.readData(0x2501)).flatMap({ FlashRegion.parseSegments($0).first }) else { throw FlashError.locked([.noRegion]) }
        return Cleared(ecu: ecu, region: region)
    }

    public func preflight(_ ecu: UInt8) async throws -> FlashRegion { try await clear(ecu).region }

    /// Own sender (waits out 0x78); `echo` request bytes after the SID are repeated by the positive reply.
    private func send(_ g: Cleared, _ req: [UInt8], echo: Int, step: String) async throws -> [UInt8] {
        let replies = try await channel.request(.module(g.ecu), req, timeout: timeout).payloads
        let expected = [req[0] + 0x40] + req.dropFirst().prefix(echo)
        if let ok = replies.first(where: { $0.starts(with: expected) }) { return Array(ok.dropFirst(expected.count)) }
        if let no = replies.last(where: { $0.count >= 3 && $0[0] == 0x7F && $0[1] == req[0] && $0[2] != 0x78 }) {
            throw no[2] == 0x33 ? FlashError.securityAccessUnavailable : FlashError.negative(step: step, nrc: no[2])
        }
        throw FlashError.noResponse(step: step)
    }

    private func upload(_ g: Cleared, progress: @Sendable (FlashStep) -> Void) async throws -> [UInt8] {
        _ = try await send(g, [0x10, 0x03], echo: 1, step: "session")
        _ = try await send(g, [0x35, 0x00, 0x44] + be(g.region.address) + be(g.region.size), echo: 0, step: "upload")
        var out: [UInt8] = [], counter: UInt8 = 1
        let total = Int(g.region.size)
        while out.count < total {
            let block = try await send(g, [0x36, counter], echo: 1, step: "upload")
            guard !block.isEmpty else { throw FlashError.noResponse(step: "upload") }
            out += block
            counter &+= 1
            progress(.backup(min(out.count, total), total))
        }
        _ = try await send(g, [0x37], echo: 0, step: "exit")
        return Array(out.prefix(total))
    }

    /// Full read-back of the region, saved with a verified SHA256 sidecar.
    public func readFlash(_ ecu: UInt8) async throws -> (data: [UInt8], url: URL) {
        let g = try await clear(ecu)
        let data = try await upload(g, progress: { _ in })
        return (data, try save(data, ecu))
    }

    private func save(_ data: [UInt8], _ ecu: UInt8) throws -> URL {
        do {
            let url = try persist(Data(data), String(format: "flash-%02X.bin", ecu))
            guard try Data(contentsOf: url) == Data(data) else { throw FlashError.backupFailed("verification failed") }
            return url
        } catch let e as FlashError { throw e } catch { throw FlashError.backupFailed("\(error)") }
    }

    /// Dry run: gates, size and header check, full backup, differences. Writes nothing to the ECU.
    public func plan(_ ecu: UInt8, image: [UInt8]) async throws -> FlashPlan {
        let g = try await clear(ecu)
        guard image.count == Int(g.region.size) else { throw FlashError.sizeMismatch }
        guard image.starts(with: Array("SIMDME01".utf8)) else { throw FlashError.locked([.incompatibleImage("header")]) }
        let before = SVKEntry.parse((try? await UdsClient(channel: channel, ecu: ecu, timeout: timeout).readData(BMWDID.svk)) ?? [])
        let (data, url) = try await readFlash(ecu)
        return FlashPlan(ecu: ecu, region: g.region, image: image, imageSHA: sha(image), backup: url, backupSHA: sha(data), before: before,
                         changed: ByteRange.between(data, image))
    }

    /// Runs to the end even if the caller is cancelled.
    public func execute(_ plan: FlashPlan, confirmed: Bool, progress: @escaping @Sendable (FlashStep) -> Void) async throws {
        guard confirmed else { throw FlashError.notConfirmed }
        try await Task { try await run(plan, plan.image, checkStale: true, progress: progress) }.value
    }

    /// Writes the backup image back (no new backup).
    public func recover(_ plan: FlashPlan) async throws {
        guard let data = try? Data(contentsOf: plan.backup), sha(data) == plan.backupSHA else { throw FlashError.backupFailed("backup file check failed") }
        try await Task { try await run(plan, Array(data), checkStale: false, progress: { _ in }) }.value
    }

    private func run(_ plan: FlashPlan, _ image: [UInt8], checkStale: Bool, progress: @Sendable (FlashStep) -> Void) async throws {
        progress(.preflight)
        let g = try await clear(plan.ecu)
        guard g.region == plan.region, image.count == Int(g.region.size) else { throw FlashError.sizeMismatch }
        if checkStale {
            guard let file = try? Data(contentsOf: plan.backup), sha(file) == plan.backupSHA else { throw FlashError.backupFailed("backup file check failed") }
            guard try await upload(g, progress: { _ in }) == Array(file) else { throw FlashError.backupFailed("flash changed since the backup") }
        }
        var step = "session", erased = false
        do {
            progress(.session)
            _ = try await send(g, [0x10, 0x03], echo: 1, step: step)
            step = "preconditions"; _ = try await send(g, [0x31, 0x01, 0x02, 0x03], echo: 3, step: step)
            step = "session"; _ = try await send(g, [0x10, 0x02], echo: 1, step: step)
            let range = be(g.region.address) + be(g.region.size)
            progress(.erase); step = "erase"
            erased = true
            _ = try await send(g, [0x31, 0x01, 0xFF, 0x00, 0x44] + range, echo: 3, step: step)
            step = "download"
            let reply = try await send(g, [0x34, 0x00, 0x44] + range, echo: 0, step: step)
            guard reply.count >= 3 else { throw FlashError.noResponse(step: step) }
            let chunk = max(1, (Int(reply[1]) << 8 | Int(reply[2])) - 2)
            let blocks = (image.count + chunk - 1) / chunk
            var counter: UInt8 = 1
            for i in 0..<blocks {
                _ = try await send(g, [0x36, counter] + image[i * chunk..<min(image.count, (i + 1) * chunk)], echo: 1, step: step)
                counter &+= 1
                progress(.download(i + 1, blocks))
            }
            progress(.exit); step = "exit"; _ = try await send(g, [0x37], echo: 0, step: step)
            progress(.checkMemory); step = "checkMemory"
            guard try await send(g, [0x31, 0x01, 0x02, 0x02] + be(CRC32.of(image)), echo: 3, step: step).first == 0 else { throw FlashError.checkFailed }
            progress(.dependencies); step = "dependencies"
            guard try await send(g, [0x31, 0x01, 0xFF, 0x01], echo: 3, step: step).first == 0 else { throw FlashError.checkFailed }
            progress(.reset); step = "reset"
            _ = try await send(g, [0x11, 0x01], echo: 1, step: step)
            try await Task.sleep(nanoseconds: 1_000_000_000)
        } catch FlashError.checkFailed {
            throw FlashError.checkFailed
        } catch {
            throw erased ? FlashError.interrupted(backup: plan.backup, step: step) : error
        }
        progress(.verify(0, 1))
        guard try await upload(g, progress: { _ in }) == image else { throw FlashError.verifyMismatch }
        progress(.verify(1, 1)); progress(.done)
    }
}
