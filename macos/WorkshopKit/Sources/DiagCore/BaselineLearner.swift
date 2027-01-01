import Foundation

/// Online Welford mean/variance + 128-bin histogram for P50/P95. In memory; `metrics` is the persistable state.
public final class BaselineLearner {
    public struct Metric: Sendable, Codable {
        public var count = 0
        public var mean = 0.0
        public var m2 = 0.0
        public var p50 = 0.0
        public var p95 = 0.0
        public var lastUpdated: Double
        public var isMature = false
        public var bins = [Int](repeating: 0, count: 128)
    }

    private static let binCount = 128
    private static let halfLifeDays = 60.0
    public var metrics: [String: Metric]

    public init(metrics: [String: Metric] = [:]) { self.metrics = metrics }

    private static func key(_ key: String, _ bucket: String) -> String { bucket.isEmpty ? key : "\(key)|\(bucket)" }

    public func observe(_ key: String, value: Double, bucket: String = "", minSamples: Int = 60,
                        range: ClosedRange<Double> = -50...200, now: Double) {
        let ck = Self.key(key, bucket)
        var m = metrics[ck] ?? Metric(lastUpdated: now)
        let ageDays = (now - m.lastUpdated) / 86_400_000
        if ageDays > 1 && m.count > 0 {
            let weight = pow(0.5, ageDays / Self.halfLifeDays)
            if weight < 0.99 {
                m.m2 *= weight
                m.count = max(1, Int((Double(m.count) * weight).rounded()))
            }
        }
        m.count += 1
        let delta = value - m.mean
        m.mean += delta / Double(m.count)
        m.m2 += delta * (value - m.mean)
        m.lastUpdated = now

        let lo = range.lowerBound, span = range.upperBound - range.lowerBound
        let clamped = min(max(value, lo), range.upperBound)
        let idx = min(Self.binCount - 1, max(0, Int((clamped - lo) / span * Double(Self.binCount))))
        m.bins[idx] += 1

        let total = Double(m.bins.reduce(0, +))
        func valueAt(_ q: Double) -> Double {
            var acc = 0.0
            for (i, n) in m.bins.enumerated() {
                acc += Double(n)
                if acc >= total * q { return lo + (Double(i) + 0.5) / Double(Self.binCount) * span }
            }
            return range.upperBound
        }
        m.p50 = valueAt(0.5)
        m.p95 = valueAt(0.95)
        m.isMature = m.count >= minSamples
        metrics[ck] = m
    }

    public func snapshot(_ key: String, bucket: String = "") -> Metric? { metrics[Self.key(key, bucket)] }

    public func reset(keyPrefix: String? = nil) {
        metrics = metrics.filter { entry in keyPrefix.map { !entry.key.hasPrefix($0) } ?? false }
    }
}
