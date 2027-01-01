import BMWCore
import DiagCore
import DiagTransport
import SwiftUI
import UniformTypeIdentifiers

func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02X", $0) }.joined(separator: " ") }
func ascii(_ bytes: [UInt8]) -> String { String(bytes.map { (32..<127).contains($0) ? Character(UnicodeScalar($0)) : "." }) }

/// Shows why an action is blocked or risky for the current transport.
struct Gate: View {
    @Environment(AppModel.self) private var model
    let level: KeyPath<TransportCapabilities, SupportLevel>

    var body: some View {
        switch model.capabilities?[keyPath: level] {
        case nil: ConnectHint()
        case .no, .forbidden: note(s("This adapter does not support this.", "Bu adaptör bunu desteklemiyor."), bad: true)
        case .unreliable, .experimental, .slow:
            note(s("Slow or unreliable on this adapter; results may be incomplete.", "Bu adaptörde yavaş veya güvenilmez; sonuçlar eksik olabilir."))
        case .yes: EmptyView()
        }
    }

    private func note(_ text: String, bad: Bool = false) -> some View {
        Callout(text, tone: bad ? .bad : .warn, icon: bad ? "nosign" : nil)
    }
}

@MainActor func allowed(_ model: AppModel, _ level: KeyPath<TransportCapabilities, SupportLevel>) -> Bool {
    guard model.isConnected, !model.busy, let support = model.capabilities?[keyPath: level] else { return false }
    return support != .no && support != .forbidden
}

/// Always-visible write safety state. Informational only; the engine enforces the locks.
struct SafetyBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let support = model.capabilities?.codingWrite
        let blocked = !model.isConnected || support == .no || support == .forbidden
        HStack(spacing: 14) {
            IconTile(blocked ? "lock.fill" : "exclamationmark.shield.fill", tone: blocked ? .bad : .warn, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(!model.isConnected ? s("WRITING LOCKED: not connected", "YAZMA KİLİTLİ: bağlantı yok")
                     : blocked ? s("WRITING LOCKED: adapter cannot write", "YAZMA KİLİTLİ: adaptör yazamaz")
                     : s("RESTRICTED: simulator writing only", "KISITLI: yalnızca simülatöre yazma"))
                    .font(.system(size: 15, weight: .bold))
                Text(s("Writing is enabled only on the simulator (ecusim on 127.0.0.1). Real cars are read only in this version.",
                       "Yazma yalnızca simülatörde açık (127.0.0.1 üzerinde ecusim). Bu sürümde gerçek araçlar salt okunur."))
                    .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Badge(s("Simulator only", "Yalnız simülatör"), tone: blocked ? .bad : .warn, style: .solid)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(blocked ? .bad : .warn)
        .accessibilityElement(children: .combine)
    }
}

fileprivate struct ModuleRestore: Identifiable {
    let url: URL
    let recipe: Recipe
    var id: URL { url }
}

fileprivate struct RestoreFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct CodingWizard: View {
    enum Source { case entry(Recipe.Entry), restore(URL) }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let recipe: Recipe
    let source: Source
    @State private var value: Int
    @State private var confirmed = false

    init(recipe: Recipe, source: Source, initial: Int = 0) {
        self.recipe = recipe; self.source = source; _value = State(initialValue: initial)
    }

    private var current: Int { model.codingPlan == nil ? 1 : confirmed ? 3 : 2 }

    var body: some View {
        VStack(spacing: 0) {
            StepIndicator([s("Prepare", "Hazırla"), s("Review", "İncele"), s("Write", "Yaz")], current: current)
                .padding(12)
                .frame(maxWidth: .infinity)
                .background(.bar)
            Page {
                SafetyBanner()
                prepareCard
                if let plan = model.codingPlan {
                    diffCard(plan)
                    writeCard
                }
                if let message = model.codingMessage { Callout(message, tone: .accent) }
                if let error = model.errorText { Callout(error, tone: .bad) }
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(s("Close", "Kapat")) { dismiss() }.disabled(model.busy).appButton()
            }
            .padding(12)
            .background(.bar)
        }
        .background(Theme.canvas)
        .frame(width: 640, height: 700)
        .interactiveDismissDisabled(model.busy)
        .onChange(of: value) { model.resetCoding() }
    }

    private var prepareCard: some View {
        Card(title: s("1. Backup and dry run", "1. Yedek ve ön izleme")) {
            switch source {
            case .entry(let entry):
                Picker(entry.label[Loc.language] ?? entry.label["en"] ?? entry.id, selection: $value) {
                    ForEach(entry.values.indices, id: \.self) { Text(entry.values[$0].label[Loc.language] ?? entry.values[$0].label["en"] ?? "").tag($0) }
                }
            case .restore(let url):
                Text(url.lastPathComponent).font(.mono)
                Text(s("Only DIDs listed in the selected recipe are restored.", "Yalnızca seçili tarifteki DID'ler geri yüklenir."))
            }
            Button(s("Prepare", "Hazırla")) {
                confirmed = false
                switch source {
                case .entry(let entry): model.planCoding(recipe, entry, entry.values[value])
                case .restore(let url): model.planRestore(recipe, url)
                }
            }
            .disabled(!allowed(model, \.codingWrite))
            .appButton(model.codingPlan == nil ? .primary : .secondary)
        }
    }

    private func diffCard(_ plan: CodingPlan) -> some View {
        Card(title: s("2. Differences (nothing written yet)", "2. Farklar (henüz yazılmadı)")) {
            ForEach(plan.changes) { c in
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(format: "ECU %02X · DID %04X · byte ", c.ecu, c.did) + c.changedOffsets.map(String.init).joined(separator: ", ")).font(.mono)
                    ByteDiff(old: c.old, new: c.new, highlight: Set(c.changedOffsets))
                }
            }
            Badge(s("Backup: ", "Yedek: ") + plan.backup.lastPathComponent, icon: "externaldrive")
        }
    }

    private var writeCard: some View {
        Card(title: s("3. Confirm and write", "3. Onayla ve yaz"), tint: Palette.bad) {
            Toggle(s("I checked the differences. A failed write can damage a module.",
                     "Farkları kontrol ettim. Başarısız yazma modüle zarar verebilir."), isOn: $confirmed)
            Button(s("Write", "Yaz")) { model.executeCoding(recipe, confirmed: confirmed) }
                .disabled(!confirmed || !allowed(model, \.codingWrite))
                .appButton(.destructive, large: true)
        }
    }
}

@MainActor func codingText(_ error: CodingError) -> String {
    func lock(_ l: CodingLock) -> String {
        switch l {
        case .realCarDisabled: s("Real-car writing is disabled in this version.", "Bu sürümde gerçek araca yazma kapalı.")
        case .recipeNotSimulatorVerified: s("The recipe has not been verified on the simulator.", "Tarif simülatörde doğrulanmadı.")
        case .adapter: s("This adapter cannot write coding.", "Bu adaptör kodlama yazamaz.")
        case .signedCoding: s("Signed coding or unknown model year: read only.", "İmzalı kodlama veya bilinmeyen model yılı: salt okunur.")
        case .lowVoltage(let v): s("Voltage too low", "Voltaj düşük") + String(format: ": %.1f V < %.1f V", v, CodingLock.minimumVoltage)
        case .ignitionOff: s("Ignition off or engine ECU silent.", "Kontak kapalı veya motor beyni yanıt vermiyor.")
        }
    }
    return switch error {
    case .locked(let locks): locks.map(lock).joined(separator: "\n")
    case .denied(let why): s("Forbidden: ", "Yasak: ") + why
    case .notInRecipe: s("Not part of the loaded recipe.", "Yüklü tarifte yok.")
    case .versionMismatch: s("CAFD version does not match", "CAFD sürümü uyuşmuyor")
    case .unknownValue: s("Value is not in the recipe.", "Değer tarifte yok.")
    case .nothingToChange: s("Nothing to change.", "Değişecek bir şey yok.")
    case .backupFailed(let why): s("Backup failed, nothing written: ", "Yedek başarısız, hiçbir şey yazılmadı: ") + why
    case .backupMismatch(let why): s("Backup cannot be used: ", "Yedek kullanılamaz: ") + why
    case .notConfirmed: s("Not confirmed.", "Onaylanmadı.")
    case .stale: s("The car changed since the preview. Prepare again.", "Ön izlemeden sonra araç değişti. Yeniden hazırlayın.")
    case .securityAccessUnavailable: s("The module requires security access; writing is blocked.", "Modül güvenlik erişimi istiyor; yazma engellendi.")
    case .rolledBack(let why): s("Write failed; the old data was restored and verified. ", "Yazma başarısız; eski veri geri yüklendi ve doğrulandı. ") + why
    case .rollbackFailed(let backup, let why):
        s("ROLLBACK FAILED. Restore from backup ", "GERİ ALMA BAŞARISIZ. Şu yedekten geri yükleyin: ") + backup.lastPathComponent + ". " + why
    }
}

struct BackupsView: View {
    @Environment(AppModel.self) private var model
    /// When set (hidden-feature catalog), replaces the recipe picker.
    var restoreRecipe: Recipe? = nil
    var embedded = false
    @State fileprivate var file = ""
    @State fileprivate var restoring: RestoreFile?
    @State fileprivate var viewing: RestoreFile?
    @State fileprivate var deleting: RestoreFile?
    @State fileprivate var moduleRestore: ModuleRestore?

    fileprivate var recipe: Recipe? { restoreRecipe ?? model.recipes.first { $0.file == file }?.recipe }

    var body: some View {
        Page {
            if embedded {
                HStack {
                    Spacer()
                    if model.busy { ProgressView().controlSize(.small) }
                    createButton
                }
            } else {
                PageHeader(s("Backups", "Yedekler"), subtitle: s("Coding backups with SHA256 check.", "SHA256 kontrollü kodlama yedekleri."), icon: "externaldrive") {
                    HStack {
                        if model.busy { ProgressView().controlSize(.small) }
                        createButton
                    }
                }
            }
            SafetyBanner()
            Gate(level: \.hiddenFeatureRead)
            newBackup
            if let diff = model.backupDiff { Card(title: s("Comparison", "Karşılaştırma"), icon: "arrow.left.arrow.right") { DiffList(diffs: diff) } }
            if model.backups.isEmpty {
                EmptyState(icon: "externaldrive", title: s("No backups yet.", "Henüz yedek yok."),
                           message: s("Create a full backup before changing anything.", "Bir şey değiştirmeden önce tam yedek alın."))
            } else {
                RowGroup {
                    ForEach(model.backups, id: \.url) { item in backupRow(item) }
                }
            }
        }
        .sheet(item: $restoring) { item in
            if let recipe { CodingWizard(recipe: recipe, source: .restore(item.url)) }
        }
        .sheet(item: $moduleRestore) { CodingWizard(recipe: $0.recipe, source: .restore($0.url)) }
        .sheet(item: $viewing) { BackupContent(url: $0.url) }
        .confirmationDialog(s("Delete this backup?", "Bu yedek silinsin mi?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(s("Delete", "Sil"), role: .destructive) { if let d = deleting { model.deleteBackup(d.url) }; deleting = nil }
        }
        .onAppear { model.loadBackups(); model.loadRecipes() }
    }
}

extension BackupsView {
    fileprivate var createButton: some View {
        Button(s("Create full backup", "Tam yedek al")) { model.createBackup() }.disabled(!allowed(model, \.hiddenFeatureRead))
            .appButton(.primary)
    }
    fileprivate var newBackup: some View {
        Card(title: s("New backup", "Yeni yedek"), icon: "externaldrive.badge.plus") {
            KeyValueGrid([("VIN", model.vin)])
            if restoreRecipe == nil {
                Picker(s("Recipe for restore", "Geri yükleme tarifi"), selection: $file) {
                    Text("-").tag("")
                    ForEach(model.recipes, id: \.file) { Text($0.recipe.name).tag($0.file) }
                }
            } else {
                Callout(s("Restore covers the coding blocks (DIDs) of catalog modules only. Blocks containing immobilizer/key/mileage fields are never restored.", "Geri yükleme yalnızca katalogdaki modüllerin kodlama bloklarını (DID) kapsar. İmmobilizer/anahtar/kilometre alanı içeren bloklar geri yüklenmez."), tone: .accent)
            }
        }
    }

    fileprivate func backupRow(_ item: (url: URL, ok: Bool?)) -> some View {
        ListRow(item.url.lastPathComponent, icon: "doc.badge.clock", mono: true) {
            HStack {
                if let ok = item.ok {
                    Badge(ok ? s("SHA256 OK", "SHA256 doğru") : s("SHA256 MISMATCH", "SHA256 UYUŞMUYOR"),
                          icon: ok ? "checkmark.seal.fill" : "xmark.seal.fill", tone: ok ? .good : .bad)
                }
                Button(s("Verify", "Doğrula")) { model.verifyBackup(item.url) }.appButton()
                Button(s("Content", "İçerik")) { viewing = RestoreFile(url: item.url) }.appButton()
                Menu(s("Compare", "Karşılaştır")) {
                    Button(s("With live car", "Canlı araçla")) { model.compareBackup(item.url, with: nil) }.disabled(!allowed(model, \.hiddenFeatureRead))
                    ForEach(model.backups.filter { $0.url != item.url }, id: \.url) { other in
                        Button(other.url.lastPathComponent) { model.compareBackup(item.url, with: other.url) }
                    }
                }
                .menuStyle(.button).fixedSize()
                Menu(s("Restore ECU", "ECU geri yükle")) {
                    ForEach(model.loadBackupFile(item.url)?.addresses ?? [], id: \.self) { ecu in
                        Button(String(format: "0x%02X ", ecu) + BMWModules.name(ecu)) {
                            model.resetCoding()
                            if let r = model.moduleRestoreRecipe(item.url, ecu: ecu) { moduleRestore = ModuleRestore(url: item.url, recipe: r) }
                            else { model.errorText = s("No restorable coding blocks for this module.", "Bu modülde geri yüklenebilir kodlama bloğu yok.") }
                        }
                    }
                }
                .menuStyle(.button).fixedSize().disabled(!allowed(model, \.codingWrite))
                Button(s("Delete", "Sil"), role: .destructive) { deleting = RestoreFile(url: item.url) }.appButton(.dangerOutline)
                Button(s("Restore...", "Geri yükle...")) { model.resetCoding(); restoring = RestoreFile(url: item.url) }
                    .disabled(recipe == nil || !allowed(model, \.codingWrite))
                    .appButton()
            }
        }
    }
}

/// Block differences: ECU / DID / changed bytes.
struct DiffList: View {
    let diffs: [BlockDiff]

    var body: some View {
        if diffs.isEmpty { Badge(s("No differences", "Fark yok"), icon: "checkmark.circle.fill", tone: .good) }
        ForEach(diffs.indices, id: \.self) { i in
            let d = diffs[i]
            VStack(alignment: .leading, spacing: 4) {
                Text(String(format: "ECU %02X · DID %04X · ", d.ecu, d.did) + (d.old == nil ? s("only in new", "yalnız yenide") : d.new == nil ? s("only in old", "yalnız eskide") : s("byte ", "bayt ") + d.changedOffsets.map(String.init).joined(separator: ", "))).font(.mono)
                if let o = d.old, let n = d.new { ByteDiff(old: o, new: n, highlight: Set(d.changedOffsets)) }
            }
        }
    }
}

fileprivate struct BackupContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let url: URL

    var body: some View {
        VStack(spacing: 0) {
            Page {
                if let b = model.loadBackupFile(url) {
                    KeyValueGrid([("VIN", b.vin), (s("Date", "Tarih"), b.date.formatted()), (s("Modules", "Modüller"), "\(b.modules.count)")])
                    ForEach(b.modules, id: \.address) { m in
                        Card(title: "0x\(m.address) \(m.name)") {
                            CodeBlock(m.blocks.keys.sorted().map { "\($0): " + (m.blocks[$0] ?? "") }.joined(separator: "\n"))
                        }
                    }
                } else {
                    Callout(s("Backup failed the SHA256 check.", "Yedek SHA256 kontrolünü geçemedi."), tone: .bad)
                }
            }
            HStack { Spacer(); Button(s("Close", "Kapat")) { dismiss() }.appButton() }.padding(12).background(.bar)
        }
        .background(Theme.canvas)
        .frame(width: 640, height: 600)
    }
}
