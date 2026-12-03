import SwiftUI

struct VoiceCapsule: View {
    let notes: VoiceNotes
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var open: Bool { notes.phase == .listening }
    private var preparing: Bool { notes.phase == .preparing }

    private var height: CGFloat {
        if open { return 86 }
        return preparing ? 76 : 44
    }

    private var morph: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.s8) {
            if open { bubble.transition(.opacity) }
            capsule
        }
        .animation(.easeOut(duration: 0.15), value: open)
        .accessibilityElement(children: .contain)
    }

    private var capsule: some View {
        Button(action: action) {
            ZStack {
                Image.icon("mic")
                    .font(.system(size: 18))
                    .foregroundStyle(Theme.textSecondary)
                    .opacity(open || preparing ? 0 : 1)
                    .animation(.easeOut(duration: 0.12), value: open || preparing)
                Waveform(meter: open ? notes.meter : nil, reduceMotion: reduceMotion, active: open)
                    .opacity(open || preparing ? (preparing ? (reduceMotion ? 0.4 : (pulse ? 0.6 : 0.25)) : 1) : 0)
                    .animation(.easeOut(duration: 0.12), value: open || preparing)
            }
            .frame(width: 44, height: height)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: Line.border))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(morph, value: notes.phase)
        .onChange(of: preparing, initial: true) { _, now in
            if now, !reduceMotion {
                pulse = false
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true }
            } else {
                withAnimation(nil) { pulse = false }
            }
        }
        .accessibilityLabel(label)
    }

    private var label: String {
        switch notes.phase {
        case .listening: "Stop voice notes"
        case .preparing: "Cancel voice notes"
        default: "Start voice notes"
        }
    }

    private var bubble: some View {
        let tail = notes.transcriptTail
        return Group {
            if tail.settled.isEmpty && tail.volatile.isEmpty {
                Text("Listening\u{2026}")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("\(Text(tail.settled).foregroundStyle(Theme.text))\(Text(tail.volatile).foregroundStyle(Theme.textSecondary))")
                    .truncationMode(.head)
            }
        }
        .padFont(.meta)
        .lineLimit(2)
        .padding(.horizontal, Space.s12)
        .padding(.vertical, Space.s8)
        .frame(maxWidth: 320, alignment: .trailing)
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .overlay(RoundedRectangle.smooth(Radius.card).strokeBorder(Theme.separator, lineWidth: Line.border))
        .fixedSize(horizontal: false, vertical: true)
        .allowsHitTesting(false)
    }
}

@MainActor
private final class WaveSmoother {
    private var level = 0.0
    private var last: TimeInterval?
    private var samples: [(time: TimeInterval, level: Double)] = []

    func reset() {
        level = 0
        last = nil
        samples = []
    }

    func step(now: TimeInterval, raw: Double) {
        let dt = min(0.1, max(0, now - (last ?? now)))
        last = now
        let tau = raw > level ? 0.045 : 0.22
        level += (raw - level) * (1 - exp(-dt / tau))
        samples.append((now, level))
        samples.removeAll { now - $0.time > 0.3 }
    }

    func level(at time: TimeInterval) -> Double {
        samples.last { $0.time <= time }?.level ?? samples.first?.level ?? level
    }

    var current: Double { level }
}

private struct Waveform: View {
    let meter: LevelMeter?
    let reduceMotion: Bool
    var active = false
    @State private var smoother = WaveSmoother()

    private static let weights: [Double] = [0.35, 0.5, 0.7, 0.85, 0.95, 1, 0.95, 0.85, 0.7, 0.5, 0.35]
    private static let barHeight: CGFloat = 3
    private static let gap: CGFloat = 3

    var body: some View {
        SwiftUI.TimelineView(.animation(paused: !active)) { _ in
            let now = CACurrentMediaTime()
            let widths = widths(now: now)
            let group = reduceMotion && active ? 0.35 + 0.65 * smoother.current : 1
            Canvas { gc, size in
                for (i, w) in widths.enumerated() {
                    let y = CGFloat(i) * (Self.barHeight + Self.gap)
                    let rect = CGRect(x: (size.width - w) / 2, y: y, width: w, height: Self.barHeight)
                    gc.fill(Path(roundedRect: rect, cornerRadius: Self.barHeight / 2), with: .color(active ? Theme.accent : Theme.voiceOutline))
                }
            }
            .opacity(group)
        }
        .frame(width: 28, height: 63)
        .accessibilityHidden(true)
        .onChange(of: active) { _, now in if !now { smoother.reset() } }
    }

    private func widths(now: TimeInterval) -> [CGFloat] {
        guard active, let meter else { return Self.weights.map { _ in 8 } }
        smoother.step(now: now, raw: meter.raw(at: now))
        if reduceMotion { return Self.weights.map { _ in 14 } }
        return Self.weights.indices.map { i in
            let delay = Double(abs(i - 5)) * 0.025
            return 8 + 20 * CGFloat(Self.weights[i] * smoother.level(at: now - delay))
        }
    }
}

struct CaptionCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .padFont(.meta)
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .padding(.horizontal, Space.s16)
            .padding(.vertical, Space.s8)
            .frame(minHeight: 36)
            .floating(in: Capsule())
            .frame(maxWidth: 420)
            .padding(.horizontal, Space.s16)
            .allowsHitTesting(false)
            .accessibilityLabel("Caption: \(text)")
    }
}
