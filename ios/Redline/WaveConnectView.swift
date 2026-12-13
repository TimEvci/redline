import SwiftUI

struct WaveConnectView: View {
    let setup: WelcomeConnection
    let leaveDemo: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Connect your agent")
                .font(WaveInk.font(44, .bold))
                .tracking(-1.4)
                .accessibilityAddTraits(.isHeader)
            Text("Redline works with T3 Code. Ask your agent in T3 Code on your computer to set it up. It shows a QR code to scan.")
                .font(WaveInk.font(18, .medium))
                .foregroundStyle(WaveInk.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .padding(.bottom, 24)
            if !setup.manual {
                promptCard.padding(.bottom, 28)
            }
            T3QuickSetup(setup: setup, leaveDemo: leaveDemo)
        }
        .frame(maxWidth: 520)
        .animation(reduced ? nil : .snappy(duration: 0.28), value: setup.manual)
    }

    static let prompt = "Connect my iPad to Redline with the redline skill from https://github.com/TimEvci/redline"

    private var promptCard: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Send this to your agent")
                    .font(WaveInk.font(14, .semibold))
                    .foregroundStyle(WaveInk.secondary)
                Text(Self.prompt)
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                UIPasteboard.general.string = Self.prompt
                Haptics.selection()
                withAnimation(reduced ? nil : .snappy(duration: 0.2)) { copied = true }
            } label: {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(WaveInk.background, in: Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(ChromePressStyle())
            .accessibilityLabel(copied ? "Copied" : "Copy prompt")
        }
        .padding(16)
        .background(WaveInk.surface, in: RoundedRectangle.smooth(18))
        .overlay(RoundedRectangle.smooth(18).strokeBorder(WaveInk.text.opacity(0.12)))
    }
}
