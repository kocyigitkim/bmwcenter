import Foundation

/// Tiered Mode 01 scheduler: only a few PIDs per cycle, overflow deferred rather than skipped.
public struct PollScheduler: Sendable {
    private struct Tier: Sendable {
        let pids: [Int]
        let intervalMs: Double
        var lastAt = 0.0
    }

    public static let fastIntervalMs = 200.0
    public static let maxPIDsPerCycle = 6
    private static let initial: [Tier] = [
        Tier(pids: [0x0c, 0x0d, 0x5e, 0x10, 0x0b, 0x0f], intervalMs: fastIntervalMs),
        Tier(pids: [0x05, 0x11, 0x04, 0x2f, 0x42], intervalMs: 1000),
        Tier(pids: [0x33, 0x46, 0x5c, 0x49, 0x0e, 0x3c, 0x06, 0x07, 0x21, 0x31], intervalMs: 5000),
        Tier(pids: [0x08, 0x09, 0x0a, 0x23, 0x1f, 0x2c, 0x45], intervalMs: 30_000),
    ]
    private var tiers = initial
    private var deferred: [Int] = []

    public init() {}

    public mutating func due(now: Double, forceAll: Bool, supported: Set<Int>) -> [Int] {
        var due = deferred
        deferred = []
        for i in tiers.indices where forceAll || now - tiers[i].lastAt >= tiers[i].intervalMs {
            due += tiers[i].pids.filter { supported.isEmpty || supported.contains($0) }
            tiers[i].lastAt = now
        }
        var seen = Set<Int>()
        return due.filter { seen.insert($0).inserted }
    }

    /// The PIDs to query this cycle; the rest waits for the next one.
    public mutating func next(now: Double, forceAll: Bool, supported: Set<Int>) -> [Int] {
        let all = due(now: now, forceAll: forceAll, supported: supported)
        deferred += all.dropFirst(Self.maxPIDsPerCycle)
        return Array(all.prefix(Self.maxPIDsPerCycle))
    }
}
