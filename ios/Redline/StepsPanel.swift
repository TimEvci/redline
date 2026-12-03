import SwiftUI

struct ResayControl {
    let active: UUID?
    let busy: Bool
    let start: (UUID) -> Void
}

struct StepsPanel: View {
    let steps: StepsModel
    let replay: ReplayModel
    let editable: Bool
    var compact = false
    var resay: ResayControl?
    var toast: Toast?
    let onSelect: (UUID) -> Void
    let onDelete: (UUID) -> Void
    let onPlay: () -> Void

    private var current: UUID? { replay.currentStepID ?? steps.selectedID ?? steps.steps.last?.id }

    private var focused: UUID? { replay.mode != .off ? replay.currentStepID : steps.selectedID }

    private var shown: [Step] {
        compact ? steps.steps.filter { $0.id == current } : steps.steps
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if replay.available {
                ReplayBar(replay: replay, onPlay: onPlay)
                    .padding(.horizontal, Space.s8)
            }
            Divider().overlay(Theme.separator)
            if steps.steps.isEmpty { empty } else { list }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .bottom) {
            if let toast {
                ToastView(toast: toast)
                    .id(toast.id)
                    .padding(.bottom, Space.s12)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
    }

    private var header: some View {
        HStack(spacing: Space.s8) {
            Text("Steps")
                .font(.display(.headline))
                .foregroundStyle(Theme.text)
            Text("\(steps.steps.count)")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
            Spacer()
        }
        .padding(.horizontal, Space.s16)
        .padding(.top, Space.s12)
        .padding(.bottom, Space.s4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var empty: some View {
        Text("Draw or talk. Each mark and each thing you say becomes a step.")
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
            .multilineTextAlignment(.center)
            .padding(Space.s24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(shown) { step in
                    let selected = step.id == focused
                    StepRow(
                        step: step,
                        steps: steps,
                        selected: selected,
                        editable: editable,
                        resay: editable ? resay : nil,
                        onSelect: { onSelect(step.id) },
                        onDelete: { onDelete(step.id) }
                    )
                    .id(step.id)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(selected ? Theme.surfaceSunken : Theme.surface)
                    .listRowSeparatorTint(Theme.separator)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        if editable {
                            Button(role: .destructive) { onDelete(step.id) } label: { Label("Delete", systemImage: "trash") }
                                .tint(Theme.danger)
                        }
                    }
                    .contextMenu {
                        if editable {
                            Button(role: .destructive) { onDelete(step.id) } label: { Label("Delete step", systemImage: "trash") }
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onChange(of: replay.currentStepID) { _, id in
                guard let id, replay.mode != .off else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

private struct StepRow: View {
    let step: Step
    let steps: StepsModel
    let selected: Bool
    let editable: Bool
    let resay: ResayControl?
    let onSelect: () -> Void
    let onDelete: () -> Void
    @State private var editing = false
    @FocusState private var focus: Int?

    private var words: String { step.words.joined(separator: "\n") }

    private var meta: String {
        switch step.kind {
        case .mark: "\(step.strokeSummary) \u{00B7} \(ClockLabel.text(step.time))"
        case .voice: "Voice \u{00B7} \(ClockLabel.text(step.time))"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.s12) {
            number
            VStack(alignment: .leading, spacing: Space.s4) {
                if editing { editor } else { said }
                metaLine
                if selected, editable { actions.transition(.opacity) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s12)
        .frame(minHeight: 56, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { if !editing { onSelect() } }
        .animation(.easeOut(duration: 0.2), value: selected)
        .onChange(of: selected) { _, now in if !now { editing = false } }
        .onChange(of: focus) { _, now in if now == nil { editing = false } }
        .accessibilityElement(children: .contain)
    }

    private var number: some View {
        Text("\(step.number)")
            .font(.footnote.weight(.bold))
            .monospacedDigit()
            .foregroundStyle(step.kind == .mark ? Theme.surface : Theme.text)
            .frame(minWidth: 24, minHeight: 24)
            .background {
                if step.kind == .mark {
                    Circle().fill(Theme.text)
                } else {
                    Circle().fill(Theme.surface).overlay(Circle().strokeBorder(Theme.textSecondary, lineWidth: 1.5))
                }
            }
            .accessibilityHidden(true)
    }

    private var said: some View {
        Group {
            if words.isEmpty {
                Text("No words yet").foregroundStyle(Theme.textTertiary)
            } else {
                Text(words).foregroundStyle(Theme.text)
            }
        }
        .font(.subheadline)
        .lineLimit(selected ? nil : 3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.number), \(words.isEmpty ? "no words yet" : words), \(meta)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(step.kind == .mark ? "Highlights this step on the page" : "Selects this step")
        .accessibilityAction { onSelect() }
    }

    private var editor: some View {
        let lines = step.lines.isEmpty ? [""] : step.lines
        return VStack(alignment: .leading, spacing: Space.s4) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, _ in
                TextField(
                    "",
                    text: binding(index),
                    prompt: Text("Write what you want changed").foregroundStyle(Theme.textTertiary),
                    axis: .vertical
                )
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .submitLabel(.done)
                .focused($focus, equals: index)
                .onSubmit { editing = false }
            }
        }
    }

    private var metaLine: some View {
        HStack(spacing: Space.s4) {
            if step.kind == .voice { Image(systemName: "waveform") }
            Text(meta)
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(Theme.textTertiary)
        .accessibilityHidden(true)
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if let resay {
                let active = resay.active == step.id
                actionButton(active ? "stop.fill" : "mic", label: active ? "Stop and keep the new words" : "Say this step again", active: active) {
                    resay.start(step.id)
                }
                .disabled(resay.busy && !active)
            }
            actionButton("keyboard", label: "Edit the words") {
                editing = true
                focus = 0
            }
            actionButton("trash", label: "Delete step \(step.number)", action: onDelete)
        }
        .padding(.leading, -Space.s12)
    }

    private func actionButton(_ symbol: String, label: String, active: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(active ? Theme.text : Theme.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(
            get: { index < step.lines.count ? step.lines[index] : "" },
            set: { text in
                if text.contains("\n") {
                    focus = nil
                    editing = false
                }
                let clean = text.replacingOccurrences(of: "\n", with: "")
                var next = steps.lines(for: step.id)
                if index < next.count { next[index] = clean } else { next = [clean] }
                steps.setLines(next, for: step.id)
            }
        )
    }
}

struct ReplayBar: View {
    let replay: ReplayModel
    let onPlay: () -> Void

    var body: some View {
        HStack(spacing: Space.s4) {
            Button(action: onPlay) {
                Image(systemName: replay.mode == .playing ? "pause.fill" : "play.fill")
                    .font(.body)
                    .foregroundStyle(Theme.text)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(replay.mode == .playing ? "Pause replay" : "Play replay")
            Slider(
                value: Binding(get: { replay.playhead }, set: { replay.seek(to: $0) }),
                in: 0...max(replay.total, 0.01),
                onEditingChanged: { replay.scrub(began: $0) }
            )
            .tint(Theme.text)
            .background { ticks }
            .accessibilityLabel("Replay position")
            .accessibilityValue(ClockLabel.text(replay.playhead))
            Text(ClockLabel.text(replay.playhead))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(minWidth: 36, alignment: .trailing)
            if replay.mode != .off {
                Button { replay.stop() } label: {
                    Image(systemName: "xmark")
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close replay")
                .transition(.opacity)
            } else {
                Color.clear.frame(width: Space.s4, height: 44)
            }
        }
        .frame(height: 44)
        .animation(.easeOut(duration: 0.2), value: replay.mode == .off)
    }

    private var ticks: some View {
        GeometryReader { geo in
            let inset: CGFloat = 14
            let track = max(0, geo.size.width - inset * 2)
            let total = max(replay.total, 0.01)
            ForEach(Array(replay.ticks.enumerated()), id: \.offset) { _, time in
                Capsule()
                    .fill(Theme.separator)
                    .frame(width: 2, height: 6)
                    .position(x: inset + track * min(1, max(0, time / total)), y: geo.size.height / 2 + 7)
            }
        }
        .accessibilityHidden(true)
    }
}
