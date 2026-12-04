import SwiftUI

struct ResayControl {
    enum Voice: Equatable {
        case add
        case again
        case stop
        case waiting
    }

    let active: UUID?
    let recording: Bool
    let busy: Bool
    let start: (UUID) -> Void

    func voice(for id: UUID, hasWords: Bool) -> Voice {
        if active == id || (active == nil && recording) { return .stop }
        if busy { return .waiting }
        return hasWords ? .again : .add
    }

    #if DEBUG
    static func verify() {
        let a = UUID()
        let b = UUID()
        func control(active: UUID? = nil, recording: Bool = false, busy: Bool = false) -> ResayControl {
            ResayControl(active: active, recording: recording, busy: busy, start: { _ in })
        }
        assert(control().voice(for: a, hasWords: false) == .add, "Idle step without words adds voice")
        assert(control().voice(for: a, hasWords: true) == .again, "Idle step with words says again")
        assert(control(recording: true, busy: true).voice(for: a, hasWords: true) == .stop, "Recording shows Stop on any open card")
        assert(control(active: a, busy: true).voice(for: a, hasWords: true) == .stop, "The step being re-said shows Stop")
        assert(control(active: a, busy: true).voice(for: b, hasWords: true) == .waiting, "Another step waits while one is re-said")
        assert(control(busy: true).voice(for: a, hasWords: false) == .waiting, "A starting recorder waits")
    }
    #endif
}

struct TimelineView: View {
    let steps: StepsModel
    let replay: ReplayModel
    let showTime: Bool
    let onSelect: (UUID) -> Void
    let onPlay: () -> Void
    let onClose: () -> Void

    @State private var scrubbing = false
    @State private var scrubTarget: UUID?
    @GestureState private var touching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            Button(action: onClose) {
                Image.icon("xmark")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.text)
                    .frame(width: 28, height: 28)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.separator, lineWidth: Line.border))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressStyle())
            .opacity(replay.mode == .off ? 0 : 1)
            .animation(.easeOut(duration: 0.18), value: replay.mode == .off)
            .allowsHitTesting(replay.mode != .off)
            .accessibilityHidden(replay.mode == .off)
            .accessibilityLabel("Close replay")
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
        .buttonStyle(ChromePressStyle())
        .disabled(!replay.available)
        .opacity(replay.available ? 1 : 0.4)
        .accessibilityLabel(replay.mode == .playing ? "Pause replay" : "Play replay")
    }

    private var dense: Bool { steps.steps.count > 30 }

    private var track: some View {
        GeometryReader { geo in
            let inset: CGFloat = 8
            let width = max(1, geo.size.width - inset * 2)
            let total = max(replay.total, 0.01)
            let marks = steps.steps.compactMap { step in
                steps.timeline?.replayTime(ofStep: step.id).map { (step: step, time: $0) }
            }
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track).frame(width: width, height: 2).offset(x: inset)
                Capsule().fill(Theme.accent).frame(width: width * progress, height: 2).offset(x: inset)
                ForEach(marks, id: \.step.id) { mark in
                    dot(mark.step, selected: mark.step.id == focusedID)
                        .position(x: inset + width * min(1, max(0, mark.time / total)), y: geo.size.height / 2)
                }
                if scrubbing {
                    Circle()
                        .fill(Theme.surface)
                        .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 2.5))
                        .frame(width: 14, height: 14)
                        .position(x: inset + width * progress, y: geo.size.height / 2)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(scrub(inset: inset, width: width, total: total, marks: marks.map { ($0.step.id, $0.time) }))
            .onChange(of: touching) { _, now in
                if !now, scrubbing { finishScrub(target: scrubTarget) }
            }
            .animation(.easeOut(duration: 0.15), value: scrubbing)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Replay position")
            .accessibilityValue(ClockLabel.text(elapsed))
            .accessibilityAdjustableAction { direction in
                let forward = direction == .increment
                let next = Self.stepTime(from: elapsed, ticks: replay.ticks, forward: forward) ?? elapsed + (forward ? 1 : -1)
                replay.seek(to: next)
            }
        }
        .frame(height: 44)
        .animation(.easeOut(duration: 0.18), value: focusedID)
    }

    @ViewBuilder
    private func dot(_ step: Step, selected: Bool) -> some View {
        ZStack {
            if selected {
                Circle().fill(Theme.accent.opacity(0.2)).frame(width: 24, height: 24)
                Circle().fill(Theme.accent).frame(width: 16, height: 16)
            } else if dense {
                Capsule()
                    .fill(step.kind == .mark ? Theme.accent : Theme.voiceOutline)
                    .frame(width: 1.5, height: 10)
            } else if step.kind == .mark {
                Circle().fill(Theme.accent).frame(width: 10, height: 10)
            } else {
                Circle().fill(Theme.bg).frame(width: 10, height: 10)
                Circle()
                    .strokeBorder(Theme.voiceOutline, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2]))
                    .frame(width: 10, height: 10)
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel("Step \(step.number), \(step.kind == .voice ? "voice" : (step.words.isEmpty ? "ink" : "ink and voice"))")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onSelect(step.id) }
    }

    nonisolated static func nearest(_ marks: [(UUID, Double)], to time: Double) -> UUID? {
        marks.min { abs($0.1 - time) < abs($1.1 - time) }?.0
    }

    nonisolated static func stepTime(from time: Double, ticks: [Double], forward: Bool) -> Double? {
        forward ? ticks.filter { $0 > time + 0.001 }.min() : ticks.filter { $0 < time - 0.001 }.max()
    }

    nonisolated static func shouldTickHaptic(before: UUID?, after: UUID?) -> Bool {
        after != nil && after != before
    }

    #if DEBUG
    static func verify() {
        let ticks: [Double] = [0, 2, 5]
        assert(stepTime(from: 0, ticks: ticks, forward: true) == 2, "Forward from the first tick goes to the second")
        assert(stepTime(from: 2, ticks: ticks, forward: true) == 5, "Forward from a middle tick goes to the next")
        assert(stepTime(from: 5, ticks: ticks, forward: true) == nil, "Forward from the last tick has no target")
        assert(stepTime(from: 5, ticks: ticks, forward: false) == 2, "Back from the last tick goes to the previous")
        assert(stepTime(from: 0, ticks: ticks, forward: false) == nil, "Back from the first tick has no target")
        assert(stepTime(from: 3, ticks: ticks, forward: false) == 2, "Back between ticks goes to the earlier tick")
        assert(stepTime(from: 1, ticks: [], forward: true) == nil, "No ticks means no target")
        let a = UUID(), b = UUID()
        assert(shouldTickHaptic(before: nil, after: a), "Entering the first step from idle triggers a haptic")
        assert(shouldTickHaptic(before: a, after: b), "Crossing to a new step triggers a haptic")
        assert(!shouldTickHaptic(before: a, after: a), "Staying on the same step does not retrigger")
        assert(!shouldTickHaptic(before: a, after: nil), "Clearing step does not trigger a haptic")
    }
    #endif

    private func seek(_ move: () -> Void) {
        let before = replay.currentStepID
        move()
        if Self.shouldTickHaptic(before: before, after: replay.currentStepID) { Haptics.selection() }
    }

    private func finishScrub(target: UUID?) {
        scrubbing = false
        scrubTarget = nil
        if let target {
            replay.seek(toStep: target)
            Haptics.selection()
        }
        replay.scrub(began: false)
    }

    private func scrub(inset: CGFloat, width: CGFloat, total: Double, marks: [(UUID, Double)]) -> some Gesture {
        func time(_ x: CGFloat) -> Double { total * Double(min(1, max(0, (x - inset) / width))) }
        return DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard replay.available, scrubbing || abs(value.translation.width) > 6 else { return }
                let at = time(value.location.x)
                scrubTarget = Self.nearest(marks, to: at)
                if !scrubbing {
                    scrubbing = true
                    replay.scrub(began: true)
                }
                seek { replay.seek(to: at) }
            }
            .onEnded { value in
                let target = Self.nearest(marks, to: time(value.location.x))
                guard scrubbing else {
                    scrubTarget = nil
                    if let target { onSelect(target) }
                    return
                }
                finishScrub(target: target)
            }
    }
}
