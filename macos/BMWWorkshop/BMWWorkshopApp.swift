import SwiftUI

@main
struct BMWWorkshopApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            ContentView().environment(model)
                #if DEBUG
                .task { await UISmokeRunner.startIfRequested(model) }
                #endif
        }
    }
}
