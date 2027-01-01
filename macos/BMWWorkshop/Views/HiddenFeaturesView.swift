import BMWCore
import SwiftUI

struct HFValue: Decodable, Hashable {
    let code: String
    let label: [String: String]
    let label_h: [String: String]?
    @MainActor var text: String { label_h?[Loc.language] ?? label_h?["en"] ?? label[Loc.language] ?? label["en"] ?? code }
    var raw: String { label["en"] ?? code }
}

/// Readable text plus the raw token as quieter secondary text.
@MainActor func valueText(_ text: String, raw: String?) -> Text {
    guard let raw, !raw.isEmpty, raw.lowercased() != text.lowercased() else { return Text(text) }
    return Text(text) + Text("  " + raw).foregroundStyle(Theme.textTertiary)
}

@MainActor func loc(_ d: [String: String]) -> String { d[Loc.language] ?? d["en"] ?? "" }

/// Read-only check of the engine's deny list for a field, built like apply() does; cached per field id.
@MainActor enum HFDeny {
    private static var cache: [String: String?] = [:]
    static func reason(_ f: HFField) -> String? {
        if let c = cache[f.id] { return c }
        var r: String?
        if f.editable, let first = f.values.first {
            let change = StagedChange(title: f.titles, module: f.module, group: f.group, cafd: f.cafd, startByte: f.start_byte, endByte: f.end_byte, mask: f.mask,
                                      options: f.values.map { .init(code: $0.code, label: $0.label) }, newCode: first.code)
            if let entry = Recipe.staged([change])?.recipe.entries.first { r = CodingDenyList.reason(entry) }
        }
        cache[f.id] = .some(r)
        return r
    }
}

struct DenyBadge: View {
    let reason: String
    var body: some View { Badge(s("Not writable (safety list)", "Yazılamaz (güvenlik listesi)"), tone: .bad).help(reason) }
}

struct HFPackageValue: Decodable { let en: String, tr: String; let raw: String?; let unverified: Bool? }
struct HFPackageSetting: Decodable {
    let field: String, module: String, group: String
    let label: [String: String]
    let help: [String: String]?
    let values: [String: HFPackageValue]
}
struct HFPackage: Decodable {
    let id: String, category: String, status: String
    let title: [String: String], description: [String: String]
    let confidence_note: [String: String]?
    let settings: [HFPackageSetting]
}
struct HFPackageFile: Decodable {
    let features: [HFPackage]
    let categories: [String: [String: String]]
    static func load() -> HFPackageFile? {
        Bundle.main.url(forResource: "f30-ozellik-paketleri", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(HFPackageFile.self, from: $0) }
    }
}

struct HFField: Decodable, Identifiable, Hashable {
    let ecu: String, module: String, cafd: String, group: String, name: String
    let value_format: String
    let start_byte: Int, end_byte: Int
    let mask: String
    let possible_values: [HFValue]?
    let current_value_hex: String?
    let current_value_label: [String: String]?
    let current_value_label_h: [String: String]?
    let confidence: String?
    var id: String { "\(module)/\(group)/\(start_byte)/\(mask)/\(name)" }
    var values: [HFValue] { possible_values ?? [] }
    private var width: Int { end_byte - start_byte + 1 }
    /// Single-byte: any listed value. Multi-byte: only the full-byte mask with a real choice and codes of exactly 2n hex digits.
    var editable: Bool {
        guard value_format != "raw", !values.isEmpty else { return false }
        if start_byte == end_byte { return true }
        return end_byte > start_byte && mask == "11111111b" && values.count >= 2 && values.allSatisfy { $0.code.count == 2 * width }
    }
    var lowConfidence: Bool { confidence == "düşük" || ecu.contains("KOMBI") }
    var friendly: Bool { HFNames.table[name] != nil }
    @MainActor var title: String { HFNames.title(name) ?? name }
    @MainActor var info: String? { HFNames.info(name) }
    var titles: [String: String] { ["en": HFNames.table[name]?.en ?? name, "tr": HFNames.table[name]?.tr ?? name] }

    /// Current value code (unshifted), from the raw byte(s) and mask.
    var currentCode: String? {
        guard let h = current_value_hex else { return nil }
        if end_byte > start_byte { return h.count >= 2 * width ? String(h.prefix(2 * width)).uppercased() : nil }
        guard h.count >= 2, let b = UInt8(h.prefix(2), radix: 16),
              let m = UInt8(mask.replacingOccurrences(of: "b", with: ""), radix: 2), m != 0 else { return nil }
        return String(format: "%02X", (b & m) >> m.trailingZeroBitCount)
    }
    var currentRaw: String? { currentCode.flatMap { c in values.first { $0.code.uppercased() == c }?.raw } }
    @MainActor func currentText() -> String {
        if let c = currentCode, let v = values.first(where: { $0.code.uppercased() == c }) { return v.text }
        return (current_value_label_h ?? current_value_label).flatMap { $0[Loc.language] ?? $0["en"] } ?? currentCode.map { "0x\($0) " + s("(other)", "(diğer)") } ?? current_value_hex.map { "0x" + $0 } ?? "-"
    }
}

struct HFPopular: Decodable { let title_tr: String, title_en: String; let fields: [HFField]; let status: String? }
struct HFCategory: Decodable { let name_en: String?; let features: [HFField] }
struct HFCatalog: Decodable {
    let popular: [HFPopular]
    let categories: [String: HFCategory]
    static func load() -> HFCatalog? {
        Bundle.main.url(forResource: "gizli-ozellikler-katalog", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(HFCatalog.self, from: $0) }
    }
}

private struct Staging: Identifiable {
    let recipe: Recipe, entry: Recipe.Entry, initial: Int
    var id: String { entry.id }
}

private let technicalCategory = "Teknik (dahili)"

struct BMWFeaturesView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Int = {
        #if DEBUG
        return UserDefaults.standard.object(forKey: "initialFeatureTab") != nil ? UserDefaults.standard.integer(forKey: "initialFeatureTab") : 0
        #else
        return 0
        #endif
    }()
    @State private var catalog: HFCatalog?
    @State private var packages: HFPackageFile?
    @State private var restoreRecipe: Recipe?
    @State private var query = ""
    @State private var staged: [String: String] = [:]
    @State private var wizard: Staging?
    @State private var category: String?
    @State private var ecuFilter = ""
    @State private var onlyEditable = false
    @State private var hideTechnical = true
    @State private var ack = false
    @State private var queue: [String] = []
    @State private var queueTotal = 0

    private var allFields: [HFField] { catalog?.categories.values.flatMap(\.features) ?? [] }
    private var ecus: [String] { Set(allFields.map(\.ecu)).sorted() }
    private var byID: [String: HFField] {
        var d: [String: HFField] = [:]
        for f in (catalog?.popular.flatMap(\.fields) ?? []) + allFields { d[f.id] = f }
        return d
    }
    private func passes(_ f: HFField) -> Bool { (ecuFilter.isEmpty || f.ecu == ecuFilter) && (!onlyEditable || f.editable) }
    private var visibleCategories: [(key: String, cat: HFCategory)] {
        (catalog?.categories ?? [:]).filter { !(hideTechnical && $0.key == technicalCategory) }.map { ($0.key, $0.value) }.sorted { $0.key < $1.key }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                PageHeader(s("BMW Hidden Features", "BMW Gizli Özellikler"),
                           subtitle: s("Stage changes; the coding wizard applies them.", "Değişiklikleri hazırlayın; kodlama sihirbazı uygular."), icon: "slider.horizontal.3")
                SegmentedTabs(selection: $tab, items: [
                    .init(value: 0, title: s("For this car", "Bu araç için")),
                    .init(value: 1, title: s("All hidden features", "Tüm gizli özellikler")),
                    .init(value: 2, title: s("Backup / Restore", "Yedek / Geri Yükle")),
                    .init(value: 3, title: s("Verify (before/after)", "Doğrula (önce/sonra)")),
                ])
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding([.horizontal, .top], Theme.Space.xxl)
            .frame(maxWidth: Theme.contentMaxWidth + 2 * Theme.Space.xxl)
            if tab == 2 { BackupsView(restoreRecipe: restoreRecipe, embedded: true) }
            else if tab == 3 { HFVerifyView(fields: allFields) }
            else { features }
        }
        .task {
            if catalog == nil {
                catalog = await Task.detached { HFCatalog.load() }.value
                restoreRecipe = catalog.flatMap(Self.catalogRecipe)
            }
            if packages == nil { packages = await Task.detached { HFPackageFile.load() }.value }
        }
        .sheet(item: $wizard, onDismiss: { if !queue.isEmpty { Task { @MainActor in startNext() } } else { queueTotal = 0 } }) { w in
            CodingWizard(recipe: w.recipe, source: .entry(w.entry), initial: w.initial)
        }
        .onChange(of: model.requestedFeatureTab) { _, v in if let v { tab = v } }
        .onChange(of: staged.isEmpty) { if staged.isEmpty { ack = false } }
    }

    /// One editable single-byte field per (module, DID): restore puts back whole coding blocks of those DIDs.
    /// The title lists every field name of the DID and the options carry real value labels, so CodingDenyList sees the DID's content.
    private static func catalogRecipe(_ c: HFCatalog) -> Recipe? {
        let all = c.categories.values.flatMap(\.features)
        let names = Dictionary(grouping: all, by: { $0.module + $0.group }).mapValues { Array(Set($0.flatMap { [$0.name] + $0.values.flatMap { $0.label.values } })).sorted().joined(separator: ", ") }
        var seen: Set<String> = [], changes: [StagedChange] = []
        for f in all where f.editable && f.start_byte == f.end_byte {
            guard seen.insert(f.module + f.group).inserted, let first = f.values.first else { continue }
            let title = "DID \(f.group) of module \(f.module): " + (names[f.module + f.group] ?? "")
            changes.append(StagedChange(title: ["en": title, "tr": title], module: f.module, group: f.group, cafd: f.cafd, startByte: f.start_byte,
                                        mask: f.mask, options: f.values.map { .init(code: $0.code, label: $0.label) }, newCode: first.code))
        }
        return Recipe.staged(changes)?.recipe
    }

    private var features: some View {
        Page {
            SafetyBanner()
            Gate(level: \.hiddenFeatureRead)
            Callout(s("Confidence: high = decoded from the module's own CAFD and checked; medium = decoded, not verified on a car; low = label may be wrong (e.g. KOMBI modules may be mislabeled). Changes are only staged here; Apply sends them through the coding wizard and its safety checks.",
                      "Güven: yüksek = modülün kendi CAFD'sinden çözüldü ve doğrulandı; orta = çözüldü, araçta doğrulanmadı; düşük = etiket yanlış olabilir (örn. KOMBI modülleri yanlış etiketli olabilir). Değişiklikler burada yalnızca hazırlanır; Uygula, kodlama sihirbazı ve güvenlik kontrollerinden geçirir."),
                    tone: .accent)
            if tab == 1 {
                SearchField(s("Search name / value...", "Ara: ad / değer..."), text: $query)
                filters
            }
            pending
            content
        }
    }

    @ViewBuilder private var content: some View {
        if catalog == nil {
            SkeletonList(rows: 6)
        } else if tab == 0 {
            packageCards
        } else if !query.isEmpty {
            let q = query.lowercased()
            let hits = visibleCategories.flatMap(\.cat.features).filter { passes($0) && match($0, q) }
            SectionHeader(s("\(hits.count) results" + (hits.count > 100 ? " (first 100)" : ""), "\(hits.count) sonuç" + (hits.count > 100 ? " (ilk 100)" : "")))
            RowGroup { ForEach(hits.prefix(100)) { FieldRow(field: $0, staged: $staged) } }
        } else {
            categories
        }
    }

    private static let categoryOrder = ["lighting", "mirrors", "locking", "comfort", "doors", "driving", "wipers", "cluster", "media", "camera", "safety"]

    @ViewBuilder private var packageCards: some View {
        if let pk = packages {
            let index = Dictionary(allFields.map { ($0.module + "/" + $0.group + "/" + $0.name, $0) }, uniquingKeysWith: { a, _ in a })
            let supported = pk.features.filter { $0.status != "not_found" }
            ForEach(Self.categoryOrder.filter { pk.categories[$0] != nil }, id: \.self) { cat in
                let items = supported.filter { $0.category == cat }
                if !items.isEmpty {
                    SectionHeader(loc(pk.categories[cat] ?? [:]))
                    BentoGrid(minColumn: 420) {
                        ForEach(items, id: \.id) { p in packageCard(p, index) }
                    }
                }
            }
            let missing = pk.features.filter { $0.status == "not_found" }
            if !missing.isEmpty {
                SectionHeader(s("Not found on this car", "Bu araçta bulunamayanlar"))
                Text(s("These were researched but their fields are not in this car's catalog; nothing can be changed here.",
                       "Araştırıldı ancak alanları bu aracın kataloğunda yok; burada değiştirilemez.")).font(.secondary).foregroundStyle(Theme.textSecondary)
                RowGroup { ForEach(missing, id: \.id) { ListRow(loc($0.title), subtitle: $0.confidence_note.map(loc)) {} } }
            }
        } else { SkeletonList(rows: 6) }
    }

    private func packageCard(_ p: HFPackage, _ index: [String: HFField]) -> some View {
        let fields = p.settings.compactMap { index[$0.module + "/" + $0.group + "/" + $0.field] }
        let mine = fields.map(\.id).filter { staged[$0] != nil }.sorted()
        let risky = fields.contains { $0.lowConfidence && staged[$0.id] != nil }
        return Card(title: loc(p.title)) {
            Text(loc(p.description)).font(.secondary).foregroundStyle(Theme.textSecondary)
            if let n = p.confidence_note { Text(loc(n)).font(.micro).foregroundStyle(Theme.warn) }
            RowGroup {
                ForEach(p.settings, id: \.field) { st in
                    PackageSettingRow(setting: st, field: index[st.module + "/" + st.group + "/" + st.field], staged: $staged)
                }
            }
            Button(s("Stage all of this feature", "Bu özelliğin tümünü hazırla")) {
                queue = mine; queueTotal = mine.count; startNext()
            }.disabled(mine.isEmpty || queueTotal > 0 || (risky && !ack)).appButton(.primary)
            if risky && !ack { Text(s("Low-confidence field staged: tick the acknowledgement in Pending changes first.", "Düşük güvenli alan hazırlandı: önce Bekleyen değişiklikler'deki onayı işaretleyin.")).font(.micro).foregroundStyle(Theme.bad) }
        }
    }

    private var categories: some View {
        SplitPane(listWidth: 240) {
            RowGroup {
                ForEach(visibleCategories, id: \.key) { entry in
                    ListRow(s(entry.cat.name_en ?? entry.key, entry.key), selected: category == entry.key, action: { category = entry.key }) {
                        Badge("\(entry.cat.features.filter(passes).count)")
                    }
                }
            }
        } detail: {
            categoryDetail
        }
        .onAppear { fixCategory() }
        .onChange(of: hideTechnical) { fixCategory() }
        .onChange(of: catalog == nil) { fixCategory() }
    }

    private func fixCategory() {
        if category == nil || !visibleCategories.contains(where: { $0.key == category }) { category = visibleCategories.first?.key }
    }

    @ViewBuilder private var categoryDetail: some View {
        if let entry = visibleCategories.first(where: { $0.key == category }) {
            let feats = entry.cat.features.filter(passes)
            let ecuList = Dictionary(grouping: feats, by: \.ecu).keys.sorted()
            VStack(alignment: .leading, spacing: 8) {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: .sectionHeaders) {
                    ForEach(ecuList, id: \.self) { ecu in
                        Section {
                            RowGroup { ForEach(feats.filter { $0.ecu == ecu }.prefix(200)) { FieldRow(field: $0, staged: $staged, showECU: false) } }
                        } header: {
                            Text(ecu).font(.cardTitle).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(Theme.canvas)
                        }
                    }
                }
                if feats.count > 200 { Text(s("Use search to find more.", "Daha fazlası için arama kullanın.")).font(.micro).foregroundStyle(Theme.textTertiary) }
            }
        }
    }

    private var filters: some View {
        let active = !ecuFilter.isEmpty || onlyEditable || !hideTechnical
        return FilterBar(onClear: active ? { ecuFilter = ""; onlyEditable = false; hideTechnical = true } : nil) {
            FilterMenuChip("ECU", selection: $ecuFilter, options: ecus.map { ($0, $0) })
            ToggleChip(s("Only editable", "Yalnızca düzenlenebilir"), isOn: $onlyEditable)
            ToggleChip(s("Hide technical", "Teknik alanları gizle"), isOn: $hideTechnical)
        }
    }

    private func match(_ f: HFField, _ q: String) -> Bool {
        f.name.lowercased().contains(q) || f.title.lowercased().contains(q) || f.ecu.lowercased().contains(q) || f.values.contains { $0.text.lowercased().contains(q) || $0.raw.lowercased().contains(q) }
    }

    @ViewBuilder private var pending: some View {
        if !staged.isEmpty {
            let map = byID
            let risky = staged.keys.contains { map[$0]?.lowConfidence == true }
            let blocked = risky && !ack
            Card(title: s("Pending changes (not written)", "Bekleyen değişiklikler (yazılmadı)") + " (\(staged.count))", icon: "pencil.circle", tint: Palette.warn) {
                if queueTotal > 0 {
                    HStack {
                        ProgressView(value: Double(min(queueTotal - queue.count, queueTotal)), total: Double(queueTotal))
                        Badge("\(min(queueTotal - queue.count, queueTotal))/\(queueTotal)", tone: .accent)
                    }
                }
                if risky {
                    Callout(s("Some staged labels are low confidence or from KOMBI and may be wrong. Verify with the before/after diff first.",
                              "Bazı hazırlanan etiketler düşük güvenli veya KOMBI kaynaklı ve yanlış olabilir. Önce önce/sonra farkıyla doğrulayın."), tone: .bad)
                    Toggle(s("I understand these labels are unverified", "Bu etiketlerin doğrulanmadığını anlıyorum"), isOn: $ack)
                }
                RowGroup {
                    ForEach(staged.keys.sorted(), id: \.self) { id in
                        if let f = map[id] {
                            ListRow(f.title, subtitle: "\(f.currentText()) → \(f.values.first { $0.code.uppercased() == staged[id]?.uppercased() }?.text ?? "?")") {
                                HStack {
                                    Button(s("Apply", "Uygula")) { queue = []; queueTotal = 0; apply(f) }
                                        .disabled(f.lowConfidence && !ack).appButton(.primary)
                                    Button { staged[id] = nil } label: { Image(systemName: "xmark") }.appButton(.ghost)
                                }
                            }
                        }
                    }
                }
                HStack {
                    Button(s("Apply all in sequence", "Tümünü sırayla uygula")) {
                        queue = staged.keys.sorted(); queueTotal = queue.count; startNext()
                    }.disabled(blocked || queueTotal > 0).appButton(.primary)
                    Button(s("Clear", "Temizle")) { staged = [:]; queue = []; queueTotal = 0 }.appButton(.ghost)
                }
            }
        }
    }

    /// Opens the wizard for the next queued change; each one still goes through its own backup, dry run, confirmation and write.
    private func startNext() {
        let map = byID
        while !queue.isEmpty {
            let id = queue.removeFirst()
            if let f = map[id], staged[id] != nil { apply(f); return }
        }
        queueTotal = 0
    }

    /// Staged change -> single-entry recipe -> existing CodingWizard (CodingEngine gates unchanged).
    private func apply(_ f: HFField) {
        guard let code = staged[f.id] else { return }
        let change = StagedChange(title: f.titles, module: f.module, group: f.group, cafd: f.cafd, startByte: f.start_byte, endByte: f.end_byte, mask: f.mask,
                                  options: f.values.map { .init(code: $0.code, label: $0.label) }, newCode: code)
        guard let r = Recipe.staged([change]), let entry = r.recipe.entries.first else {
            model.errorText = s("This change cannot be represented as a coding entry.", "Bu değişiklik kodlama girdisine çevrilemedi.")
            queue = []; queueTotal = 0
            return
        }
        model.resetCoding()
        wizard = Staging(recipe: r.recipe, entry: entry, initial: r.selections[entry.id] ?? 0)
    }
}

private struct FieldRow: View {
    let field: HFField
    @Binding var staged: [String: String]
    var showECU = true

    private var tone: Tone { field.confidence == "yüksek" ? .good : field.confidence == "orta" ? .warn : .bad }
    private var selected: String { staged[field.id] ?? field.currentCode ?? field.values.first?.code ?? "" }
    private var isStaged: Bool { staged[field.id] != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(field.title).font(.system(size: 13, weight: .medium)).textSelection(.enabled)
                    if field.friendly {
                        Text(field.name).font(.mono).foregroundStyle(Theme.textSecondary).textSelection(.enabled)
                        if let info = field.info { Text(info).font(.secondary).foregroundStyle(Theme.textSecondary) }
                    }
                }
                Spacer()
                if isStaged { Badge(s("staged", "hazırlandı"), tone: .accent) }
                if field.lowConfidence {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad)
                        .help(s("Label may be wrong; verify with the before/after diff first.", "Etiket yanlış olabilir; önce önce/sonra farkıyla doğrulayın."))
                }
                if showECU { Badge(field.ecu, style: .outline) }
                Badge(field.confidence.map { s($0 == "yüksek" ? "high" : $0 == "orta" ? "medium" : "low", $0) } ?? "?", tone: tone)
            }
            HStack {
                (Text(s("Current: ", "Mevcut: ")) + valueText(field.currentText(), raw: field.currentRaw)).font(.secondary).foregroundStyle(Theme.textSecondary)
                Spacer()
                editor
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { if isStaged { Rectangle().fill(Theme.accent).frame(width: 3) } }
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    @ViewBuilder private var editor: some View {
        let binding = Binding(get: { selected }, set: { staged[field.id] = $0.uppercased() == field.currentCode?.uppercased() ? nil : $0 })
        if !field.editable {
            Text(field.current_value_hex.map { "0x" + $0 } ?? "-").font(.mono)
        } else if let r = HFDeny.reason(field) {
            DenyBadge(reason: r)
        } else if field.value_format == "bitfield", field.values.count == 2, let on = field.values.last?.code, let off = field.values.first?.code {
            Toggle("", isOn: Binding(get: { selected.uppercased() == on.uppercased() }, set: { binding.wrappedValue = $0 ? on : off })).labelsHidden()
        } else {
            Picker("", selection: binding) {
                if !field.values.contains(where: { $0.code.uppercased() == selected.uppercased() }) {
                    Text("0x\(selected) " + s("(unknown)", "(bilinmiyor)")).tag(selected)
                }
                ForEach(field.values, id: \.code) { Text($0.text).tag($0.code) }
            }.labelsHidden().frame(maxWidth: 260)
        }
    }
}

private struct PackageSettingRow: View {
    let setting: HFPackageSetting
    let field: HFField?
    @Binding var staged: [String: String]

    private var sorted: [(key: String, value: HFPackageValue)] { setting.values.sorted { $0.key < $1.key } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(loc(setting.label)).font(.system(size: 13, weight: .medium))
                    if let h = setting.help { Text(loc(h)).font(.secondary).foregroundStyle(Theme.textSecondary) }
                    Text(setting.field).font(.mono).foregroundStyle(Theme.textTertiary).textSelection(.enabled)
                }
                Spacer()
                if let f = field {
                    if staged[f.id] != nil { Badge(s("staged", "hazırlandı"), tone: .accent) }
                    if f.lowConfidence { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.bad) }
                } else { Badge(s("not in catalog", "katalogda yok"), tone: .bad) }
            }
            if let f = field { editorRow(f) }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .leading) { if let f = field, staged[f.id] != nil { Rectangle().fill(Theme.accent).frame(width: 3) } }
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }

    private func pkgText(_ code: String) -> (String, String?)? {
        sorted.first { $0.key.uppercased() == code.uppercased() }.map { (loc(["en": $0.value.en, "tr": $0.value.tr]), $0.value.raw) }
    }

    @ViewBuilder private func editorRow(_ f: HFField) -> some View {
        let selected = staged[f.id] ?? f.currentCode ?? f.values.first?.code ?? ""
        let binding = Binding(get: { selected }, set: { staged[f.id] = $0.uppercased() == f.currentCode?.uppercased() ? nil : $0 })
        let usable = sorted.filter { e in e.value.unverified != true && f.values.contains { v in v.code.uppercased() == e.key.uppercased() } }
        let research = sorted.filter { $0.value.unverified == true }
        HStack {
            let cur = f.currentCode.flatMap(pkgText)
            (Text(s("Current: ", "Mevcut: ")) + (cur.map { valueText($0.0, raw: $0.1) } ?? valueText(f.currentText(), raw: f.currentRaw)))
                .font(.secondary).foregroundStyle(Theme.textSecondary)
            Spacer()
            if !f.editable || usable.isEmpty {
                Text(f.current_value_hex.map { "0x" + $0 } ?? "-").font(.mono)
            } else if let r = HFDeny.reason(f) {
                DenyBadge(reason: r)
            } else if f.value_format == "bitfield", f.values.count == 2, let on = f.values.last?.code, let off = f.values.first?.code {
                Toggle("", isOn: Binding(get: { selected.uppercased() == on.uppercased() }, set: { binding.wrappedValue = $0 ? on : off })).labelsHidden()
            } else {
                Picker("", selection: binding) {
                    if !usable.contains(where: { $0.key.uppercased() == selected.uppercased() }) {
                        Text("0x\(selected) " + s("(other)", "(diğer)")).tag(selected)
                    }
                    ForEach(usable, id: \.key) { Text(loc(["en": $0.value.en, "tr": $0.value.tr])).tag($0.key.uppercased()) }
                }.labelsHidden().frame(maxWidth: 300)
            }
        }
        if !research.isEmpty {
            Text(s("Research-only, not in this car's catalog, cannot be written: ", "Araştırmaya dayalı, katalogda yok, yazılamaz: ")
                 + research.map { loc(["en": $0.value.en, "tr": $0.value.tr]) }.joined(separator: "; "))
                .font(.micro).foregroundStyle(Theme.textTertiary)
        }
    }
}
