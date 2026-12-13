import SwiftUI

struct WaveWelcomeView: View {
    let setup: WelcomeConnection
    let wide: Bool
    let leaveDemo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(alignment: wide ? .leading : .center, spacing: 0) {
            if wide { WaveBrand().padding(.bottom, 30) }
            Text(wide ? "Draw it.\nSay it." : "Draw it. Say it.")
                .font(WaveInk.font(wide ? 76 : 52, .bold))
                .tracking(-3)
                .lineSpacing(-8)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
            Text("Mark up your agent’s work and see the revision in the same thread.")
                .font(WaveInk.font(20, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
                .padding(.bottom, wide ? 36 : 0)
            if wide { T3QuickSetup(setup: setup, leaveDemo: leaveDemo) }
        }
        .multilineTextAlignment(wide ? .leading : .center)
        .animation(reduced ? nil : .snappy(duration: 0.28), value: setup.manual)
    }
}
