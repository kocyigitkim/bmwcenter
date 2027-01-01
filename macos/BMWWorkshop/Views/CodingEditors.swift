import BMWCore
import SwiftUI

/// A prepared recipe entry; presented in CodingWizard (the only write path).
struct WizardJob: Identifiable {
    let recipe: Recipe
    let entry: Recipe.Entry
    let initial: Int
    var id: String { entry.id }
    init(_ built: RecipeFactory.Built) { (recipe, entry, initial) = (built.recipe, built.entry, built.index) }
}

@MainActor private func label(_ l: [String: String]) -> String { l[Loc.language] ?? l["en"] ?? l.values.first ?? "" }

/// CAFD-driven parameters: catalog fields of one DID of the module.
struct CodingParamEditor: View {
    @Environment(AppModel.self) private var model
    let ecu: UInt8
    @State private var did: UInt16?
    @State private var picked: [CatalogField: String] = [:]
    @State private var job: WizardJob?

    private var dids: [UInt16] { Set(model.catalogFields.filter { $0.ecu == ecu }.map(\.did)).sorted() }
    private var current: UInt16? { did ?? dids.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if dids.isEmpty {
                Callout(s("No catalog fields for this module.", "Bu modül için katalog alanı yok."), tone: .accent)
            } else {
                HStack {
                    Picker("DID", selection: Binding(get: { current ?? 0 }, set: { did = $0 })) {
                        ForEach(dids, id: \.self) { Text(String(format: "%04X", $0)).tag($0) }
                    }.fixedSize()
                    Button(s("Read coding blocks", "Kodlama bloklarını oku")) { model.dumpCoding(ecu) }
                        .disabled(!allowed(model, \.hiddenFeatureRead)).appButton()
                }
                if let current { fields(current) }
            }
        }
        .sheet(item: $job) { CodingWizard(recipe: $0.recipe, source: .entry($0.entry), initial: $0.initial) }
    }

    private func fields(_ did: UInt16) -> some View {
        let block = model.dumps[ecu]?.blocks[did]
        return RowGroup {
            ForEach(CodingCatalog.fields(model.catalogFields, module: ecu, did: did), id: \.self) { f in
                let now = block.flatMap { CodingCatalog.decode(f, block: $0) }
                let code = picked[f] ?? now?.code ?? f.values.first?.code ?? ""
                let built = RecipeFactory.field(f, newCode: code)
                let deny = built.flatMap { CodingDenyList.reason($0.entry) }
                ListRow(f.name, subtitle: s("Current: ", "Mevcut: ") + (now.map { $0.label.map(label) ?? "0x" + $0.code } ?? "-"), icon: "slider.horizontal.3") {
                    HStack {
                        if let deny { DenyBadge(reason: deny) } else if f.editable {
                            Picker("", selection: Binding(get: { code }, set: { picked[f] = $0 })) {
                                ForEach(f.values, id: \.code) { Text(label($0.label)).tag($0.code) }
                            }.labelsHidden().frame(maxWidth: 220)
                            Button(s("Prepare", "Hazırla")) { model.resetCoding(); job = built.map(WizardJob.init) }
                                .disabled(built == nil || now == nil || now?.code.uppercased() == code.uppercased()).appButton()
                        }
                    }
                }
            }
        }
    }
}

/// Byte / bit editor of one coding block; changes go RecipeFactory.raw -> CodingWizard -> CodingEngine.
struct RawBlockEditor: View {
    @Environment(AppModel.self) private var model
    let ecu: UInt8
    @State private var did: UInt16?
    @State private var edit: [UInt8] = []
    @State private var index = 0
    @State private var job: WizardJob?

    private var blocks: [UInt16: [UInt8]] { model.dumps[ecu]?.blocks ?? [:] }
    private var current: UInt16? { did ?? blocks.keys.sorted().first }
    private var old: [UInt8] { current.flatMap { blocks[$0] } ?? [] }
    private var changed: Set<Int> { Set(old.indices.filter { $0 < edit.count && edit[$0] != old[$0] }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !blocks.isEmpty {
                    Picker("DID", selection: Binding(get: { current ?? 0 }, set: { did = $0; edit = blocks[$0] ?? []; index = 0 })) {
                        ForEach(blocks.keys.sorted(), id: \.self) { Text(String(format: "%04X", $0)).tag($0) }
                    }.fixedSize()
                }
                Button(s("Read coding blocks", "Kodlama bloklarını oku")) { model.dumpCoding(ecu) }.disabled(!allowed(model, \.hiddenFeatureRead)).appButton()
            }
            if blocks.isEmpty { Callout(s("Read the coding blocks first.", "Önce kodlama bloklarını okuyun."), tone: .accent) } else { editor }
        }
        .onAppear { edit = old }
        .onChange(of: model.dumps[ecu]) { edit = old }
        .sheet(item: $job) { CodingWizard(recipe: $0.recipe, source: .entry($0.entry), initial: $0.initial) }
    }

    private var editor: some View {
        let built = current.flatMap { d in model.cafd(ecu).flatMap { RecipeFactory.raw(module: ecu, did: d, old: old, new: edit, cafd: $0, names: model.catalogNames(ecu, d)) } }
        let deny = built.flatMap { CodingDenyList.reason($0.entry) } ?? current.flatMap { $0 == 0 ? nil : BMWDID.writableCodingBlocks.contains($0) ? nil : "DID outside the coding block range" }
        return VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(38), spacing: 4), count: 16), alignment: .leading, spacing: 4) {
                ForEach(edit.indices, id: \.self) { i in
                    TextField("", text: Binding(get: { String(format: "%02X", edit[i]) }, set: { if let v = UInt8($0.prefix(2), radix: 16) { edit[i] = v } }))
                        .textFieldStyle(.roundedBorder).font(.mono).multilineTextAlignment(.center)
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(changed.contains(i) ? Theme.accent : (i == index ? Theme.textSecondary : .clear), lineWidth: 1.5))
                        .onTapGesture { index = i }
                }
            }
            if index < edit.count {
                HStack(spacing: 6) {
                    Text(s("Byte ", "Bayt ") + "\(index)").font(.secondary)
                    ForEach((0..<8).reversed(), id: \.self) { bit in
                        Toggle("\(bit)", isOn: Binding(get: { edit[index] >> UInt8(bit) & 1 == 1 }, set: { edit[index] = $0 ? edit[index] | 1 << UInt8(bit) : edit[index] & ~(1 << UInt8(bit)) }))
                            .toggleStyle(.button).font(.mono)
                    }
                }
            }
            if !changed.isEmpty { ByteDiff(old: old, new: edit, highlight: changed) }
            HStack {
                if let deny { DenyBadge(reason: deny) }
                if model.cafd(ecu) == nil { Badge(s("No CAFD in SVK", "SVK'da CAFD yok"), tone: .warn) }
                Button(s("Reset", "Sıfırla")) { edit = old }.disabled(changed.isEmpty).appButton()
                Button(s("Prepare", "Hazırla")) { model.resetCoding(); job = built.map(WizardJob.init) }
                    .disabled(built == nil || deny != nil || !allowed(model, \.codingWrite)).appButton(.primary)
            }
        }
    }
}
