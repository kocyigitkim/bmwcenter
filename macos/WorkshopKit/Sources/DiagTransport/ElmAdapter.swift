import DiagCore
import Foundation

/// ELM327 protocol over a ByteLink: one command at a time, replies end at the `>` prompt.
public actor ElmAdapter: ElmIO {
    private let link: any ByteLink
    private let lock = AsyncLock()
    private var reader: Task<Void, Never>?
    private var buffer = ""
    private var pending: CheckedContinuation<String, Error>?
    private var generation = 0
    private var isOpen = false
    public private(set) var identity: AdapterIdentity?

    private let log: SessionLog?

    /// `log` records every command, including the init sequence.
    public init(link: any ByteLink, log: SessionLog? = nil) {
        self.link = link
        self.log = log
    }

    /// Opens the link, runs the init sequence and identifies the adapter.
    @discardableResult
    public func connect() async throws -> AdapterIdentity {
        let stream = try await link.open()
        isOpen = true
        reader = Task { [weak self] in
            for await data in stream { await self?.received(data) }
            await self?.dropped()
        }
        do {
            try await initialize()
            let ati = Self.clean(try await writeAndRead("ATI", timeout: 2))
            let sti = Self.clean((try? await writeAndRead("STI", timeout: 2)) ?? "")
            let identity = AdapterIdentity(ati: ati, sti: sti.isEmpty || sti.contains("?") ? nil : sti,
                                           voltage: await readVoltage(), name: await link.name)
            self.identity = identity
            return identity
        } catch {
            await disconnect()
            throw error
        }
    }

    public func disconnect() async {
        reader?.cancel()
        await link.close()
        dropped()
    }

    /// ATRV: voltage at the OBD port.
    public func readVoltage() async -> Double? {
        guard let raw = try? await writeAndRead("ATRV", timeout: 2) else { return nil }
        return Double(Self.clean(raw).uppercased().replacingOccurrences(of: "V", with: ""))
    }

    private func initialize() async throws {
        // ATE0 is required; ATZ is heavy on some adapters and a failed 0100 must not abort the session.
        for step in ELM327Commands.initSequence {
            let required = step.command == ELM327Commands.echoOff
            let timeout: TimeInterval = step.command == ELM327Commands.reset ? 5 : step.command.hasPrefix("AT") ? 3 : 10
            var ok = false
            for _ in 0..<(required ? 3 : 2) where !ok {
                do {
                    _ = try await writeAndRead(step.command, timeout: timeout)
                    ok = true
                } catch LinkError.timeout {
                    try await Task.sleep(for: .milliseconds(250))
                }
            }
            if required && !ok { throw LinkError.timeout }
            try await Task.sleep(for: .milliseconds(step.delayAfterMs))
        }
    }

    public func writeAndRead(_ command: String, timeout: TimeInterval) async throws -> String {
        await lock.acquire()
        do {
            let reply = try await exchange(command, timeout: timeout)
            await log?.append(command, response: reply)
            await lock.release()
            return reply
        } catch {
            await log?.append(command, response: nil, error: "\(error)")
            await lock.release()
            throw error
        }
    }

    private func exchange(_ command: String, timeout: TimeInterval) async throws -> String {
        guard isOpen else { throw LinkError.disconnected }
        let ending = await link.lineEnding
        buffer = ""
        generation += 1
        let current = generation
        let data = Data((command + ending).utf8)
        return try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            Task {
                do { try await link.write(data) } catch { finish(.failure(error), generation: current) }
            }
            Task {
                try? await Task.sleep(for: .seconds(timeout))
                finish(.failure(LinkError.timeout), generation: current)
            }
        }
    }

    private func finish(_ result: Result<String, Error>, generation: Int) {
        guard generation == self.generation, let continuation = pending else { return }
        pending = nil
        continuation.resume(with: result)
    }

    private func received(_ data: Data) {
        // Some clones pad with NULs.
        buffer += String(decoding: data.filter { $0 != 0 }, as: UTF8.self)
        // Only the prompt ends a reply.
        guard let end = buffer.firstIndex(of: ">") else { return }
        let reply = String(buffer[...end])
        buffer = ""
        finish(.success(reply), generation: generation)
    }

    private func dropped() {
        isOpen = false
        finish(.failure(LinkError.disconnected), generation: generation)
    }

    private static func clean(_ raw: String) -> String {
        raw.replacingOccurrences(of: ">", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
