import Foundation

/// Friendly names for CAFD field names whose meaning is clear and widely known. Everything else keeps its technical name.
/// Avoid CodingSafety deny-list words (immobil, odomet, mileage, kilomet, anahtar, şasi no, immo/isn/ews/cas/key/keys/km).
enum HFNames {
    typealias Name = (en: String, tr: String, infoEn: String?, infoTr: String?)

    static let table: [String: Name] = {
        var t: [String: Name] = [
            "TCM_MSA_MEMORY": ("Start/Stop remembers last state", "Start/Stop son durumu hatırlasın",
                               "Keeps the Start/Stop button state after the engine is switched off.", "Motor kapanınca Start/Stop düğmesi durumunu korur."),
            "TCM_MSA_DEFAULT_OFF": ("Start/Stop off by default", "Start/Stop varsayılan olarak kapalı",
                                    "Start/Stop is off after every start.", "Her çalıştırmada Start/Stop kapalı başlar."),
            "TCM_LOGIC_R_OFF_DOOR": ("Radio off when door opens", "Kapı açılınca radyo kapansın", nil, nil),
            "MAPPING_SIDEMARKER_L_OUTPUT": ("Side marker light, left", "Yan işaret lambası, sol",
                                            "Needed for US-style side markers.", "ABD tipi yan işaret lambaları için gerekir."),
            "MAPPING_SIDEMARKER_R_OUTPUT": ("Side marker light, right", "Yan işaret lambası, sağ",
                                            "Needed for US-style side markers.", "ABD tipi yan işaret lambaları için gerekir."),
            "Optische Quittierung Schaerfen": ("Visual confirmation when locking", "Kilitlerken ışıklı onay", nil, nil),
            "Optische Quittierung Entschaerfen": ("Visual confirmation when unlocking", "Kilit açarken ışıklı onay", nil, nil),
            "Akustische Quittierung Schaerfen": ("Audible confirmation when locking", "Kilitlerken sesli onay", nil, nil),
            "Akustische Quittierung Entschaerfen": ("Audible confirmation when unlocking", "Kilit açarken sesli onay", nil, nil),
            "Akustische Quittierung Schaerfen mit Klappenbeachtung": ("Audible confirmation when locking (checks open lids)", "Kilitlerken sesli onay (açık kapakları denetler)", nil, nil),
            "Optische Quittierung Schaerfen mit Klappenbetrachtung": ("Visual confirmation when locking (checks open lids)", "Kilitlerken ışıklı onay (açık kapakları denetler)", nil, nil),
            "Optische Quittierung bei HK schliessen bei CA FZG": ("Visual confirmation when closing the tailgate (Comfort Access)", "Comfort Access ile bagaj kapanırken ışıklı onay", nil, nil),
            "WELCOME_LIGHT": ("Welcome light", "Karşılama ışığı", nil, nil),
            "SETTINGS_AUTOMATIC_EXT_MIRROR_FOLDING": ("Automatic exterior mirror folding", "Dış aynaları otomatik katla", nil, nil),
            "5_FACH_TIPPBLINKEN": ("Comfort blink: 5 flashes", "Konfor sinyali: 5 yanıp sönme", "Number of flashes after a brief turn-signal tap.", "Sinyal koluna kısa dokunuşta yanıp sönme sayısı."),
            "M_DIGITAL_TACHO": ("Digital speedometer", "Dijital hız göstergesi", nil, nil),
            "SEATBELTREMINDER_MIDDLE_SEAT": ("Seat belt reminder, middle rear seat", "Emniyet kemeri uyarısı, arka orta koltuk", nil, nil),
            "DRL_Enable": ("Daytime running lights", "Gündüz sürüş ışıkları", nil, nil),
            "HIGH_BEAM_ASSISTANT": ("High beam assistant", "Otomatik uzun far asistanı", nil, nil),
            "GESTURE_CAMERA": ("Gesture control camera", "Hareket kontrolü kamerası", nil, nil),
            "Panikalarm": ("Panic alarm", "Panik alarmı", nil, nil),
        ]
        // Parking-light (angel eyes) outputs: MAPPING_STANDL_H<n>_<L|R>_{PWM_LEVEL_<k>|FIXED_PWM|DEPENDENCY_PWM}
        for h in 1...3 {
            for (side, tr) in [("L", "sol"), ("R", "sağ")] {
                let p = "MAPPING_STANDL_H\(h)_\(side)_"
                for k in 1...5 {
                    t[p + "PWM_LEVEL_\(k)"] = ("Angel eyes H\(h) \(side == "L" ? "left" : "right"): brightness level \(k)", "Angel eyes H\(h) \(tr): parlaklık seviyesi \(k)", nil, nil)
                }
                t[p + "FIXED_PWM"] = ("Angel eyes H\(h) \(side == "L" ? "left" : "right"): fixed brightness", "Angel eyes H\(h) \(tr): sabit parlaklık", nil, nil)
                t[p + "DEPENDENCY_PWM"] = ("Angel eyes H\(h) \(side == "L" ? "left" : "right"): dependent brightness", "Angel eyes H\(h) \(tr): bağımlı parlaklık", nil, nil)
            }
        }
        return t
    }()

    @MainActor static func title(_ name: String) -> String? { table[name].map { s($0.en, $0.tr) } }
    @MainActor static func info(_ name: String) -> String? { table[name].flatMap { s($0.infoEn ?? "", $0.infoTr ?? "") }.flatMap { $0.isEmpty ? nil : $0 } }
}
