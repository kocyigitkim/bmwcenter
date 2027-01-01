import Foundation

/// Vehicle health score. A category with nothing to judge on reports `unknown` rather than 100.
public enum HealthCategory: String, Sendable, CaseIterable, Codable { case engine, cooling, fuelSystem, emissions, battery, transmission }
public enum HealthGrade: String, Sendable, Codable { case good, watch, attention, unknown }
public enum HealthConfidence: String, Sendable, Codable { case low, medium, high }

public struct HealthEvidence: Sendable, Equatable, Codable {
    /// i18n key under health.evidence.*
    public var key: String
    public var params: [String: String]?
    /// Points deducted from the category, 0-100.
    public var weight: Int
}

public struct CategoryHealth: Sendable, Equatable, Codable {
    public var category: HealthCategory
    public var grade: HealthGrade
    /// nil when the grade is `unknown`.
    public var score: Int?
    public var confidence: HealthConfidence
    public var evidence: [HealthEvidence]
}

public struct HealthReport: Sendable, Equatable, Codable {
    public var categories: [CategoryHealth]
    public var overallScore: Int?
    public var overallGrade: HealthGrade
    public var unknownCount: Int
    public func category(_ c: HealthCategory) -> CategoryHealth { categories.first { $0.category == c }! }
}

public struct HealthInput: Sendable {
    public struct Code: Sendable {
        public var code: String
        public var status: DTCStatus
        public init(code: String, status: DTCStatus) { self.code = code; self.status = status }
    }
    public struct Event: Sendable {
        public var type: String
        public var severity: String
        public var t: Double
        public init(type: String, severity: String, t: Double) { self.type = type; self.severity = severity; self.t = t }
    }
    public struct Crank: Sendable {
        public var date: Double
        public var minVoltage: Double
        public init(date: Double, minVoltage: Double) { self.date = date; self.minVoltage = minVoltage }
    }
    public struct Monitors: Sendable {
        public var incompleteCount: Int
        public var supportedCount: Int
        public var milOn: Bool
        public init(incompleteCount: Int, supportedCount: Int, milOn: Bool) {
            self.incompleteCount = incompleteCount; self.supportedCount = supportedCount; self.milOn = milOn
        }
    }

    /// Milliseconds since 1970.
    public var now: Double
    public var dtcs: [Code]
    public var protectionEvents: [Event]
    public var cranks: [Crank]
    public var readiness: Monitors?
    public var hasScanned: Bool

    public init(now: Double, dtcs: [Code] = [], protectionEvents: [Event] = [], cranks: [Crank] = [], readiness: Monitors? = nil, hasScanned: Bool = false) {
        self.now = now; self.dtcs = dtcs; self.protectionEvents = protectionEvents; self.cranks = cranks
        self.readiness = readiness; self.hasScanned = hasScanned
    }
}

public enum HealthScore {
    private static let eventWindowMs: Double = 90 * 24 * 3600_000
    private static let crankWeakV = 9.6
    private static let crankBadV = 9.0
    private static let coolingCodes: Set<String> = [
        "P0115", "P0116", "P0117", "P0118", "P0119",
        "P0125", "P0126", "P0128",
        "P0217",
        "P0480", "P0481", "P0482",
    ]
    public static let protectionEventTypes = ["overheat", "thermostat", "hotShutdown", "lowVoltage", "fuelTrim", "coldRev"]

    public static func category(forCode code: String) -> HealthCategory {
        let upper = code.uppercased()
        if coolingCodes.contains(upper) { return .cooling }
        let letter = upper.first
        if letter == "U" || letter == "B" { return .battery }
        if letter == "C" { return .transmission }
        switch String(upper.dropFirst().prefix(2)) {
        case "01", "02": return .fuelSystem
        case "03": return .engine
        case "04": return .emissions
        case "07", "08": return .transmission
        default: return .engine
        }
    }

    private static func weight(_ status: DTCStatus) -> Int {
        switch status {
        case .permanent: 35
        case .stored: 25
        case .pending: 12
        }
    }

    private static func category(forEvent type: String) -> HealthCategory? {
        switch type {
        case "overheat", "thermostat", "hotShutdown": .cooling
        case "lowVoltage": .battery
        case "fuelTrim": .fuelSystem
        case "coldRev": .engine
        default: nil
        }
    }

    private static func grade(_ score: Int) -> HealthGrade { score >= 85 ? .good : score >= 60 ? .watch : .attention }

    public static func compute(_ input: HealthInput) -> HealthReport {
        var evidence: [HealthCategory: [HealthEvidence]] = [:]
        func push(_ c: HealthCategory, _ key: String, _ weight: Int, _ params: [String: String]? = nil) {
            evidence[c, default: []].append(HealthEvidence(key: key, params: params, weight: weight))
        }

        for d in input.dtcs {
            push(category(forCode: d.code), "health.evidence.dtc.\(d.status.rawValue)", weight(d.status), ["code": d.code])
        }

        var byType: [(type: String, count: Int)] = []
        for e in input.protectionEvents where input.now - e.t <= eventWindowMs {
            if let i = byType.firstIndex(where: { $0.type == e.type }) { byType[i].count += 1 } else { byType.append((e.type, 1)) }
        }
        for (type, count) in byType {
            guard let c = category(forEvent: type) else { continue }
            // Repeat occurrences matter, but one bad day should not zero a category.
            push(c, "health.evidence.event.\(type)", min(15 + (count - 1) * 5, 30), ["count": String(count)])
        }

        let recent = input.cranks.filter { input.now - $0.date <= eventWindowMs }.sorted { $0.date > $1.date }.prefix(10)
        if let worst = recent.map(\.minVoltage).min() {
            let volts = ["volts": String(format: "%.1f", worst)]
            if worst < crankBadV { push(.battery, "health.evidence.crankBad", 40, volts) }
            else if worst < crankWeakV { push(.battery, "health.evidence.crankWeak", 20, volts) }
        }

        if let r = input.readiness {
            if r.milOn { push(.emissions, "health.evidence.milOn", 30) }
            if r.incompleteCount > 0 {
                push(.emissions, "health.evidence.monitorsIncomplete", min(r.incompleteCount * 8, 32), ["count": String(r.incompleteCount)])
            }
        }

        let categories = HealthCategory.allCases.map { c -> CategoryHealth in
            let items = evidence[c] ?? []
            let confidence = confidence(c, input, !items.isEmpty)
            // Per category: data about the battery says nothing about the gearbox.
            let hasBasis = !items.isEmpty || input.hasScanned || (c == .battery && !input.cranks.isEmpty)
            guard hasBasis else { return CategoryHealth(category: c, grade: .unknown, score: nil, confidence: confidence, evidence: []) }
            let score = max(0, 100 - items.reduce(0) { $0 + $1.weight })
            return CategoryHealth(category: c, grade: grade(score), score: score, confidence: confidence, evidence: items)
        }

        let scored = categories.compactMap(\.score)
        let overall = scored.isEmpty ? nil : Int((Double(scored.reduce(0, +)) / Double(scored.count) + 0.5).rounded(.down))
        return HealthReport(categories: categories, overallScore: overall, overallGrade: overall.map(grade) ?? .unknown,
                            unknownCount: categories.filter { $0.grade == .unknown }.count)
    }

    private static func confidence(_ c: HealthCategory, _ input: HealthInput, _ hasEvidence: Bool) -> HealthConfidence {
        if c == .emissions {
            if !input.hasScanned { return .low }
            return input.readiness != nil ? .high : .medium
        }
        if c == .battery {
            if input.cranks.count >= 5 { return .high }
            if !input.cranks.isEmpty { return .medium }
            return hasEvidence ? .medium : .low
        }
        if !input.hasScanned { return hasEvidence ? .medium : .low }
        return hasEvidence ? .high : .medium
    }
}
