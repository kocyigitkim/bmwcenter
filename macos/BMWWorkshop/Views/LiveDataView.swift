import DiagCore
import DiagTransport
import SwiftUI
import UniformTypeIdentifiers

@MainActor private func saveCSV(_ text: String, _ name: String) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.commaSeparatedText]
    panel.nameFieldStringValue = name
    guard panel.runModal() == .OK, let url = panel.url else { return }
    try? text.write(to: url, atomically: true, encoding: .utf8)
}

struct LiveDataView: View {
    @Environment(AppModel.self) private var model
    /// MetricKey raw value or Mode22Def id.
    @State private var selected = MetricKey.rpm.rawValue
    @State private var allMode22 = false

    @State private var group: String?

    private var keys: [MetricKey] { MetricKey.allCases.filter { model.snapshot[$0] != nil || model.history.series($0) != nil } }
    private let columns = [GridItem(.adaptive(minimum: 170), spacing: 12)]

    var body: some View {
        @Bindable var model = model
        Page {
            PageHeader(s("Live Data", "Canlı Veri"), subtitle: s("Real-time values from the car.", "Araçtan gerçek zamanlı değerler."), icon: "waveform.path.ecg") {
                actions
            }
            ConnectHint()
            if model.capabilities == .enet { relayedCard }
            if keys.isEmpty && model.mode22Results.isEmpty {
                if model.isConnected {
                    EmptyState(icon: "waveform.path.ecg", title: s("Waiting for data", "Veri bekleniyor"),
                               message: s("Turn the ignition on.", "Kontağı açın."))
                }
            } else {
                historyCard
                filterBar
                // Re-evaluates staleness even when polling has stopped.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    cards(now: context.date.timeIntervalSince1970 * 1000)
                }
            }
        }
        .onDisappear { if allMode22 { model.setMode22ForceAll(false) } }
    }

    private func relayedLabel(_ did: UInt16) -> (String, String) {
        switch did {
        case 0xDA34: (s("Engine speed", "Motor devri"), "rpm")
        case 0xDA26: (s("Coolant", "Soğutma suyu"), "°C")
        case 0xDA25: (s("Engine oil", "Motor yağı"), "°C")
        case 0xDA12: (s("Transmission oil", "Şanzıman yağı"), "°C")
        case 0xDA2C: (s("Pedal", "Pedal"), "%")
        case 0xDA33: (s("Battery", "Akü"), "V")
        default: (s("Gear", "Vites"), "")
        }
    }

    private var relayedCard: some View {
        Card(title: s("Engine data via transmission (EGS)", "Şanzıman üzerinden motor verisi"), icon: "gearshape.2") {
            Button(s("Read / refresh", "Oku / yenile")) { model.readRelayedEngine() }.disabled(!allowed(model, \.moduleScan)).appButton(.primary)
            if !model.relayed.isEmpty {
                BentoGrid(minColumn: 150) {
                    ForEach(EGSRelay.dids.filter { model.relayed[$0] != nil }, id: \.self) { did in
                        let (name, unit) = relayedLabel(did)
                        StatCard(label: name, value: String(format: "%.1f", model.relayed[did] ?? 0) + (unit.isEmpty ? "" : " " + unit))
                    }
                }
            }
        }
    }

    private var actions: some View {
        @Bindable var model = model
        return HStack(spacing: 8) {
            Toggle(isOn: $model.recording) {
                HStack(spacing: 6) {
                    if model.recording { StatusDot(tone: .bad, pulse: true) }
                    Text(s("Record", "Kaydet"))
                    Text("\(model.recorded.count + model.recordedMode22.count)").monospacedDigit()
                        .contentTransition(.numericText())
                }
            }
            .toggleStyle(.button).disabled(!model.isConnected).tint(Theme.bad)
            Menu(s("Export", "Dışa aktar")) {
                Button(s("Export Mode 01 CSV", "Mode 01 CSV dışa aktar")) { exportMode01() }.disabled(model.recorded.isEmpty)
                Button(s("Export Mode 22 CSV", "Mode 22 CSV dışa aktar")) { exportMode22() }.disabled(model.recordedMode22.isEmpty)
            }
            .menuStyle(.button).fixedSize()
            ToggleChip(s("Poll all Mode 22 DIDs", "Tüm Mode 22 DID'lerini oku"), isOn: $allMode22)
                .onChange(of: allMode22) { _, on in model.setMode22ForceAll(on) }
        }
    }

    private var filterBar: some View {
        let defs = Mode22.allDefs.filter { model.mode22Results[$0.id] != nil }
        return FilterBar(onClear: nil) {
            chip(s("All", "Tümü"), on: group == nil) { group = nil }
            if !keys.isEmpty { chip("Mode 01", on: group == "m01") { group = "m01" } }
            ForEach(Mode22.groups, id: \.self) { g in
                let n = defs.filter { $0.group == g }.count
                if n > 0 { chip("\(groupTitle(g)) (\(n))", on: group == g) { group = g } }
            }
        }
    }

    private func chip(_ title: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        ToggleChip(title, isOn: Binding(get: { on }, set: { _ in action() }))
    }

    private func cards(now: Double) -> some View {
        let defs = Mode22.allDefs.filter { model.mode22Results[$0.id] != nil }
        return VStack(alignment: .leading, spacing: 20) {
            if !keys.isEmpty && (group == nil || group == "m01") {
                SectionHeader("Mode 01 / " + s("Live values", "Canlı değerler"), count: keys.count)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(keys, id: \.self) { key in
                        let samples = model.history.series(key)?.samples ?? []
                        MetricCard(title: key.title, spec: key.spec, value: model.snapshot[key] ?? samples.last?.value, samples: samples,
                                   stale: !model.isConnected || now - (samples.last?.t ?? 0) > key.staleAfter,
                                   selected: selected == key.rawValue) { selected = key.rawValue }
                    }
                }
            }
            ForEach(Mode22.groups, id: \.self) { g in
                let members = defs.filter { $0.group == g }
                if !members.isEmpty && (group == nil || group == g) {
                    SectionHeader("Mode 22 / " + groupTitle(g), count: members.count)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(members) { def in
                            let r = model.mode22Results[def.id]
                            MetricCard(title: String(format: "%04X ", def.did) + def.title, spec: def.spec, value: r?.value,
                                       samples: model.mode22History[def.id]?.samples ?? [],
                                       note: r.flatMap { $0.state == .ok ? nil : mode22StateText($0.state) },
                                       stale: !model.isConnected || r?.okAt.map { now - $0 > def.staleAfter } ?? false,
                                       selected: selected == def.id) { selected = def.id }
                        }
                    }
                }
            }
        }
    }

    private var historyCard: some View {
        let def = Mode22.allDefs.first { $0.id == selected }
        let key = MetricKey(rawValue: selected)
        let title = def?.title ?? key?.title ?? selected
        let unit = def?.spec.unit ?? key?.spec.unit ?? ""
        let samples = def.map { model.mode22History[$0.id]?.samples ?? [] } ?? key.flatMap { model.history.series($0)?.samples } ?? []
        let spec = def?.spec ?? key?.spec
        let last = samples.last.map { v in spec.map { $0.text(v.value) } ?? String(v.value) }
        return Card(title: unit.isEmpty ? title : "\(title) (\(unit))", icon: "chart.xyaxis.line", accessory: {
            if let last { Text(last).font(.kpi).contentTransition(.numericText()) }
        }) {
            if samples.isEmpty {
                Text(s("No history yet", "Henüz geçmiş yok")).foregroundStyle(Theme.textSecondary).frame(maxWidth: .infinity, minHeight: 260)
            } else {
                HistoryChart(samples: samples, label: title).frame(height: 260)
            }
        }
    }

    private func exportMode01() {
        let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let lines = model.recorded.map { "\(Date(timeIntervalSince1970: $0.t / 1000).formatted(iso)),\($0.key.rawValue),\($0.value)" }
        saveCSV((["ts,metric,value"] + lines).joined(separator: "\n"), "mode01.csv")
    }

    private func exportMode22() {
        let csv = CSVExporter.mode22(model.recordedMode22) { did in
            let def = Mode22.allDefs.first { $0.did == did }
            return (def?.title ?? "", def?.unit ?? "")
        }
        saveCSV(csv, "mode22.csv")
    }
}
