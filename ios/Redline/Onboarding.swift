import SwiftUI

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var practicing = false
    @State private var showSample = false

    var body: some View {
        ZStack {
            if practicing {
                WaveWelcomePracticeFlow(openReviews: { model.finishOnboarding() }, close: { practicing = false })
                    .transition(.opacity)
            } else {
                WaveWelcomeScreen(tryReview: { practicing = true }, skip: { model.finishOnboarding() })
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: practicing)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showSample) {
            SampleFlow { showSample = false }
        }
        #if DEBUG
        .task { if model.debugSample { showSample = true } }
        #endif
    }
}
