import SwiftUI

struct WaveLibraryMessage: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: Space.s12) {
            Text(title)
                .font(WaveInk.font(34, .bold))
                .tracking(-1.15)
                .foregroundStyle(WaveInk.text)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(WaveInk.font(20, .medium))
                .foregroundStyle(WaveInk.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 420)
    }
}
