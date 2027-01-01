import BMWCore
import SwiftUI

struct DMEView: View {
    @Environment(AppModel.self) private var model
    @State private var wizard = false

    private var identity: ModuleIdentity? { model.identities[0x12] }

    var body: some View {
        Page {
            PageHeader(s("Engine ECU (DME)", "Motor Beyni (DME)"), subtitle: s("Identification and simulator-only flashing.", "Kimlik ve yalnız simülatör flaşı."), icon: "engine.combustion") {
                if model.busy { ProgressView().controlSize(.small) }
            }
            SafetyBanner()
            Gate(level: \.moduleScan)
            Callout(s("Over ENET the DME usually stays silent behind the gateway; engine data is available through the transmission (Live Data) and a D-CAN cable is the way to reach the DME itself. Real-car flashing does not exist in this app.",
                      "ENET'te DME genelde ağ geçidinin arkasında sessizdir; motor verisi şanzıman üzerinden (Canlı Veri) alınır, DME'ye ulaşmak için D-CAN kablosu gerekir. Bu uygulamada gerçek araca flaş yoktur."), tone: .accent)
            HStack {
                Button(s("Read identity", "Kimliği oku")) { model.readDMEIdentity() }.disabled(!allowed(model, \.moduleScan)).appButton(.primary)
                Button(s("Read flash (simulator only)", "Flaşı oku (yalnız simülatör)")) { model.readFlash(0x12) }.disabled(!allowed(model, \.codingWrite)).appButton()
                Button(s("Flash wizard...", "Flaş sihirbazı...")) { wizard = true }.disabled(!model.isConnected).appButton()
            }
            if let m = model.flashMessage { Callout(m, tone: model.flashFailed ? .bad : .accent) }
            if let i = identity { card(i) }
        }
        .sheet(isPresented: $wizard) { FlashWizard(image: nil, name: "") }
    }

    private func card(_ i: ModuleIdentity) -> some View {
        Card(title: s("Identification", "Kimlik"), icon: "memorychip") {
            KeyValueGrid([("VIN", i.vin ?? "-"), ("SGBD (F150)", i.sgbdIndex ?? "-"), (s("Serial", "Seri"), i.serial ?? "-"),
                          (s("Programming counter", "Programlama sayacı"), i.programmingCounter.map { "\($0)" + (i.programmingMax.map { " / \($0)" } ?? "") } ?? "-"),
                          (s("Programming date", "Programlama tarihi"), i.svkHeader?.programmingDate ?? "-")])
            RowGroup { ForEach(i.svk.indices, id: \.self) { ListRow(i.svk[$0].sgbmID, subtitle: i.svk[$0].className, icon: "shippingbox", mono: true) } }
        }
    }
}
