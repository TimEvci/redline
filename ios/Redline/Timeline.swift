import SwiftUI

struct ResayControl {
    let active: UUID?
    let busy: Bool
    let start: (UUID) -> Void
}

struct TimelineView: View {
    let steps: StepsModel
    let replay: ReplayModel
    let showTime: Bool
    let onSelect: (UUID) -> Void
    let onPlay: () -> Void

    @State private var scrubbing = false

    private var focusedID: UUID? { replay.mode != .off ? replay.currentStepID : steps.selectedID }

    private var elapsed: Double { replay.mode == .off ? 0 : replay.playhead }

    private var progress: Double { replay.total > 0 ? min(1, elapsed / replay.total) : 0 }

    var body: some View {
        HStack(spacing: 12) {
            playButton
            track
            if showTime {
                Text("\(ClockLabel.text(elapsed)) / \(ClockLabel.text(replay.total))")
                    .padFont(.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize()
                    .accessibilityLabel("Time \(ClockLabel.text(elapsed)) of \(ClockLabel.text(replay.total))")
            }
        }
        .frame(height: 44)
    }

    private var playButton: some View {
        Button(action: onPlay) {
            Image(systemName: replay.mode == .playing ? "pause.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 11))
                .foregroundStyle(Theme.bg)
                .frame(width: 28, height: 28)
                .background(Theme.text, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!replay.available)
        .opacity(replay.available ? 1 : 0.4)
        .accessibilityLabel(replay.mode == .playing ? "Pause replay" : "Play replay")
    }

    private var track: some View {
        GeometryReader { geo in
            let inset: CGFloat = 8
            let width = max(1, geo.size.width - inset * 2)
            let total = max(replay.total, 0.01)
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track).frame(width: width, height: 2).offset(x: inset)
                Capsule().fill(Theme.accent).frame(width: width * progress, height: 2).offset(x: inset)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(scrub(inset: inset, width: width, total: total))
                    .accessibilityElement()
                    .accessibilityLabel("Replay position")
                    .accessibilityValue(ClockLabel.text(elapsed))
                    .accessibilityAdjustableAction { direction in
                        replay.seek(to: elapsed + (direction == .increment ? 1 : -1))
                    }
                ForEach(steps.steps) { step in
                    if let time = steps.timeline?.replayTime(ofStep: step.id) {
                        dot(step, selected: step.id == focusedID)
                            .position(x: inset + width * min(1, max(0, time / total)), y: geo.size.height / 2)
                    }
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 44)
        .animation(.easeOut(duration: 0.18), value: focusedID)
    }

    private func dot(_ step: Step, selected: Bool) -> some View {
        Button { onSelect(step.id) } label: {
            ZStack {
                if selected {
                    Circle().fill(Theme.accent.opacity(0.2)).frame(width: 24, height: 24)
                    Circle().fill(Theme.accent).frame(width: 16, height: 16)
                } else if step.kind == .mark {
                    Circle().fill(Theme.accent).frame(width: 10, height: 10)
                } else {
                    Circle().fill(Theme.bg).frame(width: 10, height: 10)
                    Circle()
                        .strokeBorder(Theme.voiceOutline, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2]))
                        .frame(width: 10, height: 10)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(step.number), \(step.kind == .mark ? "ink" : "voice")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func scrub(inset: CGFloat, width: CGFloat, total: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard replay.available else { return }
                if !scrubbing {
                    scrubbing = true
                    replay.scrub(began: true)
                }
                replay.seek(to: total * Double(min(1, max(0, (value.location.x - inset) / width))))
            }
            .onEnded { _ in
                guard scrubbing else { return }
                scrubbing = false
                replay.scrub(began: false)
            }
    }
}
