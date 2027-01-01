import BMWCore
import SwiftUI
import UniformTypeIdentifiers

private enum ECUTab: String, CaseIterable { case identity, svk, coding, raw, faults, backup }

private struct ModuleRestore2: Identifiable {
    let url: URL
    let recipe: Recipe
    var id: URL { url }
}

struct ECUManagerView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: UInt8?
    @State private var tab = ECUTab.identity

    var body: some View {
        Page {
            PageHeader(s("ECU Manager", "ECU Yöneticisi"), subtitle: s("Control units, versions, coding and faults.", "Kontrol üniteleri, sürümler, kodlama ve arızalar."), icon: "cpu") {
                if model.busy { ProgressView().controlSize(.small) }
            }
            toolbar
            Gate(level: \.moduleScan)
            Callout(s("SVT layout, FA/VO and coding block DIDs are not verified on a real car.",
                      "SVT yapısı, FA/VO ve kodlama bloğu DID'leri gerçek araçta doğrulanmadı."), tone: .warn)
            if !model.batch.isEmpty { batchCard }
            if model.modules.isEmpty {
                if model.busy { SkeletonList() }
                else if model.isConnected {
                    EmptyState(icon: "cpu", title: s("No modules listed", "Listelenen modül yok"),
                               message: s("Press Scan all to read the control units.", "Kontrol ünitelerini okumak için Tümünü tara'ya basın."))
                }
            } else {
                SplitPane(listWidth: 280) { tree } detail: { detail }
            }
        }
        .onChange(of: model.modules.map(\.address)) { _, a in if selected == nil || !a.contains(selected!) { selected = a.first } }
        .onAppear { selected = selected ?? model.modules.first?.address }
    }

    private var toolbar: some View {
        HStack {
            Button(s("Scan all", "Tümünü tara")) { model.scanModules() }.disabled(!allowed(model, \.moduleScan)).appButton(.primary)
            Button(s("Read all", "Tümünü oku")) { model.readAll() }.disabled(!allowed(model, \.hiddenFeatureRead)).appButton()
            Button(s("Full backup", "Tam yedek")) { model.createBackup() }.disabled(!allowed(model, \.hiddenFeatureRead)).appButton()
            Menu(s("Compare with backup...", "Yedekle karşılaştır...")) {
                ForEach(model.backups, id: \.url) { b in Button(b.url.lastPathComponent) { model.compareAllWithBackup(b.url) } }
            }
            .menuStyle(.button).fixedSize().disabled(!allowed(model, \.hiddenFeatureRead) || model.backups.isEmpty)
            Button(s("Export report", "Rapor dışa aktar")) { exportReport() }.disabled(model.modules.isEmpty).appButton()
        }
        .onAppear { model.loadBackups() }
    }

    private func exportReport() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ecu-report.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? model.exportECUReport().write(to: url, atomically: true, encoding: .utf8)
    }

    private var batchCard: some View {
        Card(title: s("Batch result", "Toplu işlem sonucu"), icon: "checklist") {
            ForEach(model.batch, id: \.ecu) { r in
                HStack {
                    Badge(String(format: "0x%02X", r.ecu) + " " + BMWModules.name(r.ecu), tone: r.ok ? .good : .bad)
                    Text(r.detail).font(.secondary).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var tree: some View {
        RowGroup {
            ForEach(model.modules) { m in
                ListRow(m.name, subtitle: String(format: "0x%02X", m.address) + (model.cafd(m.address).map { " · CAFD \($0)" } ?? ""), icon: "memorychip",
                        selected: selected == m.address, action: { selected = m.address }) {
                    if let n = model.moduleDTCs[m.address]?.count, n > 0 { Badge("\(n)", tone: .warn) }
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let m = model.modules.first(where: { $0.address == selected }) {
            Card(title: String(format: "0x%02X %@", m.address, m.name), icon: "memorychip") {
                SegmentedTabs(selection: $tab, items: [
                    .init(value: .identity, title: s("Identity", "Kimlik")), .init(value: .svk, title: "SVK"),
                    .init(value: .coding, title: s("Coding", "Kodlama")), .init(value: .raw, title: s("Raw blocks", "Ham bloklar")),
                    .init(value: .faults, title: s("Faults", "Arızalar")), .init(value: .backup, title: s("Backup", "Yedek")),
                ])
                switch tab {
                case .identity: identity(m)
                case .svk: svk(m)
                case .coding: CodingParamEditor(ecu: m.address).id(m.address)
                case .raw: RawBlockEditor(ecu: m.address).id(m.address)
                case .faults: faults(m.address)
                case .backup: ECUBackupTab(ecu: m.address)
                }
            }
        }
    }

    @ViewBuilder private func identity(_ m: ModuleInfo) -> some View {
        Button(s("Read identity", "Kimliği oku")) { model.identify(m.address) }.disabled(!allowed(model, \.moduleScan)).appButton()
        let i = model.identities[m.address]
        KeyValueGrid([("VIN", i?.vin ?? m.vin ?? "-"), ("SGBD (F150)", i?.sgbdIndex ?? "-"), (s("Serial (F18C)", "Seri (F18C)"), i?.serial ?? "-"),
                      (s("Session (F186)", "Oturum (F186)"), i?.activeSession.map { String(format: "%02X", $0) } ?? "-"),
                      (s("Programming counter", "Programlama sayacı"), i?.programmingCounter.map { "\($0)" + (i?.programmingMax.map { " / \($0)" } ?? "") } ?? "-"),
                      (s("Programming date", "Programlama tarihi"), i?.svkHeader?.programmingDate ?? "-")], columns: 2)
    }

    @ViewBuilder private func svk(_ m: ModuleInfo) -> some View {
        let list = model.identities[m.address]?.svk ?? m.svk
        RowGroup { ForEach(list.indices, id: \.self) { ListRow(list[$0].sgbmID, subtitle: list[$0].className + " · " + list[$0].version, icon: "shippingbox", mono: true) } }
        if list.isEmpty, let raw = m.svkRaw { CodeBlock(hex(raw), caption: "SVK") }
    }

    @ViewBuilder private func faults(_ ecu: UInt8) -> some View {
        HStack {
            Button(s("Read faults", "Arızaları oku")) { model.readModuleDTCs(ecu) }.disabled(!allowed(model, \.moduleScan)).appButton()
            Button(s("Clear (simulator)", "Sil (simülatör)")) { model.clearModuleDTCs(ecu) }
                .disabled(!allowed(model, \.codingWrite) || (model.moduleDTCs[ecu] ?? []).isEmpty).appButton(.dangerOutline)
        }
        if let list = model.moduleDTCs[ecu] {
            if list.isEmpty { Badge(s("No faults", "Arıza yok"), tone: .good) }
            RowGroup { ForEach(list.indices, id: \.self) { ListRow(list[$0].hex, subtitle: String(format: "status %02X", list[$0].status), icon: "exclamationmark.triangle", mono: true) } }
        }
    }
}

/// Backup against live for one module, and its per-ECU restore.
private struct ECUBackupTab: View {
    @Environment(AppModel.self) private var model
    let ecu: UInt8
    @State private var url: URL?
    @State private var restore: ModuleRestore2?

    private var chosen: URL? { url ?? model.backups.first?.url }

    var body: some View {
        if model.backups.isEmpty { Callout(s("No backups yet.", "Henüz yedek yok."), tone: .accent) }
        else {
            Picker(s("Backup", "Yedek"), selection: Binding(get: { chosen }, set: { url = $0 })) {
                ForEach(model.backups, id: \.url) { Text($0.url.lastPathComponent).tag(Optional($0.url)) }
            }
            HStack {
                Button(s("Compare with live", "Canlıyla karşılaştır")) { if let chosen { model.compareBackup(chosen, with: nil) } }
                    .disabled(!allowed(model, \.hiddenFeatureRead)).appButton()
                Button(s("Restore this ECU...", "Bu ECU'yu geri yükle...")) {
                    model.resetCoding()
                    if let chosen, let r = model.moduleRestoreRecipe(chosen, ecu: ecu) { restore = ModuleRestore2(url: chosen, recipe: r) }
                    else { model.errorText = s("No restorable coding blocks for this module.", "Bu modülde geri yüklenebilir kodlama bloğu yok.") }
                }
                .disabled(!allowed(model, \.codingWrite)).appButton(.destructive)
            }
            if let diff = model.backupDiff { DiffList(diffs: diff.filter { $0.ecu == ecu }) }
        }
        Color.clear.frame(height: 0)
            .sheet(item: $restore) { CodingWizard(recipe: $0.recipe, source: .restore($0.url)) }
    }
}
