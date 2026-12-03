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

    private var isEmpty: Bool { steps.steps.isEmpty && steps.general.isEmpty }

    private var current: UUID? { replay.currentStepID ?? steps.selectedID ?? steps.steps.last?.id }

    private var shown: [Step] {
        compact ? steps.steps.filter { $0.id == current } : steps.steps
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if replay.available {
                ReplayBar(replay: replay)
                    .padding(.horizontal, Space.s8)
                    .padding(.bottom, Space.s4)
            }
            Divider().overlay(Theme.separator)
            if isEmpty { empty } else { list }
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
        .padding(.bottom, Space.s8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var empty: some View {
        Text("Draw or talk. Steps appear here as you go.")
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
                    StepRow(
                        step: step,
                        steps: steps,
                        editable: editable,
                        resay: editable ? resay : nil,
                        onSelect: { onSelect(step.id) }
                    )
                    .id(step.id)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(step.id == (replay.currentStepID ?? steps.selectedID) ? Theme.surfaceSunken : Theme.surface)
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
                if !compact, !steps.general.isEmpty {
                    Section {
                        ForEach(steps.general) { note in
                            GeneralRow(note: note, steps: steps, editable: editable)
                                .listRowInsets(EdgeInsets())
                                .listRowBackground(Theme.surface)
                                .listRowSeparatorTint(Theme.separator)
                        }
                    } header: {
                        Text("General notes")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .textCase(nil)
                            .padding(.horizontal, Space.s16)
                    }
                    .listSectionSeparator(.hidden)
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
    let editable: Bool
    let resay: ResayControl?
    let onSelect: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var lines: [String] { step.lines.isEmpty ? [""] : step.lines }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            HStack(spacing: Space.s8) {
                Button(action: onSelect) {
                    HStack(spacing: Space.s12) {
                        Text("\(step.number)")
                            .font(.footnote.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.onAccent)
                            .frame(minWidth: 24, minHeight: 24)
                            .background(Theme.accent, in: Circle())
                        Text(step.summary)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: Space.s8)
                        Text(ClockLabel.text(step.time))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(Theme.textTertiary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Step \(step.number), \(step.summary), at \(ClockLabel.text(step.time))")
                .accessibilityHint("Highlights this step on the page")
                if let resay { micButton(resay) }
            }
            VStack(alignment: .leading, spacing: Space.s4) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if editable {
                        TextField(
                            "",
                            text: binding(index),
                            prompt: Text("Say it or write it").foregroundStyle(Theme.textTertiary),
                            axis: .vertical
                        )
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .submitLabel(.done)
                        .frame(minHeight: 28, alignment: .topLeading)
                    } else if !line.isEmpty {
                        Text(line)
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.leading, 36)
        }
        .padding(.horizontal, Space.s16)
        .padding(.bottom, Space.s8)
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(
            get: { index < step.lines.count ? step.lines[index] : "" },
            set: { text in
                var next = steps.lines(for: step.id)
                if index < next.count { next[index] = text } else { next = [text] }
                steps.setLines(next, for: step.id)
            }
        )
    }

    private func micButton(_ control: ResayControl) -> some View {
        let active = control.active == step.id
        return Button { control.start(step.id) } label: {
            Image(systemName: active ? "mic.fill" : "mic")
                .font(.body)
                .foregroundStyle(active ? Theme.accent : Theme.textSecondary)
                .symbolEffect(.pulse, isActive: active && !reduceMotion)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(control.busy && !active)
        .accessibilityLabel(active ? "Stop and keep the new words" : "Say this step again")
    }
}

private struct GeneralRow: View {
    let note: GeneralNote
    let steps: StepsModel
    let editable: Bool

    var body: some View {
        Group {
            if editable {
                TextField(
                    "",
                    text: Binding(get: { note.text }, set: { steps.setGeneral($0, for: note) }),
                    prompt: Text("Say it or write it").foregroundStyle(Theme.textTertiary),
                    axis: .vertical
                )
                .submitLabel(.done)
            } else {
                Text(note.text).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.textSecondary)
        .padding(.horizontal, Space.s16)
        .padding(.vertical, Space.s12)
    }
}

struct ReplayBar: View {
    let replay: ReplayModel

    var body: some View {
        HStack(spacing: Space.s4) {
            Button { replay.toggle() } label: {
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
            .accessibilityLabel("Replay position")
            .accessibilityValue(ClockLabel.text(replay.playhead))
            Text(ClockLabel.text(replay.playhead))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .frame(minWidth: 36, alignment: .trailing)
                .padding(.trailing, Space.s8)
        }
    }
}
