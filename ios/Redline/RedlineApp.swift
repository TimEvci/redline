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
        InputMode.verify()
        VoiceCapsule.verify()
        StepGrouping.verify()
        CanvasModel.verifySettle()
        CanvasModel.verifyTarget()
        ReviewArchive.verify()
        ZoomModel.verifyFollow()
        PencilRouting.verify()
        T3LinkedFiles.verify()
        T3MarkdownBlock.verify()
        T3LibraryFilter.verify()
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
                .onOpenURL(perform: pair)
        }
    }

    private func pair(_ url: URL) {
        guard let target = T3SetupLink.target(url.absoluteString), model.t3.state == .signedOut else { return }
        Task { await model.t3.connectDevice(target, device: model.device) }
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
        InboxView()
    }
}
