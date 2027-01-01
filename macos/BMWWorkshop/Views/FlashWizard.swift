import BMWCore
import SwiftUI
import UniformTypeIdentifiers

/// Simulator-only flash: every gate is FlashEngine's; this only shows them.
struct FlashWizard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var image: [UInt8]?
    let name: String
    @State private var imageName = ""
    @State private var confirmed = false
    @State private var picking = false

    init(image: [UInt8]?, name: String) { _image = State(initialValue: image); self.name = name }

    private var current: Int { model.flashPlan == nil ? 1 : !confirmed ? 3 : 4 }

    var body: some View {
        VStack(spacing: 0) {
            StepIndicator([s("Target", "Hedef"), s("Backup", "Yedek"), s("Review", "İncele"), s("Flash", "Flaş"), s("Verify", "Doğrula")], current: current)
                .padding(12).frame(maxWidth: .infinity).background(.bar)
            Page {
                SafetyBanner()
                targetCard
                if let plan = model.flashPlan { reviewCard(plan); flashCard(plan) }
                if let m = model.flashMessage { Callout(m, tone: model.flashFailed ? .bad : .accent) }
            }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                if let step = model.flashStep { Text(stepText(step)).font(.secondary) }
                Spacer()
                Button(s("Close", "Kapat")) { dismiss() }.disabled(model.busy).appButton()
            }
            .padding(12).background(.bar)
        }
        .background(Theme.canvas)
        .frame(width: 640, height: 720)
        .interactiveDismissDisabled(model.busy)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { r in
            guard case .success(let url) = r else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            image = (try? Data(contentsOf: url)).map { Array($0) }
            imageName = url.lastPathComponent
        }
        .onAppear { model.flashPlan = nil; model.flashMessage = nil }
    }

    private var targetCard: some View {
        Card(title: s("1. Target, image and backup", "1. Hedef, imaj ve yedek")) {
            Text("ECU 0x12 (DME) · " + s("simulator only", "yalnız simülatör")).font(.mono)
            Text(s("Gates: simulator identity, flash marker, flash-capable adapter, voltage ≥ 13 V, flash region. A full read-back backup is taken before anything is written.",
                   "Kapılar: simülatör kimliği, flaş işareti, flaş yapabilen adaptör, voltaj ≥ 13 V, flaş bölgesi. Yazmadan önce tam geri okuma yedeği alınır."))
                .font(.secondary).foregroundStyle(Theme.textSecondary)
            HStack {
                Text(image.map { "\(name.isEmpty ? imageName : name) · \($0.count) B" } ?? s("No image", "İmaj yok")).font(.mono)
                Button(s("Open .bin...", "Bin aç...")) { picking = true }.appButton()
            }
            Button(s("Read backup and plan", "Yedek al ve planla")) { confirmed = false; if let image { model.planFlash(0x12, image: image) } }
                .disabled(image == nil || !allowed(model, \.codingWrite)).appButton(model.flashPlan == nil ? .primary : .secondary)
        }
    }

    private func reviewCard(_ plan: FlashPlan) -> some View {
        Card(title: s("2. Review (nothing written yet)", "2. İnceleme (henüz yazılmadı)")) {
            KeyValueGrid([(s("Region", "Bölge"), String(format: "0x%08X + 0x%X", plan.region.address, plan.region.size)),
                          (s("Changed ranges", "Değişen aralıklar"), "\(plan.changed.count)"), ("SHA256", String(plan.imageSHA.prefix(16)) + "..."),
                          (s("Backup", "Yedek"), plan.backup.lastPathComponent)])
            Text(plan.before.map(\.sgbmID).joined(separator: "\n")).font(.mono)
            Text(plan.changed.prefix(20).map { String(format: "0x%X +%d", $0.start, $0.count) }.joined(separator: "  ")).font(.mono).foregroundStyle(Theme.textSecondary)
        }
    }

    private func flashCard(_ plan: FlashPlan) -> some View {
        Card(title: s("3. Confirm and flash", "3. Onayla ve flaşla"), tint: Palette.bad) {
            Toggle(s("I checked the changes. An interrupted flash needs recovery from the backup.", "Değişiklikleri kontrol ettim. Kesilen flaş yedekten kurtarma gerektirir."), isOn: $confirmed)
            HStack {
                Button(s("Flash", "Flaşla")) { model.executeFlash(confirmed: confirmed) }
                    .disabled(!confirmed || !allowed(model, \.codingWrite)).appButton(.destructive, large: true)
                if model.flashFailed {
                    Button(s("Recover from backup", "Yedekten kurtar")) { model.recoverFlash() }.disabled(!allowed(model, \.codingWrite)).appButton(.dangerOutline)
                }
            }
        }
    }

    private func stepText(_ step: FlashStep) -> String {
        switch step {
        case .preflight: s("Checking gates", "Kapılar denetleniyor")
        case .backup(let a, let b): s("Backup ", "Yedek ") + "\(a)/\(b)"
        case .session: s("Session", "Oturum")
        case .erase: s("Erasing", "Siliniyor")
        case .download(let a, let b): s("Programming ", "Programlanıyor ") + "\(a)/\(b)"
        case .exit: s("Finishing transfer", "Aktarım bitiyor")
        case .checkMemory: s("Memory check", "Bellek kontrolü")
        case .dependencies: s("Dependencies", "Bağımlılıklar")
        case .reset: s("Reset", "Yeniden başlatma")
        case .verify(let a, let b): s("Verifying ", "Doğrulanıyor ") + "\(a)/\(b)"
        case .done: s("Done", "Bitti")
        }
    }
}
