import BMWCore
import SwiftUI
import UniformTypeIdentifiers

/// FA viewer: local edit, save and compare only. Nothing is written to the car.
struct VehicleOrderView: View {
    @Environment(AppModel.self) private var model
    @State private var fa: VehicleOrder?
    @State private var other: VehicleOrder?
    @State private var newSA = ""
    @State private var opening = false

    private var current: VehicleOrder? { fa ?? model.vehicleOrderParsed }

    var body: some View {
        Page {
            PageHeader(s("FA / VO", "FA / VO"), subtitle: s("Vehicle order: view, edit locally, save, compare.", "Araç sipariş listesi: görüntüle, yerel düzenle, kaydet, karşılaştır."), icon: "doc.text") {
                HStack {
                    Button(s("Read from car", "Araçtan oku")) { fa = nil; model.scanModules() }.disabled(!allowed(model, \.moduleScan)).appButton(.primary)
                    Button(s("Open file...", "Dosya aç...")) { opening = true }.appButton()
                }
            }
            Callout(s("VO coding and FA writing are not in this version: the VO rules live in BMW's encrypted CAFDs and our data does not contain them.",
                      "VO coding ve FA yazma bu sürümde yok: VO kuralları BMW'nin şifreli CAFD'lerinde; elimizdeki veri bunları içermiyor."), tone: .warn)
            Gate(level: \.moduleScan)
            if let v = current { order(v) }
            else if let raw = model.vehicleOrder { Card(title: s("Raw FA (not parseable)", "Ham FA (ayrıştırılamadı)")) { CodeBlock(hex(raw.data)) } }
            else { EmptyState(icon: "doc.text", title: s("No FA loaded", "FA yüklenmedi"), message: s("Read from the car or open a saved file.", "Araçtan okuyun veya kayıtlı dosya açın.")) }
            saved
            if let v = current, let other { compare(v, other) }
        }
        .onAppear { model.loadBackups() }
        .fileImporter(isPresented: $opening, allowedContentTypes: [.plainText, .data]) { r in
            guard case .success(let url) = r else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            fa = model.loadFA(url)
        }
    }

    private func order(_ v: VehicleOrder) -> some View {
        Card(title: v.text, icon: "doc.text") {
            KeyValueGrid([(s("Series", "Seri"), v.series), (s("Time criterion", "Zaman kriteri"), v.timeCriterion), (s("Type key", "Tip anahtarı"), v.typeKey),
                          (s("Paint", "Boya"), v.paint ?? "-"), (s("Upholstery", "Döşeme"), v.upholstery ?? "-"),
                          ("E-Wort", v.eWords.joined(separator: " ")), ("HO-Wort", v.hoWords.joined(separator: " "))])
            Text("SA (\(v.saCodes.count))").font(.secondary)
            FlowChips(v.saCodes.sorted()) { sa in
                var e = v; e.remove(sa: sa); fa = e
            }
            HStack {
                TextField(s("Add SA (3 chars)", "SA ekle (3 hane)"), text: $newSA).textFieldStyle(.roundedBorder).frame(maxWidth: 180)
                Button(s("Add", "Ekle")) { var e = v; if e.add(sa: newSA) { fa = e; newSA = "" } }.appButton()
                Button(s("Save", "Kaydet")) { model.saveFA(v, name: "fa-\(v.series).txt") }.appButton(.primary)
            }
        }
    }

    private var saved: some View {
        let files = model.store.faFiles(model.vin)
        return Group {
            if !files.isEmpty {
                Card(title: s("Saved FA files", "Kayıtlı FA dosyaları"), icon: "externaldrive") {
                    RowGroup {
                        ForEach(files, id: \.self) { f in
                            ListRow(f.lastPathComponent, icon: "doc", mono: true) {
                                HStack {
                                    Button(s("Open", "Aç")) { fa = model.loadFA(f) }.appButton()
                                    Button(s("Compare", "Karşılaştır")) { other = model.loadFA(f) }.appButton()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func compare(_ a: VehicleOrder, _ b: VehicleOrder) -> some View {
        let d = a.diff(b)
        return Card(title: s("Comparison (current → file)", "Karşılaştırma (güncel → dosya)"), icon: "arrow.left.arrow.right") {
            if d.added.isEmpty && d.removed.isEmpty && d.header.isEmpty { Badge(s("No differences", "Fark yok"), tone: .good) }
            if !d.added.isEmpty { Text("+ " + d.added.joined(separator: " ")).font(.mono).foregroundStyle(Theme.good) }
            if !d.removed.isEmpty { Text("− " + d.removed.joined(separator: " ")).font(.mono).foregroundStyle(Theme.bad) }
            ForEach(d.header, id: \.field) { Text("\($0.field): \($0.old) → \($0.new)").font(.mono) }
        }
    }
}

/// SA chips; tapping one removes it.
private struct FlowChips: View {
    let items: [String]
    let remove: (String) -> Void
    init(_ items: [String], remove: @escaping (String) -> Void) { (self.items, self.remove) = (items, remove) }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { sa in Button { remove(sa) } label: { Badge(sa + " ×", style: .outline) }.buttonStyle(.plain) }
        }
    }
}
