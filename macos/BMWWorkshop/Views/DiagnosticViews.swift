import BMWCore
import DiagCore
import DiagTransport
import SwiftUI
import WorkshopStore

/// Common action bar: a button that needs a live connection.
struct ActionButton: View {
    @Environment(AppModel.self) private var model
    let title: String
    let action: () -> Void

    var body: some View {
        HStack {
            Button(title, action: action).disabled(!model.isConnected || model.busy || model.benchmarkPhase != .idle)
                .appButton(.primary)
            if model.busy { ProgressView().controlSize(.small) }
            if !model.isConnected { Badge(s("Not connected", "Bağlı değil")) }
        }
    }
}

@MainActor private func number(_ v: Double?, _ unit: String) -> String { v.map { String(format: "%.1f %@", $0, unit) } ?? "-" }

@MainActor private func severityText(_ severity: String) -> String {
    switch severity {
    case "high": s("High", "Yüksek")
    case "medium": s("Medium", "Orta")
    case "low": s("Low", "Düşük")
    default: severity
    }
}

@MainActor private func failureText(_ why: DTCReadFailure) -> String {
    switch why {
    case .noData: s("no data", "veri yok")
    case .error: s("error", "hata")
    case .negative: s("refused", "reddedildi")
    case .unparseable: s("unreadable reply", "yanıt çözülemedi")
    }
}

@MainActor private func pidName(_ pid: Int) -> String {
    switch pid {
    case 0x0a: s("Fuel Pressure", "Yakıt Basıncı")
    case 0x2c: "EGR"
    case 0x45: s("Relative Throttle", "Bağıl Gaz Kelebeği")
    default: OBDPIDCatalog.metricKey(for: pid)?.title ?? OBDPIDCatalog.pid(for: pid)?.key ?? ""
    }
}

private func scoreTone(_ grade: HealthGrade) -> Tone {
    switch grade {
    case .good: .good
    case .watch: .warn
    case .attention: .bad
    case .unknown: .neutral
    }
}

struct VehicleView: View {
    @Environment(AppModel.self) private var model
    @State private var pidQuery = ""

    var body: some View {
        let profile = model.profile
        Page {
            PageHeader(s("Vehicle", "Araç"), subtitle: model.vin.isEmpty || model.vin == "-" ? s("Vehicle identity and capabilities", "Araç kimliği ve yetenekleri") : model.vin, icon: "car.fill") {
                Picker(s("Profile", "Profil"), selection: Binding(get: { model.profileId ?? "" }, set: { model.selectProfile($0.isEmpty ? nil : $0) })) {
                    Text(s("Generic", "Genel")).tag("")
                    ForEach(VehicleProfilePack.bundled.models, id: \.id) { Text("\($0.make) \($0.model) \($0.displayEngineLabel)").tag($0.id) }
                }
                .pickerStyle(.menu).frame(maxWidth: 260)
            }
            ConnectHint()
            BentoGrid(minColumn: 180) {
                StatCard(label: "VIN", value: model.vin, icon: "number").bentoSpan(2)
                if let info = VINDecoder.decode(model.vin) {
                    StatCard(label: s("Manufacturer", "Üretici"), value: info.manufacturer ?? info.wmi)
                    StatCard(label: s("Model year", "Model yılı"), value: info.modelYear.map(String.init) ?? "-")
                }
                StatCard(label: s("Engine", "Motor"), value: profile.engineLabel).bentoSpan(2)
                StatCard(label: "Mode 22", value: model.mode22Platform)
                StatCard(label: s("OBD protocol", "OBD protokolü"), value: model.protocolNumber ?? "-")
            }
            capabilities
            pids
        }
    }

    private var capabilities: some View {
        Card(title: s("Capability scan", "Yetenek taraması"), icon: "checklist") {
            RowGroup {
                ForEach(CapabilityResolver.resolveAll(hasGenericOBD: !model.supportedPIDs.isEmpty, vehiclePlatform: model.mode22Platform,
                                                      mode22: model.mode22Status), id: \.feature) { reason in
                    ListRow(t("capability.\(reason.feature.rawValue)"), subtitle: reason.detail.map { t($0, reason.detailParams) }) {
                        Badge(reason.state == .supported ? s("Supported", "Destekleniyor") : reason.state == .unsupported ? s("Unsupported", "Desteklenmiyor") : s("Unknown", "Bilinmiyor"),
                              tone: reason.state == .supported ? .good : reason.state == .unsupported ? .bad : .neutral)
                    }
                }
            }
        }
    }

    private var pids: some View {
        let q = pidQuery.lowercased()
        let list = model.supportedPIDs.filter {
            q.isEmpty || String(format: "01 %02X", $0).lowercased().contains(q) || pidName($0).lowercased().contains(q)
        }
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(s("Supported PIDs", "Desteklenen PID'ler"), count: model.supportedPIDs.count)
            SearchField(s("PID or name", "PID veya ad"), text: $pidQuery).frame(maxWidth: 320)
            if model.supportedPIDs.isEmpty { Text("-").foregroundStyle(Theme.textSecondary) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(list, id: \.self) { pid in
                    HStack(spacing: 8) {
                        Badge(String(format: "01 %02X", pid), tone: .accent, style: .outline)
                        Text(pidName(pid)).font(.system(size: 13)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .surface(radius: Theme.Radius.sm)
                }
            }
        }
    }
}

struct HealthView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page {
            PageHeader(t("health.title"), subtitle: s("Score from fault codes and readiness", "Arıza kodları ve hazırlıktan puan"), icon: "heart.text.square") {
                ActionButton(title: s("Scan", "Tara")) { model.scanHealth() }
            }
            ConnectHint()
            if let record = model.healthRecords.last {
                hero(record)
                categories(record.report)
                history
            } else if model.busy {
                SkeletonList()
            } else {
                EmptyState(icon: "heart.text.square", title: s("No health scan yet", "Henüz sağlık taraması yok"),
                           message: s("A scan reads fault codes and readiness, then scores the car.",
                                      "Tarama arıza kodlarını ve hazırlık durumunu okuyup aracı puanlar.")) {
                    ActionButton(title: s("Scan", "Tara")) { model.scanHealth() }
                }
            }
        }
    }

    private func hero(_ record: HealthRecord) -> some View {
        let report = record.report
        let scores = model.healthRecords.compactMap { $0.report.overallScore }.map(Double.init)
        var delta: StatDelta?
        if scores.count >= 2, let a = scores.last, let b = scores.dropLast().last {
            let d = Int(a - b)
            delta = StatDelta(text: String(format: "%+d", d), tone: d >= 0 ? .good : .bad, up: d >= 0)
        }
        return Card {
            HStack(spacing: 24) {
                RingGauge(fraction: Double(report.overallScore ?? 0) / 100, value: report.overallScore.map(String.init) ?? "-",
                          caption: t("health.grade.\(report.overallGrade.rawValue)"), tint: scoreTone(report.overallGrade).color, size: 160)
                VStack(alignment: .leading, spacing: 8) {
                    Text(s("Overall", "Genel")).font(.sectionTitle)
                    Badge(t("health.grade.\(report.overallGrade.rawValue)"), tone: scoreTone(report.overallGrade))
                    Text(s("Scanned", "Tarama") + ": " + record.date.formatted()).font(.secondary).foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    if let delta { Badge(delta.text, icon: delta.up ? "arrow.up.right" : "arrow.down.right", tone: delta.tone) }
                    Sparkline(scores, tone: scoreTone(report.overallGrade)).frame(width: 200)
                }
            }
        }
    }

    private func categories(_ report: HealthReport) -> some View {
        BentoGrid(minColumn: 260) {
            ForEach(report.categories, id: \.category) { c in
                Card(title: t("health.category.\(c.category.rawValue)"), tint: scoreTone(c.grade).color, accessory: {
                    Text(c.score.map(String.init) ?? "-").font(.kpi)
                }) {
                    Badge(t("health.grade.\(c.grade.rawValue)"), tone: scoreTone(c.grade))
                    Row(s("Confidence", "Güven"), t("health.confidence.\(c.confidence.rawValue)"))
                    ForEach(Array(c.evidence.enumerated()), id: \.offset) {
                        Text("• " + t($0.element.key, $0.element.params)).font(.secondary)
                    }
                }
            }
        }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(s("History", "Geçmiş"), count: model.healthRecords.count)
            RowGroup {
                ForEach(Array(model.healthRecords.reversed().enumerated()), id: \.offset) { item in
                    ListRow(item.element.date.formatted()) { Badge(item.element.report.overallScore.map(String.init) ?? "-") }
                }
            }
        }
    }
}

struct DTCView: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    @State private var filter: DTCStatus?
    @State private var selected: String?

    private let statuses: [DTCStatus] = [.stored, .pending, .permanent]

    private func codes(_ status: DTCStatus) -> [DTC] {
        if case .ok(let list, _) = model.dtcResults[status] { return list }
        return []
    }

    private var visible: [(status: DTCStatus, code: String)] {
        statuses.filter { filter == nil || filter == $0 }.flatMap { st in codes(st).map { (st, $0.code) } }
    }

    var body: some View {
        Page {
            PageHeader(s("Fault Codes", "Arıza Kodları"), subtitle: s("Stored, pending and permanent codes.", "Kayıtlı, bekleyen ve kalıcı kodlar."), icon: "exclamationmark.triangle") {
                HStack {
                    ActionButton(title: s("Read codes", "Kodları oku")) { model.readDTCs() }
                    Button(s("Clear codes...", "Kodları sil..."), role: .destructive) { confirming = true }
                        .disabled(!model.isConnected || model.busy || model.benchmarkPhase != .idle)
                        .appButton(.dangerOutline)
                }
            }
            ConnectHint()
            summary
            SegmentedTabs(selection: $filter, items: [.init(value: nil, title: s("All", "Tümü"), count: statuses.reduce(0) { $0 + codes($1).count })]
                          + statuses.map { .init(value: $0, title: title($0), count: codes($0).count) })
            failures
            moduleFaults
            if visible.isEmpty {
                if statuses.contains(where: { model.dtcResults[$0] != nil }) {
                    Card { Badge(s("No codes", "Kod yok"), icon: "checkmark.circle.fill", tone: .good) }
                }
            } else {
                SplitPane(listWidth: 320) { list } detail: { detail }
            }
        }
        .onChange(of: visible.map(\.code)) { _, codes in
            if selected == nil || !codes.contains(selected!) { selected = codes.first }
        }
        .onAppear { selected = selected ?? visible.first?.code }
        .confirmationDialog(s("Clear all fault codes?", "Tüm arıza kodları silinsin mi?"), isPresented: $confirming) {
            Button(s("Clear", "Sil"), role: .destructive) { model.clearDTCs() }
        } message: {
            Text(s("This erases codes and freeze frame data and resets readiness monitors.",
                   "Kodlar ve freeze frame verisi silinir, readiness monitörleri sıfırlanır."))
        }
    }

    private var summary: some View {
        BentoGrid(minColumn: 180) {
            ForEach(statuses, id: \.self) { st in
                let r = model.dtcResults[st]
                let n = codes(st).count
                let failed: Bool = { if case .failed = r { return true }; return false }()
                StatCard(label: title(st), value: r == nil || failed ? "–" : "\(n)",
                         tone: failed ? .bad : r == nil ? .neutral : n > 0 ? .warn : .good,
                         footnote: r == nil ? s("Not read yet", "Henüz okunmadı") : failed ? s("Read failed", "Okuma başarısız") : nil)
            }
        }
    }

    private var moduleFaults: some View {
        Card(title: s("Module fault memory (UDS)", "Modül arıza belleği (UDS)"), icon: "cpu") {
            HStack {
                Button(s("Read all modules", "Tüm modülleri oku")) { model.readModuleDTCs(nil) }.disabled(!allowed(model, \.moduleScan)).appButton()
                if model.busy { ProgressView().controlSize(.small) }
            }
            Gate(level: \.moduleScan)
            if model.moduleDTCs.isEmpty {
                Text(s("Not read, or no module answered.", "Okunmadı veya hiçbir modül yanıt vermedi.")).font(.secondary).foregroundStyle(Theme.textSecondary)
            }
            ForEach(model.moduleDTCs.keys.sorted(), id: \.self) { ecu in
                let list = model.moduleDTCs[ecu] ?? []
                ListRow(String(format: "0x%02X ", ecu) + BMWModules.name(ecu),
                        subtitle: list.isEmpty ? s("No faults", "Arıza yok") : list.map { "\($0.hex) [\(String(format: "%02X", $0.status))]" }.joined(separator: "  "),
                        icon: "memorychip", mono: true) {
                    Button(s("Clear (simulator)", "Sil (simülatör)")) { model.clearModuleDTCs(ecu) }
                        .disabled(!allowed(model, \.codingWrite) || list.isEmpty).appButton(.dangerOutline)
                }
            }
        }
    }

    @ViewBuilder private var failures: some View {
        ForEach(statuses, id: \.self) { st in
            if case .failed(let why) = model.dtcResults[st] {
                Callout(s("Read failed", "Okuma başarısız") + " (\(failureText(why)))", title: title(st), tone: .bad)
            }
        }
    }

    private func title(_ status: DTCStatus) -> String {
        switch status {
        case .stored: s("Stored", "Kayıtlı")
        case .pending: s("Pending", "Bekleyen")
        case .permanent: s("Permanent", "Kalıcı")
        }
    }

    private var list: some View {
        RowGroup {
            ForEach(visible, id: \.code) { item in
                ListRow(item.code, subtitle: DTCCatalog.summary(for: item.code, language: model.settings.language) ?? s("Unknown code", "Bilinmeyen kod"),
                        mono: true, selected: selected == item.code, action: { selected = item.code }) {
                    Badge(title(item.status))
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let code = selected {
            let entry = DTCCatalog.entry(for: code)
            Card {
                Text(code).font(.system(size: 26, weight: .bold, design: .monospaced))
                Text(DTCCatalog.summary(for: code, language: model.settings.language) ?? s("Unknown code", "Bilinmeyen kod"))
                    .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
                if let entry {
                    KeyValueGrid([(s("System", "Sistem"), Loc.lookup(entry.systemKey) ?? entry.system),
                                  (s("Severity", "Önem"), severityText(entry.severity))])
                    Badge(severityText(entry.severity), tone: entry.severity == "high" ? .bad : entry.severity == "medium" ? .warn : .neutral)
                }
                Text(t("dtc.guidance.title")).font(.sectionTitle)
                Text(DTCGuidance.text(system: entry?.system, severity: entry?.severity) { Loc.lookup($0) } ?? "-")
                    .font(.system(size: 13)).textSelection(.enabled)
            }
        }
    }
}

struct FreezeFrameView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page {
            PageHeader(s("Freeze Frame", "Arıza Anı Verisi"), subtitle: s("Engine values captured when a fault was stored.", "Arıza kaydedildiği andaki motor değerleri."), icon: "snowflake") {
                ActionButton(title: s("Read freeze frame", "Freeze frame oku")) { model.readFreezeFrame() }
            }
            ConnectHint()
            if let f = model.freezeFrame {
                BentoGrid(minColumn: 170) {
                    StatCard(label: s("Trigger code", "Tetikleyen kod"), value: f.triggerCode ?? "-", icon: "exclamationmark.triangle", tone: .warn, hero: true).bentoSpan(2)
                    stat(t("metric.rpm"), f.rpm, "rpm", "gauge")
                    stat(t("metric.speed"), f.speedKmh, "km/h", "speedometer")
                    stat(t("metric.coolant"), f.coolantC, "°C", "thermometer.medium")
                    stat(t("metric.engineLoad"), f.engineLoadPct, "%", "engine.combustion")
                    stat(t("metric.throttle"), f.throttlePct, "%", "pedal.accelerator")
                    stat(t("metric.intakeAir"), f.intakeAirC, "°C", "wind")
                    stat(t("metric.map"), f.mapKpa, "kPa", "gauge.with.dots.needle.33percent")
                    stat(t("metric.maf"), f.mafGs, "g/s", "fan")
                    stat(t("metric.fuelTrimShort"), f.fuelTrimShortPct, "%", "fuelpump")
                    stat(t("metric.fuelTrimLong"), f.fuelTrimLongPct, "%", "fuelpump.fill")
                }
            } else if model.freezeRead {
                EmptyState(icon: "snowflake", title: s("No freeze frame data returned.", "Freeze frame verisi dönmedi."),
                           message: s("A freeze frame exists only after a fault is stored.", "Freeze frame yalnızca bir arıza kaydedildiğinde oluşur."))
            } else {
                EmptyState(icon: "snowflake", title: s("Not read yet", "Henüz okunmadı"),
                           message: s("Shows the engine values captured when a fault was stored.", "Arıza kaydedildiği andaki motor değerlerini gösterir."))
            }
        }
    }

    private func stat(_ label: String, _ v: Double?, _ unit: String, _ icon: String) -> some View {
        StatCard(label: label, value: v.map { String(format: "%.1f", $0) } ?? "-", unit: v == nil ? nil : unit, icon: icon)
    }
}

struct ReadinessView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page {
            PageHeader(t("readiness.title"), subtitle: s("Emission monitors status.", "Emisyon monitörlerinin durumu."), icon: "checklist") {
                ActionButton(title: s("Read", "Oku")) { model.readReadiness() }
            }
            ConnectHint()
            if let r = model.readiness {
                let supported = r.monitors.filter(\.supported)
                let done = supported.filter(\.complete).count
                Card(tint: r.milOn ? Palette.warn : nil) {
                    HStack {
                        Text(t("readiness.verdict.\(Readiness.verdict(r).rawValue)")).font(.sectionTitle)
                        Spacer()
                        Badge(r.milOn ? t("readiness.milOn", ["count": String(r.dtcCount)]) : t("readiness.milOff"), tone: r.milOn ? .warn : .good)
                    }
                    ProgressView(value: Double(done), total: Double(max(1, supported.count))).tint(Theme.accent)
                    Text("\(done) / \(supported.count) " + s("monitors complete", "monitör tamam")).font(.secondary).foregroundStyle(Theme.textSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    ForEach(supported, id: \.key) { m in
                        HStack(spacing: 8) {
                            StatusDot(tone: m.complete ? .good : .warn)
                            Text(t("obd.monitor.\(m.key)")).font(.system(size: 13)).lineLimit(2)
                            Spacer(minLength: 0)
                            Badge(t(m.complete ? "readiness.complete" : "readiness.incomplete"), tone: m.complete ? .good : .warn)
                        }
                        .padding(12).surface(radius: Theme.Radius.md)
                    }
                }
            } else if model.readinessRead {
                Callout(s("Read failed", "Okuma başarısız"), tone: .bad)
            } else {
                EmptyState(icon: "checklist", title: s("Not read yet", "Henüz okunmadı"),
                           message: s("Check whether the emission monitors are complete.", "Emisyon monitörlerinin tamamlanıp tamamlanmadığını kontrol edin."))
            }
        }
    }
}

struct BatteryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Page {
            PageHeader(t("battery.title"), subtitle: s("Voltage, cranking and protection events.", "Voltaj, marş ve koruma olayları."), icon: "minus.plus.batteryblock.fill") {
                ActionButton(title: s("Refresh", "Yenile")) { model.refreshVoltage() }
            }
            ConnectHint()
            BentoGrid(minColumn: 200) {
                voltageCard(model.voltage, s("Adapter (OBD port)", "Adaptör (OBD soketi)")).bentoSpan(2)
                voltageCard(model.snapshot.voltage, s("ECU (PID 42)", "ECU (PID 42)")).bentoSpan(2)
                StatCard(label: s("Last crank", "Son marş"), value: model.care.cranks.last.map { number($0.minVoltage, "V") } ?? "-",
                         icon: "bolt", samples: model.care.cranks.map(\.minVoltage))
            }
            cranks
            events
        }
    }

    private var cranks: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(s("Cranking records", "Marş kayıtları"), count: model.care.cranks.count)
            RowGroup {
                if model.care.cranks.isEmpty { ListRow(t("battery.empty")) }
                ForEach(Array(model.care.cranks.reversed().enumerated()), id: \.offset) { item in
                    let c = item.element
                    ListRow(Date(timeIntervalSince1970: c.date / 1000).formatted()) {
                        Text("min \(number(c.minVoltage, "V")) · \(s("resting", "dinlenme")) \(number(c.restingVoltage, "V"))").font(.mono)
                    }
                }
            }
        }
    }

    private var events: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(s("Protection events", "Koruma olayları"), count: model.care.events.count)
            RowGroup {
                if model.care.events.isEmpty { ListRow("-") }
                ForEach(Array(model.care.events.reversed().enumerated()), id: \.offset) { item in
                    let e = item.element
                    ListRow(t("care.event.\(e.type)")) {
                        Text("\(String(format: "%.1f", e.value)) · \(Date(timeIntervalSince1970: e.t / 1000).formatted())").font(.mono)
                    }
                }
            }
        }
    }

    private func voltageCard(_ v: Double?, _ label: String) -> some View {
        let tone: Tone = (v ?? 99) < 11.5 ? .bad : (v ?? 99) < 12.0 ? .warn : .good
        return Card {
            VStack(spacing: 8) {
                RingGauge(fraction: ((v ?? 8) - 8) / 8, value: number(v, "V"), caption: "8-16 V", tint: tone.color, size: 140)
                Text(label).font(.secondary).foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
