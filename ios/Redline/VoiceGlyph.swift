import SwiftUI

struct VoiceGlyph: View {
    var height: CGFloat = 9
    var scales: [CGFloat] = [1, 1, 1]
    var pulsing = false
    var heights: [CGFloat] = VoiceGlyph.heights

    static let heights: [CGFloat] = [5, 14, 9]
    static let liveHeights: [CGFloat] = [10, 14, 11]
    static let dot: CGFloat = 4
    static let period = 0.9
    static let stagger = 0.15

    var body: some View {
        if pulsing {
            SwiftUI.TimelineView(.animation) { context in
                bars(Self.pulse(at: context.date.timeIntervalSinceReferenceDate))
            }
        } else {
            bars(scales)
        }
    }

    static func pulse(at time: TimeInterval) -> [CGFloat] {
        (0..<3).map { i in
            let phase = (time - Double(i) * stagger) / period
            return CGFloat(1 - 0.55 * (0.5 - 0.5 * cos(2 * .pi * phase)))
        }
    }

    private func bars(_ scales: [CGFloat]) -> some View {
        let k = height / 14
        return HStack(spacing: 2 * k) {
            ForEach(0..<3, id: \.self) { i in
                Capsule()
                    .frame(width: Self.dot * k, height: max(Self.dot * k, heights[i] * k * (i < scales.count ? scales[i] : 1)))
            }
        }
        .frame(width: 16 * k, height: height)
        .accessibilityHidden(true)
    }
}

struct VoiceNotch: View {
    let diameter: CGFloat
    let selected: Bool
    let pulsing: Bool
    let animateIn: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat
    @State private var fired = false

    init(diameter: CGFloat, selected: Bool, pulsing: Bool, animateIn: Bool) {
        self.diameter = diameter
        self.selected = selected
        self.pulsing = pulsing
        self.animateIn = animateIn
        _scale = State(initialValue: animateIn ? 0 : 1)
    }

    private var offset: CGFloat { (diameter * 0.707 / 2).rounded() }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Theme.accent, lineWidth: 2)
                .frame(width: diameter, height: diameter)
                .keyframeAnimator(initialValue: CGFloat(0), trigger: fired) { content, t in
                    content
                        .scaleEffect(1 + t * 0.6)
                        .opacity(t > 0 && t < 1 ? 0.45 * Double(1 - t) : 0)
                } keyframes: { _ in
                    LinearKeyframe(1, duration: 0.6)
                }
            VoiceGlyph(height: 9, pulsing: pulsing && !reduceMotion)
                .foregroundStyle(selected ? Theme.onAccent : Theme.accent)
                .frame(width: 16, height: 16)
                .background(selected ? Theme.accentFill : Theme.bg, in: Circle())
                .scaleEffect(reduceMotion ? 1 : scale)
                .opacity(reduceMotion ? Double(min(1, scale)) : 1)
                .offset(x: offset, y: offset)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear(perform: popIn)
    }

    private func popIn() {
        guard scale == 0 else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { scale = 1 }
            return
        }
        withAnimation(.spring(duration: 0.18, bounce: 0)) { scale = 1.3 } completion: {
            withAnimation(.spring(duration: 0.3, bounce: 0.4)) { scale = 1 }
        }
        fired = true
    }
}
