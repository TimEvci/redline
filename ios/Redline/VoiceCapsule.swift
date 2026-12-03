import SwiftUI

struct VoiceCapsule: View {
    let notes: VoiceNotes
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var speaking = false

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
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.82), value: expanded)
        .task(id: open) { await listen() }
        .accessibilityLabel(label)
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
        let symbol = Image(systemName: "waveform")
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(open ? Theme.accent : Theme.textTertiary)
            .frame(width: 24)
            .accessibilityHidden(true)
        if reduceMotion {
            symbol.opacity(open && speaking ? 1 : 0.6)
        } else if open {
            symbol.symbolEffect(.variableColor.iterative, options: .speed(0.8), isActive: speaking)
        } else {
            symbol.symbolEffect(.pulse, options: .repeating, isActive: preparing)
        }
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
        guard open else {
            speaking = false
            return
        }
        var heard = -Double.infinity
        while !Task.isCancelled {
            let now = CACurrentMediaTime()
            if notes.meter.raw(at: now) > 0.08 { heard = now }
            let next = now - heard < 0.6
            if next != speaking { speaking = next }
            try? await Task.sleep(for: .milliseconds(120))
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
