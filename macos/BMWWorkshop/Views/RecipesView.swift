import BMWCore
import DiagTransport
import SwiftUI
import UniformTypeIdentifiers

private struct ApplyTarget: Identifiable {
    let recipe: Recipe
    let entry: Recipe.Entry
    var id: String { entry.id }
}

struct RecipesView: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var selected: String?
    @State private var deleting: String?
    @State private var applying: ApplyTarget?

    private var current: (file: String, recipe: Recipe)? { model.recipes.first { $0.file == selected } ?? model.recipes.first }

    var body: some View {
        Page {
            PageHeader(s("Recipes", "Tarifler"), subtitle: s("Coding recipes: read the current state, apply through the safety wizard.", "Kodlama tarifleri: mevcut durumu oku, güvenlik sihirbazıyla uygula."), icon: "list.bullet.clipboard") {
                Button(s("Import...", "İçe aktar...")) { importing = true }.appButton(.primary)
            }
            SafetyBanner()
            if model.recipes.isEmpty {
                EmptyState(icon: "list.bullet.clipboard", title: s("No recipes", "Tarif yok"),
                           message: s("Import a recipe .json file.", "Bir tarif .json dosyası içe aktarın."))
            } else {
                SplitPane(listWidth: 280) { list } detail: { detail }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            model.importRecipe(try? Data(contentsOf: url), fileName: url.lastPathComponent)
        }
        .sheet(item: $applying) { CodingWizard(recipe: $0.recipe, source: .entry($0.entry)) }
        .confirmationDialog(s("Delete this recipe?", "Bu tarif silinsin mi?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button(s("Delete", "Sil"), role: .destructive) { if let d = deleting { model.deleteRecipe(d) }; deleting = nil }
        }
        .onAppear { model.loadRecipes() }
    }

    private var list: some View {
        RowGroup {
            ForEach(model.recipes, id: \.file) { item in
                ListRow(item.recipe.name, subtitle: "\(item.recipe.entries.count) " + s("entries", "kayıt"), icon: "doc.text",
                        selected: current?.file == item.file, action: { selected = item.file; model.features = [] })
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if let (file, recipe) = current {
            Card(title: recipe.name, icon: "doc.text") {
                if let note = recipe.note { Text(note).font(.secondary).foregroundStyle(Theme.textSecondary) }
                HStack {
                    Button(s("Read state", "Durumu oku")) { model.readFeatures(recipe) }.disabled(!allowed(model, \.hiddenFeatureRead)).appButton(.primary)
                    Button(s("Delete", "Sil"), role: .destructive) { deleting = file }.appButton(.dangerOutline)
                    if model.busy { ProgressView().controlSize(.small) }
                }
                Gate(level: \.hiddenFeatureRead)
                RowGroup { ForEach(recipe.entries) { row($0, recipe) } }
            }
        }
    }

    private func row(_ entry: Recipe.Entry, _ recipe: Recipe) -> some View {
        let state = model.features.first { $0.id == entry.id }
        return ListRow(entry.label[Loc.language] ?? entry.label["en"] ?? entry.id, subtitle: String(format: "ECU %@ · DID %@", entry.ecu, entry.did), icon: "slider.horizontal.3") {
            HStack {
                statusBadge(state, entry)
                Button(s("Apply...", "Uygula...")) { model.resetCoding(); applying = ApplyTarget(recipe: recipe, entry: entry) }
                    .disabled(!allowed(model, \.codingWrite)).appButton()
            }
        }
    }

    @ViewBuilder private func statusBadge(_ state: FeatureState?, _ entry: Recipe.Entry) -> some View {
        switch state?.status {
        case nil: EmptyView()
        case .value(let bytes):
            let label = entry.option(for: bytes).flatMap { $0.label[Loc.language] ?? $0.label["en"] } ?? hex(bytes)
            Badge(label, tone: .good)
        case .unavailable: Badge(s("Unavailable", "Okunamadı"), tone: .warn)
        case .versionMismatch: Badge(s("CAFD differs", "CAFD farklı"), tone: .bad)
        }
    }
}
