import SwiftUI

@main
struct RedlineApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if model.serverURL.isEmpty {
                    SetupView(initialURL: "", onSave: { model.serverURL = $0 })
                } else {
                    InboxView()
                }
            }
            .environment(model)
        }
    }
}
