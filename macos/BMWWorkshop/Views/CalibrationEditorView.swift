import BMWCore
import Charts
import ECUSimCore
import SwiftUI
import UniformTypeIdentifiers

private enum CalTab: String { case table, chart, surface, hex, diff }

/// Offline editor: edits live in memory; only "Save as" writes a file. Nothing here talks to the car except the flash wizard.
struct CalibrationEditorView: View {
    @Environment(AppModel.self) private var model
    @State private var image: BinaryImage?
    @State private var file: MapDefinitionFile?
    @State private var selected: String?
    @State private var tab = CalTab.table
    @State private var query = ""
    @State private var message: String?
    @State private var picking: UTType?
    @State private var flashing = false

    private var map: MapDefinition? { file?.maps.first { $0.id == selected } ?? file?.maps.first }
    private var providers: [any ChecksumProvider] { (file?.checksums ?? []).compactMap(ChecksumDefinition.provider) }

    var body: some View {
        Page {
            PageHeader(s("Calibration Editor (offline)", "Kalibrasyon Editörü (çevrimdışı)"), subtitle: s("Open a binary and a map definition; edits stay in memory until Save as.", "Bir bin ve harita tanımı açın; düzenlemeler Farklı kaydet'e kadar bellekte kalır."), icon: "tablecells") {
                HStack {
                    Button(s("Open .bin", "Bin aç")) { picking = .data }.appButton()
                    Button(s("Open definition", "Tanım aç")) { picking = .json }.appButton()
                    Button(s("Load demo", "Demo yükle")) { loadDemo() }.appButton(.primary)
                }
            }
            if let message { Callout(message, tone: .accent) }
            if let image, let file {
                if !file.matches(image) { Callout(s("This definition does not match the image.", "Bu tanım imajla eşleşmiyor."), tone: .warn) }
                SplitPane(listWidth: 280) { list(file, image) } detail: { detail(image) }
                bottomBar(image)
            } else {
                EmptyState(icon: "tablecells", title: s("Nothing open", "Açık dosya yok"), message: s("Load the demo, or open a .bin and a definition (JSON or XDF).", "Demoyu yükleyin veya bir .bin ile tanım (JSON/XDF) açın."))
            }
        }
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }), allowedContentTypes: [.data, .json, .xml, .plainText]) { r in
            guard case .success(let url) = r else { return }
            open(url)
        }
        #if DEBUG
        .onAppear { if UserDefaults.standard.bool(forKey: "uiSmoke") { loadDemo() } }
        #endif
        .sheet(isPresented: $flashing) { FlashWizard(image: image?.bytes, name: image?.name ?? "") }
    }

    private func open(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        do {
            switch url.pathExtension.lowercased() {
            case "json": file = try MapDefinitionFile.load(data)
            case "xdf": file = try XDFImport.parse(data)
            default: image = BinaryImage(data: data, name: url.lastPathComponent)
            }
            selected = nil
            message = nil
        } catch { message = "\(error)" }
    }

    private func loadDemo() {
        guard let url = Bundle.main.url(forResource: "sim-dme-demo.mapdef", withExtension: "json"), let data = try? Data(contentsOf: url) else { return }
        file = try? MapDefinitionFile.load(data)
        let bytes = model.lastFlashRead.flatMap { try? Data(contentsOf: $0) } ?? Data(SimFlash.demoImage(swfl: 0x0000_2012, version: [7, 1, 0]))
        image = BinaryImage(data: bytes, name: "sim-dme-demo.bin")
        selected = nil
        message = nil
    }

    private func list(_ f: MapDefinitionFile, _ img: BinaryImage) -> some View {
        VStack(spacing: 8) {
            SearchField(s("Search maps...", "Harita ara..."), text: $query)
            RowGroup {
                ForEach(f.maps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || ($0.category ?? "").localizedCaseInsensitiveContains(query) }, id: \.id) { m in
                    ListRow(m.name, subtitle: m.category, icon: m.isReadOnly ? "lock" : "square.grid.3x3", selected: map?.id == m.id, action: { selected = m.id }) {
                        HStack {
                            if !m.changedCells(in: img).isEmpty { Badge(s("changed", "değişti"), tone: .accent) }
                            if m.isReadOnly { Badge(s("read-only", "salt okunur"), tone: .warn) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func detail(_ img: BinaryImage) -> some View {
        Card(title: map?.name ?? "") {
            SegmentedTabs(selection: $tab, items: [.init(value: .table, title: s("Table", "Tablo")), .init(value: .chart, title: "2D"), .init(value: .surface, title: "3D"),
                                                   .init(value: .hex, title: "Hex"), .init(value: .diff, title: s("Diff", "Fark"))])
            if let m = map {
                if let r = CalibrationDenyList.reason(m) { Badge(s("Read-only (safety list): ", "Salt okunur (güvenlik listesi): ") + r, tone: .bad) }
                else if m.isReadOnly { Badge(s("Read-only", "Salt okunur"), tone: .warn) }
                switch tab {
                case .table: MapTableView(map: m, image: Binding(get: { img }, set: { image = $0 }), message: $message)
                case .chart: chart(m, img)
                case .surface: MapSurfaceView(cells: m.cells(in: img)).frame(height: 360)
                case .hex: HexView(image: img, start: (m.address.hexInt ?? 0) - m.base)
                case .diff: diffView(img)
                }
            }
        }
    }

    private func chart(_ m: MapDefinition, _ img: BinaryImage) -> some View {
        let cells = m.cells(in: img), xs = m.axis(m.x, in: img)
        return Chart {
            ForEach(cells.indices, id: \.self) { r in
                ForEach(cells[r].indices, id: \.self) { c in
                    LineMark(x: .value("x", c < xs.count ? xs[c] : Double(c)), y: .value("v", cells[r][c]), series: .value("row", "\(r)"))
                        .foregroundStyle(by: .value("row", "\(r)"))
                }
            }
        }
        .frame(height: 320)
    }

    private func diffView(_ img: BinaryImage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(img.diff().count) " + s("changed ranges", "değişen aralık")).font(.secondary)
            ForEach(img.diff().prefix(200), id: \.start) { Text(String(format: "0x%05X  +%d", $0.start, $0.count)).font(.mono) }
            ForEach(file?.maps ?? [], id: \.id) { m in
                let n = m.changedCells(in: img).count
                if n > 0 { Text("\(m.name): \(n) " + s("cells", "hücre")).font(.mono) }
            }
        }
    }

    private func bottomBar(_ img: BinaryImage) -> some View {
        let ok = providers.allSatisfy { $0.verify(img) }
        return HStack {
            Badge(providers.isEmpty ? s("No checksum", "Checksum yok") : ok ? s("Checksum OK", "Checksum doğru") : s("Checksum invalid", "Checksum hatalı"),
                  tone: providers.isEmpty ? .neutral : ok ? .good : .bad)
            Button(s("Fix checksum", "Checksum düzelt")) {
                var copy = img
                do { try providers.forEach { try $0.fix(&copy) }; image = copy } catch { message = "\(error)" }
            }.disabled(providers.isEmpty || ok).appButton()
            Spacer()
            Button(s("Map CSV", "Harita CSV")) { if let m = map { save(Data(MapExport.csv(m, img).utf8), "\(m.id).csv") } }.disabled(map == nil).appButton()
            Button(s("Save as .bin", "Farklı kaydet (.bin)")) { save(Data(img.bytes), img.name) }.appButton()
            Button(s("Flash to simulator...", "Simülatöre flaşla...")) { flashing = true }.disabled(!model.isConnected).appButton(.primary)
        }
    }

    private func save(_ data: Data, _ name: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
    }
}

private extension String {
    var hexInt: Int? { Int(hasPrefix("0x") ? String(dropFirst(2)) : self, radix: 16) }
}

/// Editable grid with heat colours; changed cells are outlined.
private struct MapTableView: View {
    let map: MapDefinition
    @Binding var image: BinaryImage
    @Binding var message: String?

    var body: some View {
        let cells = map.cells(in: image), changed = map.changedCells(in: image)
        let flat = cells.flatMap { $0 }.filter(\.isFinite)
        let (lo, hi) = (flat.min() ?? 0, flat.max() ?? 1)
        let xs = map.axis(map.x, in: image), ys = map.axis(map.y, in: image)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                ForEach([("−5%", 0.95), ("+5%", 1.05)], id: \.0) { op in
                    Button(op.0) { apply { $0 * op.1 } }.disabled(map.isReadOnly).appButton()
                }
                ForEach([("−1", -1.0), ("+1", 1.0)], id: \.0) { op in
                    Button(op.0) { apply { $0 + op.1 } }.disabled(map.isReadOnly).appButton()
                }
                Text(s("applies to the whole map", "tüm haritaya uygulanır")).font(.micro).foregroundStyle(Theme.textTertiary)
            }
            ScrollView([.horizontal, .vertical]) {
                Grid(horizontalSpacing: 3, verticalSpacing: 3) {
                    if !xs.isEmpty { GridRow { Text(""); ForEach(xs.indices, id: \.self) { Text(String(format: "%g", xs[$0])).font(.micro).foregroundStyle(Theme.textSecondary) } } }
                    ForEach(cells.indices, id: \.self) { r in
                        GridRow {
                            Text(r < ys.count ? String(format: "%g", ys[r]) : "").font(.micro).foregroundStyle(Theme.textSecondary)
                            ForEach(cells[r].indices, id: \.self) { c in
                                TextField("", text: Binding(get: { String(format: "%.\(map.decimals ?? 1)f", cells[r][c]) }, set: { commit(r, c, $0) }))
                                    .textFieldStyle(.plain).font(.mono).multilineTextAlignment(.center).frame(width: 64, height: 26)
                                    .background(heat((cells[r][c] - lo) / max(hi - lo, 1e-9)))
                                    .overlay(Rectangle().stroke(changed.contains { $0.row == r && $0.col == c } ? Theme.accent : .clear, lineWidth: 2))
                                    .disabled(map.isReadOnly)
                            }
                        }
                    }
                }
            }
        }
    }

    private func heat(_ t: Double) -> Color { Color(hue: 0.6 - 0.6 * min(max(t, 0), 1), saturation: 0.35, brightness: 0.95).opacity(0.55) }

    private func commit(_ r: Int, _ c: Int, _ text: String) {
        guard let v = Double(text.replacingOccurrences(of: ",", with: ".")) else { return }
        var copy = image
        do { try map.set(row: r, col: c, physical: v, in: &copy); image = copy; message = nil } catch { message = s("Value rejected: ", "Değer reddedildi: ") + "\(error)" }
    }

    private func apply(_ f: (Double) -> Double) {
        var copy = image
        let cells = map.cells(in: image)
        do { for r in cells.indices { for c in cells[r].indices { try map.set(row: r, col: c, physical: f(cells[r][c]), in: &copy) } }; image = copy; message = nil }
        catch { message = s("Value rejected: ", "Değer reddedildi: ") + "\(error)" }
    }
}

/// 16 bytes per row; bytes that differ from the original are highlighted.
private struct HexView: View {
    let image: BinaryImage
    let start: Int
    @State private var goto = ""
    @State private var target: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField(s("Go to offset (hex)", "Ofsete git (hex)"), text: $goto).textFieldStyle(.roundedBorder).frame(maxWidth: 200)
                    .onSubmit { target = Int(goto, radix: 16).map { $0 / 16 } }
                Button(s("Map start", "Harita başı")) { target = max(start, 0) / 16 }.appButton()
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(0..<(image.bytes.count + 15) / 16, id: \.self) { row in line(row).id(row) }
                    }
                }
                .frame(height: 320)
                .onChange(of: target) { _, t in if let t { proxy.scrollTo(t, anchor: .top) } }
            }
        }
    }

    private func line(_ row: Int) -> some View {
        let range = row * 16..<min(row * 16 + 16, image.bytes.count)
        return HStack(spacing: 6) {
            Text(String(format: "%05X", row * 16)).foregroundStyle(Theme.textSecondary)
            HStack(spacing: 4) {
                ForEach(Array(range), id: \.self) { i in
                    Text(String(format: "%02X", image.bytes[i])).foregroundStyle(image.bytes[i] != image.original[i] ? Theme.accent : Color.primary)
                }
            }
        }
        .font(.mono)
    }
}
