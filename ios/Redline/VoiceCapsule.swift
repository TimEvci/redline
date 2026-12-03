import SwiftUI

struct VoicePill: View {
    let notes: VoiceNotes
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var available: CGFloat = 0
    @State private var pulse = false

    private var open: Bool { notes.phase == .listening }
    private var preparing: Bool { notes.phase == .preparing }

    private var width: CGFloat {
        if open { return max(48, min(420, available)) }
        return preparing ? 112 : 48
    }

    private var morph: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82)
    }

    private func fade(_ delay: Double) -> Animation {
        .easeOut(duration: reduceMotion ? 0.15 : 0.12).delay(reduceMotion ? 0 : delay)
    }

    var body: some View {
        Color.clear
            .frame(height: 48)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
            .overlay { pill }
            .padding(.horizontal, Space.s16)
            .accessibilityElement(children: .contain)
    }

    private var pill: some View {
        Button(action: action) {
            ZStack {
                Image.icon("mic")
                    .font(.title3)
                    .foregroundStyle(Theme.text)
                    .opacity(open || preparing ? 0 : 1)
                    .scaleEffect(open && !reduceMotion ? 0.5 : 1)
                    .animation(open || preparing ? .easeOut(duration: 0.12) : fade(0.1), value: open || preparing)
                Waveform(meter: nil, reduceMotion: reduceMotion)
                    .opacity(preparing ? (reduceMotion ? 0.4 : (pulse ? 0.6 : 0.25)) : 0)
                    .animation(.easeOut(duration: 0.12), value: preparing)
                listening
                    .frame(width: width)
            }
            .frame(width: width, height: 48)
            .floating(in: Capsule())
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

    private var listening: some View {
        HStack(spacing: Space.s12) {
            Waveform(meter: notes.meter, reduceMotion: reduceMotion, active: open)
                .opacity(open ? 1 : 0)
                .animation(open ? fade(0.08) : .easeOut(duration: 0.1), value: open)
            transcript
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(open ? 1 : 0)
                .animation(open ? fade(0.14) : .easeOut(duration: 0.1), value: open)
            Image.icon("stop.fill")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 28, height: 28)
                .background(Theme.surfaceSunken, in: Circle())
                .opacity(open ? 1 : 0)
                .animation(open ? fade(0.14) : .easeOut(duration: 0.1), value: open)
        }
        .padding(.leading, Space.s16)
        .padding(.trailing, 10)
        .allowsHitTesting(false)
    }

    private var label: String {
        switch notes.phase {
        case .listening: "Stop voice notes"
        case .preparing: "Cancel voice notes"
        default: "Start voice notes"
        }
    }

    @ViewBuilder
    private var transcript: some View {
        let tail = notes.transcriptTail
        Group {
            if tail.settled.isEmpty && tail.volatile.isEmpty {
                Text("Listening\u{2026}")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("\(Text(tail.settled).foregroundStyle(Theme.text))\(Text(tail.volatile).foregroundStyle(Theme.textSecondary))")
                    .truncationMode(.head)
            }
        }
        .font(.footnote)
        .lineLimit(1)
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
    private static let barWidth: CGFloat = 3
    private static let gap: CGFloat = 3

    var body: some View {
        SwiftUI.TimelineView(.animation(paused: !active)) { _ in
            let now = CACurrentMediaTime()
            let heights = heights(now: now)
            let group = reduceMotion ? 0.35 + 0.65 * smoother.current : 1
            Canvas { gc, size in
                for (i, h) in heights.enumerated() {
                    let x = CGFloat(i) * (Self.barWidth + Self.gap)
                    let rect = CGRect(x: x, y: (size.height - h) / 2, width: Self.barWidth, height: h)
                    gc.fill(Path(roundedRect: rect, cornerRadius: Self.barWidth / 2), with: .color(Theme.text))
                }
            }
            .opacity(group)
        }
        .frame(width: 63, height: 28)
        .accessibilityHidden(true)
        .onChange(of: active) { _, now in if !now { smoother.reset() } }
    }

    private func heights(now: TimeInterval) -> [CGFloat] {
        guard active, let meter else { return Self.weights.map { _ in reduceMotion ? 10 : 4 } }
        smoother.step(now: now, raw: meter.raw(at: now))
        if reduceMotion { return Self.weights.map { _ in 10 } }
        return Self.weights.indices.map { i in
            let delay = Double(abs(i - 5)) * 0.025
            return 4 + 24 * CGFloat(Self.weights[i] * smoother.level(at: now - delay))
        }
    }
}

struct CaptionCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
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
