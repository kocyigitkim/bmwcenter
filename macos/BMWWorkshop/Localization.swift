import Foundation

/// Strings shared with the mobile app (en/tr JSON), plus inline pairs for desktop-only text.
@MainActor
enum Loc {
    static var language = "en"

    private static func load(_ name: String) -> [String: String] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"), let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    private static let tables = ["en": load("en"), "tr": load("tr")]

    static func lookup(_ key: String, _ params: [String: String] = [:]) -> String? {
        guard var text = tables[language]?[key] ?? tables["en"]?[key] else { return nil }
        for (k, v) in params { text = text.replacingOccurrences(of: "{{\(k)}}", with: v) }
        return text
    }
}

/// Mobile i18n key.
@MainActor func t(_ key: String, _ params: [String: String]? = nil) -> String { Loc.lookup(key, params ?? [:]) ?? key }
/// Desktop-only text.
@MainActor func s(_ en: String, _ tr: String) -> String { Loc.language == "tr" ? tr : en }

@MainActor func cueText(_ id: String, _ fallback: String) -> String {
    let tr = [
        "overheat.fan": "Soğutma fanı devreye girmiyor olabilir; rölantide sıcaklığı izleyin.",
        "overheat.unstable": "Soğutma suyu sıcaklığı dalgalanıyor; termostat sorunu olabilir.",
        "overheat.alarm": "Soğutma suyu sıcaklığı yüksek; gazı azaltın ve göstergeyi izleyin.",
        "overheat.critical": "Motor hararet yapıyor; kenara çekin ve soğumasını bekleyin.",
        "thermostat.slowWarmup": "Motor kilometrelerce sonra hâlâ çalışma sıcaklığına ulaşmadı; termostat açık kalmış olabilir.",
        "thermostat.slow": "Motor her zamankinden geç ısınıyor; termostat açık kalmış olabilir.",
        "thermostat.open": "Soğutma suyu geç ısınıyor; termostat açık kalmış olabilir.",
        "thermostat.highway": "Motor otoyol hızında beklenenden belirgin şekilde soğuk çalışıyor.",
        "thermostat.closed": "Soğutma suyu sıcaklığı aniden yükseldi; termostat kapalı kalmış olabilir.",
        "battery.deep": "Akü dinlenme voltajı düşük; şarj veya sağlık kontrolü yapın.",
        "battery.warn": "Akü dinlenme voltajı biraz düşük.",
        "battery.chargingLow": "Motor çalışırken şarj voltajı düşük.",
        "battery.overcharge": "Şarj voltajı olağandışı yüksek görünüyor.",
        "trim.drift": "Yakıt trimi son oturumlarda normal aralığın dışına kayıyor.",
    ]
    return Loc.language == "tr" ? tr[id] ?? fallback : fallback
}
