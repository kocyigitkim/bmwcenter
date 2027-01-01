import DiagTransport
import SwiftUI
import UniformTypeIdentifiers

struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @State private var ports: [String] = []
    @State private var paired: [DiscoveredDevice] = []

    private var choice: TransportChoice { TransportChoice(rawValue: model.settings.transport) ?? .mock }

    var body: some View {
        @Bindable var model = model
        Page {
            PageHeader(s("Connect", "Bağlan"), subtitle: s("Choose an adapter and connect to the car.", "Bir adaptör seçip araca bağlanın."), icon: "cable.connector") {
                HStack {
                    Badge(model.state.text, tone: model.state.tone, dot: true)
                    if model.state == .connecting { ProgressView().controlSize(.small) }
                }
            }
            StepIndicator([s("Adapter", "Adaptör"), s("Connect", "Bağlan"), s("Ready", "Hazır")],
                          current: model.isConnected ? 4 : model.state == .connecting ? 2 : 1)
            if model.isConnected { connected }
            BentoGrid(minColumn: 260) {
                adapterCard.bentoSpan(2)
                connectCard.bentoSpan(2)
                twinCard.bentoSpan(4)
                Card(title: s("Preferences", "Tercihler"), icon: "gearshape") {
                    SegmentedTabs(selection: $model.settings.language, items: [
                        .init(value: "en", title: "English"), .init(value: "tr", title: "Türkçe"),
                    ])
                }.bentoSpan(4)
            }
        }
        .onAppear {
            ports = SerialLink.availablePorts()
        }
        .onDisappear { model.stopBLE() }
    }

    private var adapterCard: some View {
        Card(title: s("1. Choose your adapter", "1. Adaptörünüzü seçin"), icon: "cable.connector") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(TransportChoice.allCases) { card($0) }
            }
            if let warning { Callout(warning, tone: .warn) }
        }
    }

    private var connectCard: some View {
        Card(title: s("2. Connect", "2. Bağlanın"), icon: "bolt.horizontal") {
            options
        }
    }

    private var twinCard: some View {
        Card(title: s("Digital twin (in-app)", "Dijital ikiz (uygulama içi)"), icon: "car.2") {
            Text(s("Runs the simulator inside the app on 127.0.0.1 and connects to it; coding writes are possible only here.",
                   "Simülatörü uygulama içinde 127.0.0.1 üzerinde çalıştırır ve ona bağlanır; kodlama yazmaları yalnız burada mümkündür."))
                .font(.secondary).foregroundStyle(Theme.textSecondary)
            if let port = model.twinPort { Badge("127.0.0.1:\(port)", icon: "checkmark.circle.fill", tone: .good) }
            HStack {
                Button(s("Start with sample car", "Örnek araçla başlat")) { model.startTwin(nil) }.disabled(model.state == .connecting).appButton(.primary)
                Button(s("Start from JSON...", "JSON ile başlat...")) { pickTwin() }.disabled(model.state == .connecting).appButton()
                if model.twinPort != nil { Button(s("Stop", "Durdur")) { model.stopTwin() }.appButton(.dangerOutline) }
            }
        }
    }

    private func pickTwin() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK { model.startTwin(panel.url) }
    }

    private var connected: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(s("Connection summary", "Bağlantı özeti")) {
                Button(s("Disconnect", "Bağlantıyı kes")) { Task { await model.disconnect() } }.appButton(.dangerOutline)
            }
            BentoGrid(minColumn: 200) {
                StatCard(label: s("Adapter", "Adaptör"), value: model.adapterText, icon: "cable.connector").bentoSpan(2)
                StatCard(label: "VIN", value: model.vin, icon: "number").bentoSpan(2)
                if let v = model.voltage {
                    StatCard(label: t("metric.voltage"), value: String(format: "%.1f V", v), icon: "bolt.fill", tone: .good)
                }
                if let c = model.capabilities { badges(c).bentoSpan(2) }
            }
        }
    }

    private func card(_ c: TransportChoice) -> some View {
        SelectableCard(isSelected: c == choice, action: { model.settings.transport = c.rawValue }) {
            VStack(spacing: 8) {
                IconTile(icon(c), tone: c == choice ? .accent : .neutral, size: 32)
                Text(name(c)).font(.system(size: 13, weight: c == choice ? .semibold : .regular)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
        }
    }

    private func icon(_ c: TransportChoice) -> String {
        switch c {
        case .enet: "cable.connector.horizontal"
        case .wifi: "wifi"
        case .ble: "dot.radiowaves.left.and.right"
        case .serial: "cable.connector"
        case .classic: "wave.3.right"
        case .mock: "desktopcomputer"
        }
    }

    @ViewBuilder private var options: some View {
        @Bindable var model = model
        switch choice {
        case .enet:
            TextField(s("Host (empty = discover)", "Adres (boş = otomatik bul)"), text: $model.settings.enetHost).textFieldStyle(.roundedBorder)
            HStack {
                Button(s("Discover", "Ara")) { model.discoverENET() }.disabled(model.searching).appButton()
                if !model.settings.enetHost.isEmpty { connectButton(.enet, model.settings.enetHost) }
                if model.searching { ProgressView().controlSize(.small) }
            }
            if !model.enetVehicles.isEmpty {
                RowGroup {
                    ForEach(model.enetVehicles) { v in row(v.host, v.vin, "network", .enet, v.host) }
                }
            }
        case .wifi:
            TextField(s("Host", "Adres"), text: $model.settings.wifiHost).textFieldStyle(.roundedBorder)
            TextField("Port", value: $model.settings.wifiPort, format: .number.grouping(.never)).textFieldStyle(.roundedBorder)
            connectButton(.wifi, "")
        case .ble:
            Button(model.scanningBLE ? s("Stop scan", "Taramayı durdur") : s("Scan", "Tara")) {
                if model.scanningBLE { model.stopBLE() } else { model.scanBLE() }
            }
            .appButton()
            if model.bleDevices.isEmpty { hint(s("Press Scan to find nearby adapters.", "Yakındaki adaptörleri bulmak için Tara'ya basın.")) }
            else {
                RowGroup {
                    ForEach(model.bleDevices) { d in row(d.name, d.rssi.map { "\($0) dBm" }, "dot.radiowaves.left.and.right", .ble, d.id) }
                }
            }
        case .serial:
            Button(s("Refresh", "Yenile")) { ports = SerialLink.availablePorts() }.appButton()
            if ports.isEmpty { hint(s("No ports found. Plug in the adapter, then press Refresh.", "Port bulunamadı. Adaptörü takıp Yenile'ye basın.")) }
            else { RowGroup { ForEach(ports, id: \.self) { row($0, nil, "cable.connector", .serial, $0) } } }
        case .classic:
            // Listing paired devices triggers the Bluetooth permission prompt, so it is on demand.
            Button(s("List paired devices", "Eşleşmiş cihazları listele")) { paired = RFCOMMLink.pairedDevices() }.appButton()
            if !paired.isEmpty { RowGroup { ForEach(paired) { row($0.name, nil, "wave.3.right", .classic, $0.id) } } }
        case .mock:
            hint(s("Try every screen without a car.", "Araç olmadan tüm ekranları deneyin."))
            CodeBlock("swift run ecusim --twin docs/arac-okuma-verileri.json")
            hint(s("Twin mode (your car's modules and coding blocks): run `swift run ecusim --twin docs/arac-okuma-verileri.json` in WorkshopKit, then connect via ENET/Wi-Fi to 127.0.0.1.",
                   "İkiz modu (aracınızın modülleri ve kodlama blokları): WorkshopKit içinde `swift run ecusim --twin docs/arac-okuma-verileri.json` çalıştırın, sonra ENET/Wi-Fi ile 127.0.0.1'e bağlanın."))
            connectButton(.mock, "")
        }
    }

    private func hint(_ text: String) -> some View { Callout(text, tone: .accent) }

    private func row(_ title: String, _ subtitle: String?, _ icon: String, _ choice: TransportChoice, _ target: String) -> some View {
        ListRow(title, subtitle: subtitle, icon: icon) { connectButton(choice, target) }
    }

    private func connectButton(_ choice: TransportChoice, _ target: String) -> some View {
        Button(s("Connect", "Bağlan")) { model.connect(choice, target: target) }
            .disabled(model.state == .connecting)
            .appButton(.primary)
    }

    private func name(_ c: TransportChoice) -> String {
        switch c {
        case .enet: "ENET"
        case .wifi: "Wi-Fi ELM327"
        case .ble: "Bluetooth LE"
        case .serial: s("USB / serial", "USB / seri")
        case .classic: s("Classic Bluetooth (paired)", "Klasik Bluetooth (eşleşmiş)")
        case .mock: s("Simulator", "Simülatör")
        }
    }

    private var warning: String? {
        if model.isConnected, model.capabilities == .elmClone {
            return s("ELM327 clone: BMW Mode 22 and module scan are unreliable; coding is blocked.",
                     "ELM327 klon: BMW Mode 22 ve modül tarama güvenilmez; kodlama kapalı.")
        }
        return switch choice {
        case .enet: s("Cable: OBD 3/11, 12/13 to RJ45, activation resistor (~510 Ω) from pin 8 to pin 16, link-local 169.254.x.x. F/G series BMW; other cars are usually unreachable. HSFZ is not yet verified on a real car.",
                      "Kablo: OBD 3/11, 12/13 RJ45'e, pin 8'den pin 16'ya aktivasyon direnci (~510 Ω), link-local 169.254.x.x. F/G serisi BMW; diğer araçlara genelde erişilemez. HSFZ henüz gerçek araçta doğrulanmadı.")
        case .wifi: s("Joining the adapter's Wi-Fi usually cuts the Mac's internet connection.",
                      "Adaptörün Wi-Fi ağına bağlanmak genelde Mac'in internetini keser.")
        case .classic: s("Prefer the /dev/cu.* port when the adapter has one.", "Adaptörün /dev/cu.* portu varsa onu tercih edin.")
        default: nil
        }
    }

    private func badges(_ c: TransportCapabilities) -> some View {
        let items: [(String, SupportLevel)] = [
            ("OBD", c.obd), ("Mode 22", c.mode22), (s("Module scan", "Modül tarama"), c.moduleScan),
            (s("Feature read", "Özellik okuma"), c.hiddenFeatureRead), (s("Coding", "Kodlama"), c.codingWrite),
        ]
        let words: [SupportLevel: String] = [
            .yes: s("yes", "var"), .slow: s("slow", "yavaş"), .experimental: s("experimental", "deneysel"),
            .unreliable: s("unreliable", "güvenilmez"), .forbidden: s("blocked", "yasak"), .no: s("no", "yok"),
        ]
        return Card(title: s("Capabilities", "Yetenekler")) {
            RowGroup {
                ForEach(items, id: \.0) { item in
                    let tone: Tone = item.1 == .yes ? .good : item.1 == .no || item.1 == .forbidden ? .bad : .warn
                    ListRow(item.0) { Badge(words[item.1] ?? "", tone: tone) }
                }
            }
            Text("~\(c.samplingHz.lowerBound)-\(c.samplingHz.upperBound) Hz").font(.micro).foregroundStyle(Theme.textTertiary)
        }
    }
}
