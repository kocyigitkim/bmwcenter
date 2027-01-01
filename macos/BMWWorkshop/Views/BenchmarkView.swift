import Charts
import DiagCore
import SwiftUI
import WorkshopStore

struct BenchmarkView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: Set<UUID> = []
    @State private var launched: Date?

    var body: some View {
        Page {
            PageHeader(s("Benchmark", "Performans Testi"), subtitle: s("0-60, 0-100 and 80-120 timing.", "0-60, 0-100 ve 80-120 süreleri."), icon: "stopwatch")
            Callout(s("Run only on a closed road or track.", "Yalnızca kapalı yolda veya pistte uygulayın."), tone: .warn)
            ConnectHint()
            hero
            bests
            if model.benchmarks.isEmpty {
                EmptyState(icon: "stopwatch", title: s("No runs yet", "Henüz koşu yok"),
                           message: s("Stop the car, press Arm, then launch.", "Aracı durdurun, Hazırlan'a basın, sonra kalkın."))
            } else {
                runs
            }
        }
        .onChange(of: model.benchmarkPhase) { _, phase in launched = phase == .running ? Date() : nil }
    }

    private var bests: some View {
        func best(_ f: (BenchmarkRecord) -> Double?) -> String { seconds(model.benchmarks.compactMap(f).min()) }
        return BentoGrid(minColumn: 160) {
            StatCard(label: "0-60", value: best { $0.result.t0to60 }, icon: "trophy")
            StatCard(label: "0-100", value: best { $0.result.t0to100 }, icon: "trophy")
            StatCard(label: "80-120", value: best { $0.result.t80to120 }, icon: "trophy")
        }
    }

    private var runs: some View {
        Card(title: s("Runs", "Koşular"), icon: "list.number") {
            Table(model.benchmarks.reversed(), selection: $selection) {
                TableColumn(s("Date", "Tarih")) { Text($0.date.formatted()) }
                TableColumn("0-60") { Text(seconds($0.result.t0to60)) }
                TableColumn("0-100") { Text(seconds($0.result.t0to100)) }
                TableColumn("80-120") { Text(seconds($0.result.t80to120)) }
                TableColumn("Hz") { Text(String(format: "%.1f", $0.result.sampleRateHz)) }
                TableColumn(s("Confidence", "Güven")) { Text($0.result.confidence == .low ? s("low", "düşük") : s("normal", "normal")) }
            }
            .contextMenu(forSelectionType: UUID.self) { ids in
                Button(s("Delete", "Sil"), role: .destructive) { ids.forEach(model.deleteBenchmark) }
            }
            .frame(height: 220)
            Chart {
                ForEach(model.benchmarks.filter { selection.contains($0.id) }) { run in
                    ForEach(Array(zip(run.times, run.speeds).enumerated()), id: \.offset) { point in
                        LineMark(x: .value("s", point.element.0), y: .value("km/h", point.element.1),
                                 series: .value("run", run.id.uuidString))
                            .foregroundStyle(by: .value("run", run.date.formatted(date: .abbreviated, time: .standard)))
                    }
                }
            }
            .frame(height: 220)
            Text(s("Select several runs to compare.", "Karşılaştırmak için birden çok koşu seçin.")).font(.micro).foregroundStyle(Theme.textTertiary)
        }
    }

    private var hero: some View {
        let phase = model.benchmarkPhase
        let last = model.benchmarks.last
        let tone: Tone? = phase == .running ? .good : phase == .ready ? .accent : phase == .notAtRest ? .warn : nil
        let step = phase == .ready ? 2 : phase == .running ? 3 : 1
        return Card(tint: tone?.color) {
            VStack(spacing: 12) {
                StepIndicator([s("Stop", "Dur"), s("Arm", "Hazırlan"), s("Launch", "Kalk")], current: step)
                // On-screen clock only; the recorded times come from the sampled data.
                TimelineView(.animation(minimumInterval: 0.05, paused: launched == nil)) { context in
                    Text(launched.map { String(format: "%.1f s", context.date.timeIntervalSince($0)) } ?? seconds(last?.result.t0to100))
                        .font(.kpiHero)
                }
                Text(phase == .running ? "\(Int(model.benchmarkSpeed)) km/h" : s("Last 0-100 km/h", "Son 0-100 km/sa"))
                    .font(.sectionTitle).monospacedDigit().foregroundStyle(Theme.textSecondary)
                if !phaseText.isEmpty { Badge(phaseText, tone: tone ?? .neutral) }
                HStack {
                    Button(s("Arm", "Hazırlan")) { model.armBenchmark() }
                        .disabled(!model.isConnected || model.busy || phase == .ready || phase == .running)
                        .appButton(.primary, large: true)
                    Button(s("Cancel", "İptal")) { model.cancelBenchmark() }.disabled(phase == .idle).appButton(.secondary, large: true)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func seconds(_ v: Double?) -> String { v.map { String(format: "%.2f s", $0) } ?? "-" }

    private var phaseText: String {
        switch model.benchmarkPhase {
        case .idle: ""
        case .notAtRest: s("Stop the car first (speed must read 0).", "Önce aracı durdurun (hız 0 olmalı).")
        case .ready: s("Ready: launch when you like.", "Hazır: istediğinizde kalkın.")
        case .running: s("Measuring...", "Ölçülüyor...")
        }
    }
}
