import SwiftUI

struct VoicePill: View {
    let notes: VoiceNotes
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var open: Bool { notes.phase == .listening }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                if open {
                    LevelBars(level: notes.level, reduceMotion: reduceMotion)
                    transcript
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "stop.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else if notes.phase == .preparing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "mic")
                        .font(.title3)
                        .foregroundStyle(Theme.text)
                }
            }
            .padding(.horizontal, open ? Space.s12 : 0)
            .frame(width: open ? nil : 48, height: 48)
            .frame(maxWidth: open ? 420 : 48)
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, Space.s16)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.22), value: notes.phase)
        .accessibilityLabel(label)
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

private struct LevelBars: View {
    let level: Double
    let reduceMotion: Bool

    private static let weights: [Double] = [0.6, 1, 0.8]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Self.weights.indices, id: \.self) { i in
                Capsule()
                    .fill(Theme.surface)
                    .frame(width: 2.5, height: reduceMotion ? 10 : 6 + 10 * min(1, level * Self.weights[i]))
            }
        }
        .opacity(reduceMotion ? 0.4 + 0.6 * level : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: level)
        .frame(width: 28, height: 28)
        .background(Theme.text, in: Circle())
        .accessibilityHidden(true)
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
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .frame(maxWidth: 420)
            .padding(.horizontal, Space.s16)
            .allowsHitTesting(false)
            .accessibilityLabel("Caption: \(text)")
    }
}
