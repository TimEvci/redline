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
        if model.onboarding {
            OnboardingView()
        } else {
            InboxView()
        }
    }
}
