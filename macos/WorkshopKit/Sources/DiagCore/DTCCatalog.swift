import Foundation

public struct DTCCatalogEntry: Sendable, Equatable {
    public var code: String
    public var en, tr, severity, system, systemKey, titleKey: String
    public var bmw: Bool
}

public struct DTCSummary: Sendable, Equatable {
    public var code: String
    public var summary: String
    public var severity: String
    public var bmw: Bool
}

public enum DTCCatalog {
    private struct Raw: Decodable, Sendable {
        let en, tr, severity, system, systemKey, titleKey: String
        let bmw: Bool
    }

    /// Parsed on first use, once.
    private static let catalog: [String: Raw] = {
        do { return try JSONDecoder().decode([String: Raw].self, from: bundledData("DTCCatalog")) }
        catch { fatalError("DTCCatalog.json: \(error)") }
    }()

    public static func entry(for code: String) -> DTCCatalogEntry? {
        let upper = code.uppercased()
        guard let r = catalog[upper] else { return nil }
        return DTCCatalogEntry(code: upper, en: r.en, tr: r.tr, severity: r.severity, system: r.system, systemKey: r.systemKey, titleKey: r.titleKey, bmw: r.bmw)
    }

    public static func summary(for code: String, language: String) -> String? {
        catalog[code.uppercased()].map { language == "tr" ? $0.tr : $0.en }
    }

    /// Sorted by code.
    public static func allEntries(language: String) -> [DTCSummary] {
        catalog.sorted { $0.key < $1.key }.map {
            DTCSummary(code: $0.key, summary: language == "tr" ? $0.value.tr : $0.value.en, severity: $0.value.severity, bmw: $0.value.bmw)
        }
    }

    public static func bmwEntries(language: String) -> [DTCSummary] { allEntries(language: language).filter(\.bmw) }
}

public enum DTCGuidance {
    /// System x severity general guidance. `lookup` returns nil for a missing i18n key.
    public static func text(system: String?, severity: String?, lookup: (String) -> String?) -> String? {
        let sev = severity ?? "medium"
        return lookup("dtc.guidance.\(system ?? "other").\(sev)") ?? lookup("dtc.guidance.other.\(sev)")
    }
}
