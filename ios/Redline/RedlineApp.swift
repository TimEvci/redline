import SwiftUI

@main
struct RedlineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    private var model: AppModel { delegate.model }

    init() {
        NavigationStyle.install()
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .modifier(ToastHost(toast: model.toast))
                .tint(Theme.text)
                .onOpenURL { model.handleConnect($0) }
        }
    }

    @ViewBuilder
    private var root: some View {
        #if DEBUG
        if let url = model.debugSetupURL, !url.isEmpty {
            SetupView(initialURL: url, onSave: { model.serverURL = $0 })
        } else {
            main
        }
        #else
        main
        #endif
    }

    @ViewBuilder
    private var main: some View {
        if model.serverURL.isEmpty {
            SetupView(initialURL: model.pairingURL ?? "", onSave: {
                model.pairingURL = nil
                model.serverURL = $0
            })
            .id(model.pairingURL)
        } else {
            InboxView()
        }
    }
}
