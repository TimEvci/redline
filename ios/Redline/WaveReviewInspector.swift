import SwiftUI

struct WaveReviewInspector: View {
    enum Mode: Equatable {
        case editing
        case preparing
        case recording(since: Date?)
        case preview
        case done
    }

    enum Placement: Equatable {
        case side
        case panel(compact: Bool)
        case dock
    }

    struct Phrase: Equatable {
        var caption: String
        var lines: [String]
        var settled = ""
        var volatile = ""
        var placeholder: String?
        var live = false
    }

    struct Summary: Identifiable, Equatable {
        let id: UUID
        let text: String
        let mark: Bool
        let words: String
    }

    let placement: Placement
    let mode: Mode
    let agent: String?
    let origin: String?
    let local: Bool
    let sample: Bool
    let phrase: Phrase
    let move: WaveMove?
    @Binding var original: Bool
    let swap: () -> Void
    let meter: LevelMeter?
    let voiceAvailable: Bool
    let enabled: Bool
    let hasTarget: Bool
    let canUndo: Bool
    let summary: [Summary]
    let focused: UUID?
    let select: (UUID) -> Void
    let change: (UUID, String) -> Void
    let resay: (UUID) -> Void
    let remove: (UUID) -> Void
    @State private var editing: Summary?
    @State private var revision = ""
    let sending: Bool
    let sendArmed: Bool
    let record: () -> Void
    let cancel: () -> Void
    let preview: () -> Void
    let edit: () -> Void
    let send: () -> Void
    let undo: () -> Void
    let onWave: (CGRect) -> Void
    var t3: T3SendModel? = nil
    var addWords: (String) -> Void = { _ in }
    @State private var adding = false
    var sendT3: () -> Void = {}

    private var destination: T3SendModel? { local && mode == .preview ? t3 : nil }

    private var active: Bool {
        switch mode {
        case .preparing, .recording: true
        default: false
        }
    }

    private var recording: Bool {
        if case .recording = mode { return true }
        return false
    }

    private var sendTitle: String {
        if sample { return sending ? "Preparing…" : "See result" }
        if local { return sending ? "Preparing…" : "Share" }
        if sending { return "Sending\u{2026}" }
        if let agent, !agent.isEmpty { return "Send to \(agent)" }
        return "Send review"
    }

    var body: some View {
        content.alert(adding ? "Add feedback" : "Edit feedback", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), presenting: editing) { item in
            TextField("What should change?", text: $revision)
            Button("Save") {
                let words = revision.trimmingCharacters(in: .whitespacesAndNewlines)
                if adding { addWords(words) } else { change(item.id, words) }
            }
                .disabled(revision.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || revision.utf16.count > 2000)
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var content: some View {
        switch placement {
        case .side: side
        case .panel(let compact): panel(compact: compact)
        case .dock: dock
        }
    }

    private var dock: some View {
        HStack(spacing: Space.s12) {
            leftSlot
                .frame(width: 150)
            if let destination {
                T3SendBar(model: destination, style: .dock)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
            VStack(alignment: .leading, spacing: 2) {
                dockTitle
                    .font(WaveInk.font(17))
                    .foregroundStyle(WaveInk.text)
                    .truncationMode(.head)
                if !dockDetailEmpty {
                    dockDetail
                        .font(WaveInk.font(14, .medium))
                        .foregroundStyle(WaveInk.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            }
            feedbackMenu
            if mode != .preview {
                signal
                    .frame(width: 110, height: 44)
            }
            rightSlot
                .frame(width: destination == nil ? 170 : 236)
        }
        .padding(.horizontal, Space.s16)
        .frame(maxHeight: .infinity)
    }

    private var dockTitle: Text {
        if phrase.live {
            let words = phrase.settled + phrase.volatile
            return Text(words.isEmpty ? "Listening\u{2026}" : words)
        }
        return Text(move?.sentence ?? phrase.lines.last ?? phrase.placeholder ?? phrase.caption)
    }

    private var dockDetailEmpty: Bool {
        switch mode {
        case .recording(_?), .preview: false
        default: phrase.caption.isEmpty
        }
    }

    private var dockDetail: Text {
        switch mode {
        case .recording(let since?): Text("Recording \(since, style: .timer)")
        case .recording(nil): Text("Recording")
        case .preparing: Text("Starting voice notes…")
        case .preview: Text(summaryLine)
        default: Text(phrase.caption)
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                source
                Spacer()
                feedbackMenu
            }.frame(height: 44)
            Spacer(minLength: Space.s16)
            if !listsSummary { phraseView(size: 40, inline: false) }
            Spacer(minLength: Space.s16)
            if mode == .preview {
                if listsSummary {
                    WaveReviewSummary(items: summary, agent: agent, local: local, select: select)
                        .frame(maxHeight: destination == nil ? 260 : 220)
                }
                if summary.contains(where: \.mark) { comparison.padding(.top, 12) }
                if let destination { T3SendBar(model: destination, style: .side).padding(.top, Space.s16) }
            } else if active {
                signal.frame(height: 150)
            }
            Spacer(minLength: Space.s12)
            if mode == .preview {
                Button("Edit", action: edit)
                    .font(WaveInk.font(19)).frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                    .buttonStyle(ChromePressStyle()).disabled(sending || t3Busy)
                rightSlot.padding(.top, Space.s12)
            } else {
                status.frame(height: 40)
                controls.padding(.top, Space.s12)
            }
        }
        .padding(.horizontal, Space.s24)
        .padding(.vertical, Space.s16)
    }

    private func panel(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? Space.s12 : Space.s16) {
            HStack(spacing: Space.s16) {
                source.fixedSize()
                feedbackMenu
                if mode == .preview {
                    comparison
                } else {
                    signal
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
            }
            phraseView(size: compact ? 28 : 34, inline: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if compact {
                panelStatus.frame(minHeight: 32)
                controls
            } else {
                HStack(spacing: Space.s16) {
                    panelStatus
                        .frame(maxWidth: .infinity)
                        .frame(height: 58)
                    controls
                        .frame(width: 420)
                }
            }
        }
        .padding(.horizontal, compact ? Space.s20 : Space.s32)
        .padding(.top, Space.s16)
        .padding(.bottom, Space.s12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var panelStatus: some View {
        if let destination {
            T3SendBar(model: destination, style: .panel)
        } else {
            status
        }
    }

    private var t3Busy: Bool { t3?.delivery.busy ?? false }

    private var listsSummary: Bool { mode == .preview && move == nil && summary.count > 1 }

    private var comparison: some View {
        Picker("Compare image", selection: $original) {
            Text("Original").tag(true)
            Text("Marked").tag(false)
        }
        .pickerStyle(.segmented)
        .disabled(sending)
    }

    private var summaryLine: String { local ? "Ready to share" : "Review feedback" }

    @ViewBuilder
    private var feedbackMenu: some View {
        if !active && !sending {
            if summary.count > 1 && move == nil {
                WaveAnnotationMenu(items: summary, focused: focused, select: select)
            }
            if let item = summary.first(where: { $0.id == focused }), mode == .editing {
                Menu {
                    Button("Edit words", systemImage: "pencil") { editWords(item) }
                    if voiceAvailable {
                        Button(item.words.isEmpty && move == nil ? "Add voice" : "Record again", systemImage: "waveform") { resay(move?.owner ?? item.id) }
                    }
                    Button(item.mark ? "Remove mark" : "Remove note", systemImage: "trash", role: .destructive) { remove(item.id) }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Circle())
                }
                .accessibilityLabel("Feedback options")
            }
        }
    }

    private func editWords(_ item: Summary) {
        revision = move?.sentence ?? item.words
        adding = false
        editing = item
    }

    private var owner: WaveRouteMemory.Owner? {
        focused.map { .init(mark: $0, caption: phrase.caption, lines: phrase.lines) }
    }

    @ViewBuilder
    private func phraseView(size: CGFloat, inline: Bool) -> some View {
        let view = WaveReviewPhrase(phrase: phrase, size: size, inline: inline, owner: owner)
        if let move {
            WaveMovePhrase(move: move, focused: focused, inline: inline, preview: mode == .preview, select: select, owner: owner)
        } else if mode == .editing, let item = summary.first(where: { $0.id == focused }) {
            Button { editWords(item) } label: { view }
                .buttonStyle(.plain)
                .accessibilityHint("Edit words")
        } else {
            view
        }
    }

    private var source: some View {
        HStack(spacing: Space.s8) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 17, weight: .medium))
            Text(agent ?? origin ?? (local ? "On this iPad" : sample ? "Sample" : "Review"))
                .font(WaveInk.font(18))
                .lineLimit(1)
        }
        .foregroundStyle(WaveInk.text)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(agent.map { "Review for \($0)" } ?? origin ?? "Review")
    }

    private var signal: some View {
        WaveSignal(active: mode != .preparing && active, meter: active ? meter : nil)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(WaveSpace.name)) } action: { onWave($0) }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var status: some View {
        HStack(spacing: Space.s8) {
            switch mode {
            case .recording(let since):
                Circle().fill(WaveInk.accent).frame(width: 10, height: 10)
                Text("Recording")
                Spacer(minLength: Space.s8)
                if let since {
                    Text(since, style: .timer)
                        .monospacedDigit()
                        .accessibilityLabel("Elapsed")
                }
            case .preparing:
                Circle().strokeBorder(WaveInk.accent, lineWidth: 2).frame(width: 10, height: 10)
                Text("Preparing voice\u{2026}")
                Spacer(minLength: 0)
            case .preview:
                Image(systemName: "eye")
                Text(sample ? "Only you see this" : local ? "Check your copy" : "Check what you send")
                Spacer(minLength: 0)
            case .done:
                Image(systemName: "checkmark.circle")
                Text("Sent")
                Spacer(minLength: 0)
            case .editing:
                if hasTarget {
                    Image(systemName: "checkmark")
                    Text("Mark linked")
                } else {
                    Text(voiceAvailable ? "Draw on the page, then record" : "Draw on the page")
                        .foregroundStyle(WaveInk.secondary)
                }
                Spacer(minLength: Space.s8)
                if move != nil {
                    Button("Swap", action: swap)
                        .frame(minWidth: 56, minHeight: 44)
                        .accessibilityLabel("Swap targets")
                } else if canUndo {
                    Button("Undo", action: undo)
                        .buttonStyle(ChromePressStyle())
                        .foregroundStyle(WaveInk.text)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .font(WaveInk.font(17, .medium))
        .foregroundStyle(WaveInk.text)
        .lineLimit(1)
    }

    private var controls: some View {
        HStack(spacing: Space.s12) {
            leftSlot
            rightSlot
        }
    }

    @ViewBuilder
    private var leftSlot: some View {
        switch mode {
        case .done:
            EmptyView()
        case .preview:
            WaveAction("Edit", icon: "pencil", action: edit)
                .disabled(sending || t3Busy)
        case .editing, .preparing, .recording:
            if !voiceAvailable {
                if let item = summary.first(where: { $0.id == focused }) {
                    WaveAction("Edit words", icon: "pencil") { editWords(item) }
                } else {
                    WaveAction("Add words", icon: "pencil") { editWordsForNewNote() }
                }
            } else if voiceAvailable {
                WaveRecordButton(active: active, action: record)
                    .disabled(!enabled)
                    .accessibilityLabel(active ? "Stop and keep words" : "Record voice note")
                    .accessibilityHint(active ? "Finishes this voice note and keeps the words" : "Starts a voice note")
            }
        }
    }

    private func editWordsForNewNote() {
        adding = true
        revision = ""
        editing = Summary(id: UUID(), text: "", mark: false, words: "")
    }

    @ViewBuilder
    private var rightSlot: some View {
        switch mode {
        case .done:
            EmptyView()
        case .preview:
            if let destination {
                HStack(spacing: Space.s8) {
                    WaveRoundButton(symbol: "square.and.arrow.up", label: "Share", style: .quiet, action: send)
                        .disabled(!sendArmed || sending || summary.isEmpty)
                        .opacity(sendArmed ? 1 : 0.55)
                        .accessibilityHint("Opens the share sheet. Works without T3 Code.")
                    WaveAction(destination.sendTitle, icon: "paperplane", primary: true, action: sendT3)
                        .disabled(!sendArmed || sending || summary.isEmpty || !destination.ready)
                        .opacity(sendArmed && destination.ready ? 1 : 0.55)
                        .accessibilityLabel(destination.destination.map { "Send to \($0)" } ?? "Send")
                        .accessibilityHint("Sends the marked image and your words to the chosen T3 Code thread")
                }
            } else {
            WaveAction(sendTitle, icon: sample ? "checkmark" : local ? "square.and.arrow.up" : "paperplane", primary: true, action: send)
                .disabled(!sendArmed || sending || summary.isEmpty)
                .opacity(sendArmed ? 1 : 0.55)
                .accessibilityHint(sending ? "" : sample ? "Shows the result on this device" : local ? "Opens the share sheet" : "Sends the marked image, strokes and words")
            }
        case .editing, .preparing, .recording:
            if active {
                Button("Cancel", action: cancel)
                    .font(WaveInk.font(19))
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(Rectangle())
                    .buttonStyle(ChromePressStyle())
                    .accessibilityHint("Drops this take and keeps your ink")
            } else {
                WaveAction("Preview", icon: "eye", action: preview)
                    .disabled(!enabled || summary.isEmpty)
                    .opacity(summary.isEmpty ? 0.55 : 1)
            }
        }
    }
}

struct WaveReviewPhrase: View {
    let phrase: WaveReviewInspector.Phrase
    let size: CGFloat
    let inline: Bool
    let owner: WaveRouteMemory.Owner?

    var body: some View {
        VStack(alignment: .leading, spacing: inline ? Space.s4 : Space.s8) {
            if !phrase.caption.isEmpty {
                Text(phrase.caption)
                    .font(WaveInk.font(inline ? 15 : 19, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .lineLimit(1)
            }
            if phrase.live {
                live
            } else if let placeholder = phrase.placeholder, phrase.lines.isEmpty {
                Text(placeholder)
                    .font(WaveInk.font(size * 0.6, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                lines
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var live: some View {
        Group {
            if phrase.settled.isEmpty && phrase.volatile.isEmpty {
                Text("Listening\u{2026}").foregroundStyle(WaveInk.secondary)
            } else {
                Text("\(Text(phrase.settled).foregroundStyle(WaveInk.text))\(Text(phrase.volatile).foregroundStyle(WaveInk.secondary))")
            }
        }
        .font(WaveInk.font(size * 0.75))
        .lineLimit(inline ? 2 : 4)
        .truncationMode(.head)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .bottomLeading) { anchor(color: WaveInk.accent.opacity(0.6)) }
    }

    private var lines: some View {
        let shown = Array(phrase.lines.suffix(inline ? 2 : 3))
        return VStack(alignment: .leading, spacing: inline ? 0 : Space.s8) {
            ForEach(Array(shown.dropLast().enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(WaveInk.font(size))
                    .foregroundStyle(WaveInk.text)
                    .lineLimit(inline ? 1 : 3)
                    .minimumScaleFactor(0.6)
            }
            Text(shown.last ?? "")
                .font(WaveInk.font(size))
                .foregroundStyle(WaveInk.accent)
                .lineLimit(inline ? 1 : 3)
                .minimumScaleFactor(0.6)
                .padding(.bottom, 6)
                .background(alignment: .bottomLeading) { anchor(color: WaveInk.accent) }
        }
    }

    private func anchor(color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(height: 3)
            .waveAnchor(owner)
            .accessibilityHidden(true)
    }
}

struct WaveReviewSummary: View {
    let items: [WaveReviewInspector.Summary]
    let agent: String?
    let local: Bool
    let select: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if !local {
                Text("\(agent ?? "The agent") gets your marks and words.")
                    .font(WaveInk.font(15, .medium))
                    .foregroundStyle(WaveInk.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s8) {
                    ForEach(items) { item in
                        Button { select(item.id) } label: {
                            Label {
                                Text(item.text)
                                    .font(WaveInk.font(19, .medium))
                                    .foregroundStyle(WaveInk.text)
                                    .lineLimit(4)
                                    .fixedSize(horizontal: false, vertical: true)
                            } icon: {
                                Image(systemName: item.mark ? "scribble" : "waveform")
                                    .foregroundStyle(item.mark ? WaveInk.accent : WaveInk.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(ChromePressStyle())
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

private struct WaveMovePhrase: View {
    let move: WaveMove
    let focused: UUID?
    let inline: Bool
    let preview: Bool
    let select: (UUID) -> Void
    let owner: WaveRouteMemory.Owner?

    var body: some View {
        let layout = inline ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        layout {
            Text("Move")
            name(move.source)
            Text("above").padding(.top, inline ? 0 : 18)
            name(move.destination)
        }
        .font(WaveInk.font(inline ? 24 : 22, .medium))
        .foregroundStyle(WaveInk.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.56)
    }

    private func name(_ target: WaveMove.Target) -> some View {
        let linked = !preview && target.id == focused
        return Button { select(target.id) } label: {
            Text(target.name)
                .font(WaveInk.font(inline ? 29 : 43, .bold))
                .tracking(inline ? -0.8 : -1.3)
                .foregroundStyle(linked ? WaveInk.coral : WaveInk.text)
                .lineLimit(inline ? 1 : 2)
                .minimumScaleFactor(0.62)
                .padding(.bottom, 6)
                .background(alignment: .bottomLeading) {
                    if linked {
                        Rectangle().fill(WaveInk.coral).frame(height: 2.5)
                            .waveAnchor(owner)
                    }
                }
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!preview)
        .accessibilityAddTraits(linked ? .isSelected : [])
    }
}
