import SwiftUI

struct WaveConnectView: View {
    let setup: WelcomeConnection
    let leaveDemo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Connect your agent")
                .font(WaveInk.font(44, .bold))
                .tracking(-1.4)
                .accessibilityAddTraits(.isHeader)
            Text("Redline sends your marks and words to your agent’s thread and shows the reply. Pair it with T3 Code on your computer.")
                .font(WaveInk.font(18, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .padding(.bottom, 28)
            if !setup.manual {
                VStack(alignment: .leading, spacing: 16) {
                    step(1, "On your computer, open T3 Code and go to Settings › Access.")
                    step(2, "Create a pairing link and copy it. You can also run t3 pair.")
                    step(3, "Tap Connect below. Redline reads the link from the clipboard.")
                }
                .padding(.bottom, 32)
            }
            T3QuickSetup(setup: setup, leaveDemo: leaveDemo)
        }
        .frame(maxWidth: 520)
        .animation(reduced ? nil : .snappy(duration: 0.28), value: setup.manual)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("\(number)")
                .font(WaveInk.font(15, .bold))
                .frame(width: 30, height: 30)
                .overlay(Circle().strokeBorder(WaveInk.text.opacity(0.3)))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
                .accessibilityHidden(true)
            Text(text)
                .font(WaveInk.font(18, .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
