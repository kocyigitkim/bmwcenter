import Foundation

/// Maps about emissions control, diagnostics monitors, immobilizer or mileage open read-only.
public enum CalibrationDenyList {
    private static let words: Set<String> = ["cat", "kat", "lambda", "o2", "egr", "agr", "dpf", "readiness", "obd", "dtc", "fehler", "immo", "isn", "ews", "mileage"]
    private static let prefixes = ["odomet", "kilomet", "emission", "catalys", "immobil"]

    public static func reason(_ m: MapDefinition) -> String? {
        let tokens = [m.id, m.name, m.category ?? ""].joined(separator: " ").lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return tokens.contains { words.contains($0) || prefixes.contains(where: $0.hasPrefix) } ? "emissions, diagnostics or immobilizer related (read-only)" : nil
    }
}
