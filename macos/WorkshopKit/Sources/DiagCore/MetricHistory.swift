/// Short-term history of live metrics, kept in memory.
public struct MetricSample: Sendable, Equatable, Codable {
    public var t: Double
    public var value: Double
    public init(t: Double, value: Double) { self.t = t; self.value = value }
}

public struct MetricSeries: Sendable, Equatable {
    public var key: MetricKey
    public var samples: [MetricSample]
    public var min, max, avg, first, last: Double
}

public struct MetricRingBuffer: Sendable {
    public let capacity: Int
    /// Samples closer together than this are dropped.
    public let minIntervalMs: Double
    private var storage: [MetricSample] = []
    private var start = 0

    public init(capacity: Int, minIntervalMs: Double) {
        self.capacity = capacity
        self.minIntervalMs = minIntervalMs
    }

    public var size: Int { storage.count }

    /// Returns whether the sample was kept.
    @discardableResult
    public mutating func record(_ t: Double, _ value: Double) -> Bool {
        guard value.isFinite else { return false }
        if !storage.isEmpty {
            let lastT = storage[(start + storage.count - 1) % storage.count].t
            // A clock step backwards would put the chart out of order.
            if t < lastT || t - lastT < minIntervalMs { return false }
        }
        if storage.count < capacity {
            storage.append(MetricSample(t: t, value: value))
        } else {
            storage[start] = MetricSample(t: t, value: value)
            start = (start + 1) % capacity
        }
        return true
    }

    public var samples: [MetricSample] { Array(storage[start...]) + Array(storage[..<start]) }

    public mutating func clear() {
        storage = []
        start = 0
    }
}

public struct MetricHistory: Sendable {
    public static let defaultCapacity = 1800
    public static let defaultMinIntervalMs = 1000.0
    private let capacity: Int
    private let minIntervalMs: Double
    private var buffers: [MetricKey: MetricRingBuffer] = [:]
    private var order: [MetricKey] = []

    public init(capacity: Int = MetricHistory.defaultCapacity, minIntervalMs: Double = MetricHistory.defaultMinIntervalMs) {
        self.capacity = capacity
        self.minIntervalMs = minIntervalMs
    }

    /// Takes the poll's patch rather than the merged snapshot, so stale PIDs are not re-recorded.
    public mutating func record(_ patch: [MetricKey: Double], t: Double? = nil) {
        let t = t ?? nowMs()
        for (key, value) in patch {
            if buffers[key] == nil {
                buffers[key] = MetricRingBuffer(capacity: capacity, minIntervalMs: minIntervalMs)
                order.append(key)
            }
            buffers[key]!.record(t, value)
        }
    }

    public func series(_ key: MetricKey) -> MetricSeries? {
        guard let b = buffers[key], b.size > 0 else { return nil }
        return Self.summarize(key, b.samples)
    }

    /// Metrics with anything recorded, in the order first seen.
    public var recorded: [MetricKey] { order.filter { (buffers[$0]?.size ?? 0) > 0 } }

    public mutating func clear() {
        buffers = [:]
        order = []
    }

    public static func summarize(_ key: MetricKey, _ samples: [MetricSample]) -> MetricSeries {
        let values = samples.map(\.value)
        return MetricSeries(key: key, samples: samples, min: values.min() ?? .infinity, max: values.max() ?? -.infinity,
                            avg: values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count),
                            first: values.first ?? 0, last: values.last ?? 0)
    }

    public static func axisBounds(_ lo: Double, _ hi: Double) -> (Double, Double) {
        guard lo.isFinite, hi.isFinite else { return (0, 1) }
        if hi - lo < 1e-9 {
            let pad = Swift.max(abs(lo) * 0.1, 1)
            return (lo - pad, hi + pad)
        }
        let pad = (hi - lo) * 0.12
        return (lo - pad, hi + pad)
    }

    /// Averages within equal-width buckets.
    public static func downsample(_ samples: [MetricSample], maxPoints: Int) -> [MetricSample] {
        if maxPoints <= 0 { return [] }
        if samples.count <= maxPoints { return samples }
        let size = Double(samples.count) / Double(maxPoints)
        return (0..<maxPoints).compactMap { i in
            let from = Int(Double(i) * size)
            let to = Swift.min(Int(Double(i + 1) * size), samples.count)
            guard to > from else { return nil }
            let slice = samples[from..<to]
            let n = Double(to - from)
            return MetricSample(t: slice.reduce(0) { $0 + $1.t } / n, value: slice.reduce(0) { $0 + $1.value } / n)
        }
    }
}
