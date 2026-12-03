import SwiftUI

struct VoiceCapsule: View {
    let notes: VoiceNotes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Space.s8) {
            if notes.phase == .preparing {
                ProgressView().controlSize(.small)
                Text("Preparing speech\u{2026}")
                    .foregroundStyle(Theme.textSecondary)
            } else {
                levelDot
                transcript
            }
        }
        .font(.footnote)
        .padding(.horizontal, Space.s12)
        .frame(minHeight: 36)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .frame(maxWidth: 420)
        .padding(.horizontal, Space.s16)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(notes.phase == .preparing ? "Preparing voice notes" : "Listening for voice notes")
    }

    private var levelDot: some View {
        Circle()
            .fill(Theme.accent)
            .frame(width: 8, height: 8)
            .scaleEffect(reduceMotion ? 1 : 1 + 0.6 * notes.level)
            .opacity(reduceMotion ? 0.4 + 0.6 * notes.level : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: notes.level)
    }

    @ViewBuilder
    private var transcript: some View {
        let tail = notes.transcriptTail
        if tail.settled.isEmpty && tail.volatile.isEmpty {
            Text("Listening\u{2026}")
                .foregroundStyle(Theme.textSecondary)
        } else {
            Text("\(Text(tail.settled).foregroundStyle(Theme.text))\(Text(tail.volatile).foregroundStyle(Theme.textSecondary))")
                .lineLimit(1)
                .truncationMode(.head)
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
            .background(Theme.surface, in: Capsule())
            .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            .frame(maxWidth: 420)
            .padding(.horizontal, Space.s16)
            .allowsHitTesting(false)
            .accessibilityLabel("Caption: \(text)")
    }
}
