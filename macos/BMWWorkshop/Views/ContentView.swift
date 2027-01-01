import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case connect, vehicle, health, dtc, freeze, readiness, battery, live, benchmark, bmwModules, vehicleOrder, bmwFeatures, recipes, backups, dme, calibration, log
    var id: String { rawValue }

    @MainActor var title: String {
        switch self {
        case .connect: s("Connect", "Bağlan")
        case .vehicle: s("Vehicle", "Araç")
        case .health: t("health.title")
        case .dtc: s("Fault Codes", "Arıza Kodları")
        case .freeze: s("Freeze Frame", "Arıza Anı Verisi")
        case .readiness: t("readiness.title")
        case .battery: t("battery.title")
        case .live: s("Live Data", "Canlı Veri")
        case .benchmark: s("Benchmark", "Performans Testi")
        case .bmwModules: s("ECU Manager", "ECU Yöneticisi")
        case .vehicleOrder: s("FA / VO", "FA / VO")
        case .bmwFeatures: s("BMW Hidden Features", "BMW Gizli Özellikler")
        case .dme: s("Engine ECU (DME)", "Motor Beyni (DME)")
        case .calibration: s("Calibration Editor (offline)", "Kalibrasyon Editörü (çevrimdışı)")
        case .recipes: s("Recipes", "Tarifler")
        case .backups: s("Backups", "Yedekler")
        case .log: s("Session Log", "Oturum Logu")
        }
    }

    var icon: String {
        switch self {
        case .connect: "cable.connector"
        case .vehicle: "car"
        case .health: "heart.text.square"
        case .dtc: "exclamationmark.triangle"
        case .freeze: "snowflake"
        case .readiness: "checklist"
        case .battery: "minus.plus.batteryblock"
        case .live: "waveform.path.ecg"
        case .benchmark: "stopwatch"
        case .bmwModules: "cpu"
        case .vehicleOrder: "doc.text"
        case .bmwFeatures: "slider.horizontal.3"
        case .dme: "engine.combustion"
        case .calibration: "tablecells"
        case .recipes: "list.bullet.clipboard"
        case .backups: "externaldrive"
        case .log: "text.alignleft"
        }
    }
}

private let sidebarGroups: [(en: String, tr: String, screens: [Screen])] = [
    ("Start", "Başlangıç", [.connect, .vehicle]),
    ("Diagnostics", "Teşhis", [.health, .dtc, .freeze, .readiness, .battery]),
    ("Performance", "Performans", [.live, .benchmark]),
    ("BMW Coding", "BMW Kodlama", [.bmwModules, .vehicleOrder, .bmwFeatures, .recipes, .backups]),
    ("Engine Software", "Motor Yazılımı", [.dme, .calibration]),
    ("System", "Sistem", [.log]),
]

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var screen: Screen? = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "initialScreen").flatMap(Screen.init(rawValue:)) ?? .connect
        #else
        return .connect
        #endif
    }()

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: $screen) {
                    ForEach(sidebarGroups, id: \.en) { group in
                        Section(s(group.en, group.tr)) {
                            ForEach(group.screens) { item in row(item) }
                        }
                    }
                }
                .listStyle(.sidebar)
                statusCard.padding(10)
            }
            .safeAreaInset(edge: .top) { brand }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } detail: {
            detailColumn
        }
        .onChange(of: model.requestedScreen) { _, new in if let new { screen = new; model.requestedScreen = nil } }
        .environment(\.goConnect, { screen = .connect })
        .frame(minWidth: 980, minHeight: 640)
        // Rebuild on language change.
        .id(model.settings.language)
    }

    private var detailColumn: some View {
        let current = screen ?? .connect
        return VStack(spacing: 0) {
            BannerStack()
            detail.id(current).transition(.opacity).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(Theme.Motion.smooth, value: current)
        .background(Backdrop())
        .navigationTitle(current.title)
        .modifier(HideTitle())
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { screen = .connect } label: { Badge(model.state.text, tone: model.state.tone, dot: true) }
                    .buttonStyle(.plain)
                    .help(s("Connection status", "Bağlantı durumu"))
            }
        }
    }

    private var dtcCount: Int {
        var n = 0
        for r in model.dtcResults.values { if case .ok(let codes, _) = r { n += codes.count } }
        return n
    }

    @ViewBuilder private func row(_ item: Screen) -> some View {
        let label = Label(item.title, systemImage: item.icon)
        switch item {
        case .dtc:
            label.badge(dtcCount).tag(item)
        case .backups: label.badge(model.backups.count).tag(item)
        case .live: label.badge(model.recording ? Text("REC") : nil).tag(item)
        default: label.tag(item)
        }
    }

    private var brand: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                IconTile("steeringwheel", size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("BMW Workshop").font(.sectionTitle)
                    Text(s("Diagnostics & coding", "Teşhis ve kodlama")).font(.micro).foregroundStyle(Theme.textSecondary)
                }
            }
            HStack(spacing: 0) {
                Rectangle().fill(Color(light: 0x0066B1, dark: 0x0066B1)).frame(width: 12, height: 3)
                Rectangle().fill(Color(light: 0x1C2A5C, dark: 0x1C2A5C)).frame(width: 12, height: 3)
                Rectangle().fill(Color(light: 0xE22718, dark: 0xE22718)).frame(width: 12, height: 3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    @ViewBuilder private var statusCard: some View {
        if #available(macOS 26, *) { statusButton.surface(radius: 12) } else { statusButton.glass(radius: 12) }
    }

    private var statusButton: some View {
        Button { screen = .connect } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    StatusDot(tone: model.state.tone, pulse: model.state == .connecting)
                    Text(model.state.text).font(.system(size: 13, weight: .medium))
                }
                if model.isConnected {
                    Text(model.vin).font(.mono)
                    Text([model.adapterText, model.voltage.map { String(format: "%.1f V", $0) }].compactMap { $0 }.joined(separator: " · "))
                        .font(.micro).foregroundStyle(Theme.textSecondary).lineLimit(2)
                } else {
                    Text(s("Open Connect", "Bağlan ekranını aç")).font(.secondary).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var detail: some View {
        switch screen ?? .connect {
        case .connect: ConnectView()
        case .vehicle: VehicleView()
        case .health: HealthView()
        case .dtc: DTCView()
        case .freeze: FreezeFrameView()
        case .readiness: ReadinessView()
        case .battery: BatteryView()
        case .live: LiveDataView()
        case .benchmark: BenchmarkView()
        case .log: LogView()
        case .bmwModules: ECUManagerView()
        case .vehicleOrder: VehicleOrderView()
        case .bmwFeatures: BMWFeaturesView()
        case .dme: DMEView()
        case .calibration: CalibrationEditorView()
        case .recipes: RecipesView()
        case .backups: BackupsView()
        }
    }
}

private struct HideTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.toolbar(removing: .title) } else { content }
    }
}

private struct BannerStack: View {
    @Environment(AppModel.self) private var model

    private var active: Bool { model.state == .lost || !model.cues.isEmpty || model.errorText != nil }

    var body: some View {
        content
            .padding(.horizontal, 20)
            .padding(.top, active ? 10 : 0)
            .animation(Theme.Motion.smooth, value: active)
    }

    @ViewBuilder private var content: some View {
        if #available(macOS 26, *) { GlassEffectContainer(spacing: 8) { stack } } else { stack }
    }

    private var stack: some View {
        VStack(spacing: 8) {
            if model.state == .lost {
                card(Notice(text: s("Connection lost. Reconnect from the Connect screen.", "Bağlantı koptu. Bağlan ekranından yeniden bağlanın."),
                            icon: "bolt.horizontal.circle.fill", tint: Palette.bad))
            }
            ForEach(model.cues, id: \.id) { cue in
                HStack {
                    Notice(text: cueText(cue.id, cue.text))
                    Button(s("Dismiss", "Kapat")) { model.cues.removeAll { $0.id == cue.id } }.appButton()
                }
                .padding(8).glass(radius: 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let error = model.errorText {
                card(Notice(text: error, icon: "xmark.octagon.fill", tint: Palette.bad))
            }
        }
    }

    private func card(_ n: Notice) -> some View {
        n.padding(8).glass(radius: 14).transition(.move(edge: .top).combined(with: .opacity))
    }
}
