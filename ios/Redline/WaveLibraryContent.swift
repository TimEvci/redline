import SwiftUI

struct WaveLibraryEmpty: View {
    let t3Host: String?
    let openImage: () -> Void
    let sample: () -> Void
    let connectT3: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            WaveLibraryIllustration()
                .padding(.bottom, 44)
            Text("Ready for your first review")
                .font(WaveInk.font(34, .bold))
                .tracking(-1.15)
                .foregroundStyle(WaveInk.text)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Mark up a screenshot, then send it to a T3 Code thread or share it.")
                .font(WaveInk.font(20, .medium))
                .foregroundStyle(WaveInk.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 14)
            VStack(spacing: Space.s12) {
                WaveAction("Open image", icon: "photo", primary: true, action: openImage)
                if t3Host == nil {
                    WaveAction("Connect T3 Code", icon: "link", action: connectT3)
                        .accessibilityHint("Sign in to send reviews to a T3 Code thread. Not needed to share.")
                }
            }
            .frame(maxWidth: 310)
            .padding(.top, 48)
            Button(action: sample) {
                Text("Try the sample")
                    .font(WaveInk.font(19, .bold))
                    .foregroundStyle(WaveInk.text)
                    .frame(minWidth: 160, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressStyle())
            .padding(.top, 20)
            if let t3Host {
                HStack(spacing: Space.s8) {
                    Circle().fill(Theme.success).frame(width: 6, height: 6)
                    Text("T3 Code")
                        .font(.mono(.footnote))
                        .foregroundStyle(WaveInk.secondary)
                    ServerAddress(text: t3Host, font: .mono(.footnote), color: WaveInk.secondary)
                }
                .padding(.top, Space.s16)
            }
        }
        .padding(.top, Space.s32)
    }
}

private struct WaveLibraryIllustration: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Image(decorative: "JuniperRidge")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 200, height: 119)
                    .clipShape(RoundedRectangle.smooth(17))
                ZStack {
                    HStack(spacing: 16) {
                        Capsule().fill(Theme.voiceOutline).frame(width: 70, height: 6)
                        Capsule().fill(Theme.voiceOutline.opacity(0.4)).frame(width: 60, height: 6)
                    }
                    Ellipse()
                        .stroke(WaveInk.accent, lineWidth: 4)
                        .frame(width: 138, height: 34)
                }
                .frame(width: 200, height: 43)
            }
            .background(Theme.paper, in: RoundedRectangle.smooth(21))
            .rotationEffect(.degrees(-9))
            Image(decorative: "WavePencil")
                .resizable()
                .interpolation(.high)
                .frame(width: 224, height: 104)
                .rotationEffect(.degrees(-38), anchor: .leading)
                .shadow(color: .black.opacity(0.28), radius: 1.5, x: 0, y: 2)
                .shadow(color: .black.opacity(0.32), radius: 6, x: 3, y: 9)
                .offset(x: 100, y: 109)
        }
        .frame(width: 280, height: 190, alignment: .topLeading)
        .offset(x: 10)
        .accessibilityHidden(true)
    }
}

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
