import SwiftUI

struct VoiceCapsule: View {
    let notes: VoiceNotes
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            .shadow(color: Theme.shadow.opacity(expanded ? 0.16 : 0), radius: 15, y: 12)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: expanded)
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
                .frame(maxWidth: 360, alignment: .leading)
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
        let glyph = VoiceGlyph(height: 18, scales: open && !reduceMotion ? Self.scales(speaking ? level : 0) : [1, 1, 1])
            .foregroundStyle(open ? Theme.accent : Theme.textTertiary)
            .frame(width: 24)
        if reduceMotion {
            glyph.opacity(open && speaking ? 1 : 0.6)
        } else if open {
            glyph.animation(.linear(duration: 0.08), value: level).animation(.easeOut(duration: 0.25), value: speaking)
        } else {
            glyph
                .opacity(breathing ? 0.35 : 1)
                .animation(preparing ? .easeInOut(duration: 0.7).repeatForever() : .default, value: breathing)
                .onAppear { breathing = preparing }
                .onChange(of: preparing) { _, now in breathing = now }
        }
    }

    static func scales(_ level: CGFloat) -> [CGFloat] {
        let rest: [CGFloat] = [0.9, 0.6, 0.65]
        let gain: [CGFloat] = [1.1, 1.4, 1.2]
        return (0..<3).map { rest[$0] + (1 - rest[$0]) * min(1, level * gain[$0]) }
    }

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
