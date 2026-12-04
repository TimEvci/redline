import OSLog
import SwiftUI

@main
struct RedlineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    private var model: AppModel { delegate.model }

    init() {
        #if DEBUG
        PadFont.verify()
        PadMetrics.verify()
        RailLayout.verify()
        StepCardPlacement.verify()
        ReviewView.verifyTimeline()
        InputMode.verify()
        VoiceCapsule.verify()
        StepGrouping.verify()
        ReplayModel.verify()
        CanvasModel.verifySettle()
        CanvasModel.verifyTarget()
        ReviewArchive.verify()
        ZoomModel.verifyFollow()
        TimelineView.verify()
        PencilRouting.verify()
        ResayControl.verify()
        for family in PadFont.families {
            Logger(subsystem: "dev.tevci.redline", category: "fonts").debug("\(family): \(UIFont.fontNames(forFamilyName: family).joined(separator: ", "))")
        }
        #endif
        NavigationStyle.install()
    }

    var body: some Scene {
        WindowGroup {
            rootView
                .environment(model)
                .modifier(ToastHost(toast: model.toast))
                .tint(Theme.text)
                .onOpenURL { model.handleConnect($0) }

                .sheet(isPresented: Binding(
                    get: { model.pendingPairing != nil },
                    set: { if !$0 { model.cancelPairing() } }
                )) {
                    if let target = model.pendingPairing {
                        PairingConfirmSheet(target: target, onConnect: model.confirmPairing, onCancel: model.cancelPairing)
                    }
                }
        }
    }

    private var rootView: some View {
        #if DEBUG
        debugRoot
        #else
        root
        #endif
    }

    #if DEBUG
    @ViewBuilder
    private var debugRoot: some View {
        if UserDefaults.standard.bool(forKey: "RedlineDebugLandscape") {
            GeometryReader { geo in
                root
                    .environment(model)
                    .frame(width: geo.size.height, height: geo.size.width)
                    .rotationEffect(.degrees(-90))
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .ignoresSafeArea()
        } else {
            root
        }
    }
    #endif

    @ViewBuilder
    private var root: some View {
        if model.onboarding {
            OnboardingView()
        } else {
            InboxView()
        }
    }
}
