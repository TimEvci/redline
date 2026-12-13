import SwiftUI

enum OnboardingStep: String {
    case welcome, learn, connect
}

struct OnboardingView: View {
    static let tourKey = "RedlineTourDone"

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(Self.tourKey) private var tourDone = false
    @State private var step = OnboardingStep.welcome
    @State private var setup = WelcomeConnection()
    @State private var voice = VoiceNotes()
    @State private var showSample = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 900 && geo.size.width > geo.size.height
            let pad = min(72, geo.size.width * 0.065)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        if step != .welcome { topBar.padding(.bottom, wide ? 8 : 24) }
                        content(wide: wide)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Color.clear.frame(height: 1).id("end")
                    }
                    .frame(minHeight: max(0, geo.size.height - 64))
                    .padding(.horizontal, pad)
                    .padding(.vertical, 32)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: setup.manual) { _, value in
                    if value {
                        withAnimation(reduced ? nil : .easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
                    }
                }
                .onChange(of: step) { _, _ in proxy.scrollTo("top", anchor: .top) }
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
                        .opacity(step == .learn ? 0.1 : 0.24)
                        .clipped()
                }
            }.ignoresSafeArea()
        }
        .onAppear {
            step = tourDone ? .connect : .welcome
            #if DEBUG
            if let debug = UserDefaults.standard.string(forKey: "RedlineDebugOnboardingStep").flatMap(OnboardingStep.init) { step = debug }
            if UserDefaults.standard.bool(forKey: "RedlineDebugConnectManual") { setup.manual = true }
            #endif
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

    @ViewBuilder
    private func content(wide: Bool) -> some View {
        Group {
            switch step {
            case .welcome:
                WaveWelcomeView(wide: wide) { go(.learn) }
            case .learn:
                WavePractice(voice: voice, wide: wide) {
                    tourDone = true
                    go(.connect)
                }
            case .connect:
                WaveConnectView(setup: setup) { voice.discard() }
            }
        }
        .id(step)
        .transition(.opacity)
    }

    private var topBar: some View {
        HStack {
            Button {
                go(step == .connect ? .learn : .welcome)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(WaveInk.surface, in: Circle())
            }
            .accessibilityLabel("Back")
            .disabled(setup.pairing)
            Spacer()
            HStack(spacing: 8) {
                ForEach([OnboardingStep.welcome, .learn, .connect], id: \.self) { item in
                    Capsule()
                        .fill(item == step ? WaveInk.text : WaveInk.text.opacity(0.25))
                        .frame(width: item == step ? 22 : 8, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(step == .learn ? "Step 2 of 3" : "Step 3 of 3")
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .buttonStyle(ChromePressStyle())
        .id("top")
    }

    private func go(_ next: OnboardingStep) {
        if step == .learn { voice.discard() }
        if next != .connect { setup.address = ""; setup.manual = false }
        Haptics.selection()
        withAnimation(reduced ? nil : .easeOut(duration: 0.22)) { step = next }
    }
}
