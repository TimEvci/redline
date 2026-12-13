import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var setup = WelcomeConnection()
    @State private var voice = VoiceNotes()
    @State private var showSample = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 900 && geo.size.width > geo.size.height
            let pad = min(72, geo.size.width * 0.065)
            let room = geo.size.width - pad * 2
            let page = min(wide ? room * 0.54 : room, wide ? 660 : 550)
            let layout = wide ? AnyLayout(HStackLayout(spacing: room * 0.065)) : AnyLayout(VStackLayout(spacing: 26))
            ScrollViewReader { proxy in
                ScrollView {
                    layout {
                        if !wide { WaveBrand() }
                        WaveWelcomeView(setup: setup, wide: wide) {
                            voice.discard()
                        }
                        .frame(maxWidth: wide ? .infinity : 400)
                        .id("connect")
                        WavePractice(voice: voice).frame(width: page)
                        if !wide { T3QuickSetup(setup: setup) { voice.discard() }.frame(maxWidth: 400).id("manual") }
                    }
                    .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 64))
                    .padding(.horizontal, pad)
                    .padding(.vertical, 32)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: setup.manual) { _, value in
                    if value {
                        withAnimation(reduced ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo(wide ? "connect" : "manual", anchor: .bottom) }
                    }
                }
            }
        }
        .foregroundStyle(WaveInk.text)
        .background {
            ZStack {
                WaveInk.background
                GeometryReader { geo in
                    let scale = max(geo.size.width / 1194, geo.size.height * 0.65 / 834)
                    WaveHeroArt()
                        .frame(width: 1194 * scale, height: 834 * scale)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
                        .opacity(0.24)
                        .clipped()
                }
            }.ignoresSafeArea()
        }
        .onChange(of: scene) { _, phase in
            if phase == .background { Task { await voice.stop(haptic: false) } }
        }
        .onDisappear { voice.discard() }
        #if DEBUG
        .task { if model.debugSample { showSample = true } }
        .fullScreenCover(isPresented: $showSample) { SampleFlow { showSample = false } }
        #endif
    }
}
