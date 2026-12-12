import SwiftUI

private struct WaveWelcomeMetrics {
    let size: CGSize

    var landscape: Bool { size.width > size.height }
    var compact: Bool { size.width < 600 }
    var margin: CGFloat { compact ? 24 : 54 }
    var indent: CGFloat { compact ? 0 : 14 }
    var headline: CGFloat { min(88, max(40, (size.width - margin * 2) / 5.3)) }
}

private struct WaveHeroLayout<Content: View>: View {
    @ViewBuilder let content: (WaveWelcomeMetrics) -> Content

    var body: some View {
        GeometryReader { geo in
            let m = WaveWelcomeMetrics(size: geo.size)
            let scale = m.landscape ? max(geo.size.width / 1194, geo.size.height / 834) : geo.size.height * 0.6 / 834
            ZStack(alignment: .topLeading) {
                WaveInk.background
                WaveHeroArt()
                    .frame(width: 1194 * scale, height: 834 * scale)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomTrailing)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                ScrollView {
                    content(m)
                        .padding(.horizontal, m.margin)
                        .padding(.top, 57)
                        .padding(.bottom, 50)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height, alignment: .topLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .ignoresSafeArea()
    }
}

private struct WaveHeadline: View {
    let lines: [String]
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(WaveInk.font(size, .bold))
                    .tracking(-size * 0.047)
                    .foregroundStyle(WaveInk.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(minHeight: size * 0.98)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct WaveTextButton: View {
    let title: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(WaveInk.font(size))
                .foregroundStyle(WaveInk.text)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
    }
}

struct WaveWelcomeScreen: View {
    let tryReview: () -> Void
    let skip: () -> Void

    var body: some View {
        WaveHeroLayout { m in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    WaveBrand().frame(width: 160, height: 38)
                    Spacer(minLength: 16)
                    WaveTextButton(title: "Skip", size: 19, action: skip)
                }
                .frame(height: 38)
                Color.clear.frame(height: m.landscape ? max(24, m.size.height * 0.16) : 72)
                WaveHeadline(lines: ["Point it out.", "Say the rest."], size: m.headline)
                    .padding(.leading, m.indent)
                Text("Review agent work with Pencil and voice.")
                    .font(WaveInk.font(22, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 32)
                    .padding(.leading, m.indent + 7)
                if m.landscape {
                    Spacer(minLength: 32)
                } else {
                    Color.clear.frame(height: 56)
                }
                VStack(spacing: 12) {
                    WaveAction("Try a review", icon: "arrow.right", primary: true, action: tryReview)
                    Text("No sign-in needed")
                        .font(WaveInk.font(16, .medium))
                        .foregroundStyle(WaveInk.secondary)
                        .frame(minHeight: 44)
                }
                .frame(maxWidth: 306)
                .padding(.leading, m.compact ? 0 : 19)
            }
        }
    }
}

private struct WaveCompleteScreen: View {
    let openReviews: () -> Void
    let tryAgain: () -> Void

    var body: some View {
        WaveHeroLayout { m in
            VStack(alignment: .leading, spacing: 0) {
                WaveBrand().frame(width: 160, height: 38)
                Color.clear.frame(height: m.landscape ? max(24, m.size.height * 0.11) : 64)
                Image(systemName: "checkmark.circle")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(WaveInk.accent)
                    .padding(.leading, m.indent + 10)
                    .padding(.bottom, 16)
                    .accessibilityHidden(true)
                WaveHeadline(lines: ["Practice", "complete."], size: min(84, m.headline))
                    .padding(.leading, m.indent + 6)
                Text("Nothing was sent.")
                    .font(WaveInk.font(23, .medium))
                    .foregroundStyle(WaveInk.text)
                    .padding(.top, 28)
                    .padding(.leading, m.indent + 11)
                if m.landscape {
                    Spacer(minLength: 32)
                } else {
                    Color.clear.frame(height: 56)
                }
                VStack(spacing: 12) {
                    WaveAction("Open reviews", icon: "arrow.right", action: openReviews)
                    WaveTextButton(title: "Try again", size: 18, action: tryAgain)
                }
                .frame(maxWidth: 306)
                .padding(.leading, m.compact ? 0 : 19)
            }
        }
    }
}

struct WaveWelcomePracticeFlow: View {
    let openReviews: () -> Void
    let close: () -> Void
    @State private var complete = false
    @State private var attempt = 0

    var body: some View {
        ZStack {
            if complete {
                WaveCompleteScreen(openReviews: openReviews) {
                    attempt += 1
                    complete = false
                }
                .transition(.opacity)
            } else {
                WavePractice(onFinish: { complete = true }, onClose: close)
                    .id(attempt)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: complete)
        .preferredColorScheme(.dark)
    }
}
