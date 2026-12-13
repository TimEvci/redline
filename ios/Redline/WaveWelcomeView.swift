import SwiftUI

struct WaveWelcomeView: View {
    let wide: Bool
    let start: () -> Void

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 56)) : AnyLayout(VStackLayout(spacing: 36))
        layout {
            VStack(alignment: wide ? .leading : .center, spacing: 0) {
                WaveBrand().padding(.bottom, wide ? 30 : 24)
                Group {
                    if wide {
                        VStack(alignment: .leading, spacing: -18) {
                            Text("Draw it.")
                            Text("Say it.")
                        }
                    } else {
                        Text("Draw it. Say it.")
                    }
                }
                .font(WaveInk.font(wide ? 76 : 56, .bold))
                .tracking(-3)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Text("Mark up your agent’s work and see the revision in the same thread.")
                    .font(WaveInk.font(20, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                if wide { action(leading: true).padding(.top, 40) }
            }
            .multilineTextAlignment(wide ? .leading : .center)
            .frame(maxWidth: wide ? 440 : 520)
            WaveDemo().frame(maxWidth: wide ? .infinity : 620)
            if !wide { action(leading: false) }
        }
    }

    private func action(leading: Bool) -> some View {
        VStack(alignment: leading ? .leading : .center, spacing: 14) {
            WaveAction("Get started", icon: "arrow.right", primary: true, action: start)
                .frame(width: 260)
            Text("Works with T3 Code out of the box.")
                .font(WaveInk.font(15, .medium))
                .foregroundStyle(WaveInk.secondary)
                .multilineTextAlignment(leading ? .leading : .center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 400, alignment: leading ? .leading : .center)
    }
}
