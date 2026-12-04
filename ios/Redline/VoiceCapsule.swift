import SwiftUI

struct VoiceCapsule: View {
    let notes: VoiceNotes
    var maxWordsWidth: CGFloat = 360
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var speaking = false
    @State private var level: CGFloat = 0
    @State private var breathing = false

    private var open: Bool { notes.phase == .listening }
    private var preparing: Bool { notes.phase == .preparing }
    private var expanded: Bool { open || preparing }

    var body: some View {
        Button(action: action) {
            Group {
                if expanded { pill } else { mic }
            }
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: Line.border))
            .shadow(color: Theme.shadow.opacity(expanded ? (colorScheme == .dark ? 0.45 : 0.16) : 0), radius: 15, y: 12)
            .contentShape(Capsule())
        }
        .buttonStyle(ChromePressStyle())
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: expanded)
        .task(id: open) { await listen() }
        .accessibilityLabel(label)
        .accessibilityValue(open ? spoken : "")
    }

    private var spoken: String {
        let tail = notes.transcriptTail
        return tail.settled + tail.volatile
    }

    private var mic: some View {
        Image.icon("mic")
            .font(.system(size: 18))
            .foregroundStyle(Theme.textSecondary)
            .frame(width: 44, height: 44)
    }

    private var pill: some View {
        HStack(spacing: Space.s12) {
            wave
            words
                .frame(maxWidth: maxWordsWidth, alignment: .leading)
            Image(systemName: "stop.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 28, height: 28)
                .background(Theme.accentFill, in: Circle())
                .opacity(open ? 1 : 0.4)
        }
        .padding(.leading, Space.s16)
        .padding(.trailing, Space.s8)
        .frame(height: 44)
        .fixedSize()
    }

    @ViewBuilder
    private var wave: some View {
        if open && reduceMotion {
            ZStack {
                VoiceGlyph(height: 18)
                    .opacity(speaking ? 1 : 0)
                VoiceGlyph(height: 18, scales: Self.scales(level: 0, speaking: false))
                    .opacity(speaking ? 0 : Self.restOpacity)
            }
            .foregroundStyle(Theme.accent)
            .frame(width: 24)
            .animation(.easeOut(duration: 0.15), value: speaking)
        } else if open {
            VoiceGlyph(height: 18, scales: Self.scales(level: level, speaking: speaking), heights: VoiceGlyph.liveHeights)
                .foregroundStyle(Theme.accent)
                .opacity(speaking ? 1 : Self.restOpacity)
                .frame(width: 24)
                .animation(speaking ? .snappy(duration: 0.2) : .easeOut(duration: 0.2), value: speaking)
                .animation(.linear(duration: 0.08), value: level)
        } else {
            let glyph = VoiceGlyph(height: 18)
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 24)
            if reduceMotion {
                glyph.opacity(0.6)
            } else {
                glyph
                    .opacity(breathing ? 0.35 : 1)
                    .animation(preparing ? .easeInOut(duration: 0.7).repeatForever() : .default, value: breathing)
                    .onAppear { breathing = preparing }
                    .onChange(of: preparing) { _, now in breathing = now }
            }
        }
    }

    static let restOpacity = 0.55
    private static let quietLevel: CGFloat = 0.15
    private static let loudLevel: CGFloat = 0.9
    private static let gain: [CGFloat] = [1.1, 1, 1.2]

    static func scales(level: CGFloat, speaking: Bool) -> [CGFloat] {
        guard speaking else { return [0, 0, 0] }
        let t = min(1, max(0, (level - quietLevel) / (loudLevel - quietLevel)))
        return gain.map { min(1, 0.4 + 0.6 * min(1, t * $0)) }
    }

    #if DEBUG
    static func verify() {
        let silent = scales(level: 0.9, speaking: false)
        assert(silent == [0, 0, 0], "Silence collapses all three bars to equal dots")
        assert(scales(level: 0, speaking: false) == silent, "Silent level does not matter")
        let heights = VoiceGlyph.liveHeights
        func bars(_ level: CGFloat) -> [CGFloat] {
            zip(heights, scales(level: level, speaking: true)).map { max(VoiceGlyph.dot, $0 * $1) }
        }
        let levels: [CGFloat] = [0.15, 0.3, 0.5, 0.7, 0.9, 1.0]
        for (quiet, loud) in zip(levels, levels.dropFirst()) {
            let q = bars(quiet), l = bars(loud)
            assert((0..<3).allSatisfy { l[$0] >= q[$0] }, "Louder speech never gives shorter bars")
        }
        let quietBars = bars(0.15), loudBars = bars(1)
        assert((0..<3).allSatisfy { loudBars[$0] > quietBars[$0] }, "Loud bars are taller than quiet bars")
        assert((0..<3).allSatisfy { loudBars[$0] - quietBars[$0] >= 5 }, "Every bar, also the first, visibly moves with the level")
        for level: CGFloat in [0.15, 0.5, 1] {
            let h = bars(level)
            assert(h[1] > h[0] && h[1] > h[2], "The middle bar stays tallest at level \(level)")
        }
        assert((0..<3).allSatisfy { abs(scales(level: 0.15, speaking: true)[$0] - 0.4) < 0.01 }, "Quiet speech shows about 40 percent")
        assert(scales(level: 1, speaking: true) == [1, 1, 1], "Loud speech reaches full height")
        assert(scales(level: 5, speaking: true).allSatisfy { $0 <= 1 }, "No bar exceeds the glyph height")
    }
    #endif

    private var words: some View {
        let tail = notes.transcriptTail
        return Group {
            if !open || (tail.settled.isEmpty && tail.volatile.isEmpty) {
                Text(open ? "Listening\u{2026}" : "Starting\u{2026}")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("\(Text(tail.settled).foregroundStyle(Theme.text))\(Text(tail.volatile).foregroundStyle(Theme.textSecondary))")
            }
        }
        .padFont(.note)
        .lineLimit(1)
        .truncationMode(.head)
    }

    private var label: String {
        switch notes.phase {
        case .listening: "Stop voice notes"
        case .preparing: "Cancel voice notes"
        default: "Start voice notes"
        }
    }

    private func listen() async {
        breathing = preparing
        guard open else {
            speaking = false
            level = 0
            return
        }
        var heard = -Double.infinity
        var smooth = 0.0
        while !Task.isCancelled {
            let now = CACurrentMediaTime()
            let raw = notes.meter.raw(at: now)
            if raw > 0.08 { heard = now }
            let next = now - heard < 0.6
            if next != speaking { speaking = next }
            smooth += (raw - smooth) * (raw > smooth ? 0.6 : 0.25)
            let rounded = CGFloat((smooth * 40).rounded() / 40)
            if rounded != level { level = rounded }
            try? await Task.sleep(for: .milliseconds(40))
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
