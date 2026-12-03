import SwiftUI

struct ResayControl {
    let active: UUID?
    let busy: Bool
    let start: (UUID) -> Void
}

struct TimelineBlock: Identifiable {
    enum Lane { case ink, voice }

    let id: String
    let stepID: UUID
    let number: Int
    let lane: Lane
    let start: Double
    let end: Double
    let text: String

    static func build(steps: [Step], timeline: ReplayTimeline?) -> [TimelineBlock] {
        guard let timeline else { return [] }
        var blocks: [TimelineBlock] = []
        for step in steps {
            if step.kind == .mark {
                blocks.append(TimelineBlock(
                    id: "\(step.id)-ink",
                    stepID: step.id,
                    number: step.number,
                    lane: .ink,
                    start: timeline.replayTime(of: step.start),
                    end: timeline.replayTime(of: step.end),
                    text: ""
                ))
            }
            for (i, segment) in step.spoken.enumerated() {
                let text = step.edited ? (i == 0 ? step.words.joined(separator: " ") : "") : segment.text
                blocks.append(TimelineBlock(
                    id: "\(step.id)-voice-\(i)",
                    stepID: step.id,
                    number: step.number,
                    lane: .voice,
                    start: timeline.replayTime(of: segment.start),
                    end: timeline.replayTime(of: segment.end),
                    text: text
                ))
            }
        }
        return blocks
    }
}

struct TimelineView: View {
    static let collapsedHeight: CGFloat = 44

    let steps: StepsModel
    let replay: ReplayModel
    let editable: Bool
    let collapsed: Bool
    let height: CGFloat
    var resay: ResayControl?
    var toast: Toast?
    let onSelect: (UUID) -> Void
    let onDelete: (UUID) -> Void
    let onPlay: () -> Void
    let onExpand: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.separator).frame(height: Line.hairline)
            ZStack(alignment: .top) {
                if collapsed {
                    CollapsedTimeline(replay: replay, onPlay: onPlay, onExpand: onExpand)
                        .transition(.opacity)
                } else {
                    expanded.transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: collapsed)
            .frame(height: (collapsed ? Self.collapsedHeight : height) - Line.hairline, alignment: .top)
            .clipped()
        }
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: collapsed)
        .overlay(alignment: .top) {
            if let toast {
                ToastView(toast: toast)
                    .id(toast.id)
                    .padding(.bottom, Space.s12)
                    .alignmentGuide(.top) { $0[.bottom] }
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: toast)
    }

    private var expanded: some View {
        VStack(spacing: 0) {
            TimelineHeader(steps: steps, replay: replay, editable: editable, resay: resay, onDelete: onDelete, onPlay: onPlay)
            TimelineLanes(steps: steps, replay: replay, onSelect: onSelect)
        }
    }
}

private struct PlayButton: View {
    let replay: ReplayModel
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image.icon(replay.mode == .playing ? "pause.fill" : "play.fill")
                .contentTransition(.symbolEffect(.replace))
                .font(size > 30 ? .footnote : .caption2)
                .foregroundStyle(Theme.surface)
                .frame(width: size, height: size)
                .background(Theme.text, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!replay.available)
        .opacity(replay.available ? 1 : 0.4)
        .accessibilityLabel(replay.mode == .playing ? "Pause replay" : "Play replay")
    }
}

private struct TimelineHeader: View {
    let steps: StepsModel
    let replay: ReplayModel
    let editable: Bool
    let resay: ResayControl?
    let onDelete: (UUID) -> Void
    let onPlay: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var focused: Step? {
        let id = replay.mode != .off ? replay.currentStepID : steps.selectedID
        return steps.steps.first { $0.id == id }
    }

    private var elapsed: Double { replay.mode == .off ? replay.total : replay.playhead }

    var body: some View {
        HStack(spacing: Space.s8) {
            PlayButton(replay: replay, size: 32, action: onPlay)
                .padding(.leading, -Space.s4)
            label
                .frame(maxWidth: .infinity, alignment: .leading)
            if editable, replay.mode == .off, let id = steps.selectedID {
                actions(for: id).transition(.opacity)
            }
            if replay.mode != .off {
                Button { replay.stop() } label: {
                    Image.icon("xmark")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close replay")
                .transition(.opacity)
            }
            Text(ClockLabel.text(elapsed))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
                .accessibilityLabel("Time \(ClockLabel.text(elapsed))")
        }
        .padding(.horizontal, Space.s16)
        .padding(.top, Space.s4)
        .frame(height: 48)
        .animation(.easeOut(duration: 0.2), value: steps.selectedID)
        .animation(.easeOut(duration: 0.2), value: replay.mode == .off)
    }

    @ViewBuilder
    private var label: some View {
        if let step = focused {
            let words = step.words.joined(separator: " ")
            let detail = words.isEmpty ? (step.kind == .mark ? step.strokeSummary : "Voice") : "\u{201C}\(words)\u{201D}"
            Text("\(Text("Step \(step.number)").fontWeight(.semibold).foregroundStyle(Theme.text)) \u{00B7} \(detail)")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        } else if !steps.steps.isEmpty {
            Text(steps.steps.count == 1 ? "1 step" : "\(steps.steps.count) steps")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
        } else {
            Color.clear.frame(height: 1)
        }
    }

    private func actions(for id: UUID) -> some View {
        HStack(spacing: 0) {
            if let resay {
                let active = resay.active == id
                action(active ? "Stop" : "Say again", symbol: active ? "stop.fill" : "mic", label: active ? "Stop and keep the new words" : "Say this step again") {
                    resay.start(id)
                }
                .disabled(resay.busy && !active)
            }
            action("Delete", symbol: "trash", label: "Delete step") { onDelete(id) }
        }
    }

    private func action(_ title: String, symbol: String, label: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Group {
                if sizeClass == .compact {
                    Image.icon(symbol).frame(width: 44)
                } else {
                    Label { Text(title) } icon: { Image.icon(symbol) }.padding(.horizontal, Space.s8)
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct TimelineLanes: View {
    let steps: StepsModel
    let replay: ReplayModel
    let onSelect: (UUID) -> Void

    private static let labelWidth: CGFloat = 48
    private static let rulerHeight: CGFloat = 16
    private static let gap: CGFloat = 4
    private static let minBlock: CGFloat = 28
    private static let trailing: CGFloat = 24

    @State private var position = ScrollPosition(edge: .leading)
    @State private var offset: CGFloat = 0
    @State private var scrubbing = false

    private var blocks: [TimelineBlock] { TimelineBlock.build(steps: steps.steps, timeline: steps.timeline) }

    var body: some View {
        GeometryReader { geo in
            let lane = max(28, min(44, (geo.size.height - Self.rulerHeight - Self.gap * 2 - Space.s8) / 2))
            let viewport = max(1, geo.size.width - Self.labelWidth - Space.s16)
            let total = replay.total
            let scale = total > 0 ? max(24, (viewport - Self.trailing - Self.minBlock) / total) : 24
            let blocks = blocks
            let farthest = blocks.map { $0.start * scale + max(Self.minBlock, ($0.end - $0.start) * scale) }.max() ?? 0
            let width = max(viewport, max(total * scale, farthest) + Self.trailing)
            HStack(alignment: .top, spacing: 0) {
                names(lane: lane)
                ScrollView(.horizontal) {
                    content(blocks: blocks, lane: lane, scale: scale, width: width, total: total)
                }
                .scrollIndicators(.hidden)
                .scrollPosition($position)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.x } action: { _, new in offset = new }
                .onChange(of: replay.playhead) { _, time in
                    guard replay.mode == .playing else { return }
                    follow(x: time * scale, viewport: viewport)
                }
                .onChange(of: steps.steps.count) { old, new in
                    if new > old, replay.mode == .off, width > viewport + 1 { withAnimation(.easeOut(duration: 0.2)) { position.scrollTo(edge: .trailing) } }
                }
                .padding(.trailing, Space.s16)
            }
        }
        .padding(.bottom, Space.s8)
    }

    private func names(lane: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: Self.rulerHeight + Self.gap)
            name("Ink").frame(height: lane)
            Color.clear.frame(height: Self.gap)
            name("Voice").frame(height: lane)
        }
        .frame(width: Self.labelWidth, alignment: .leading)
        .padding(.leading, Space.s16)
        .accessibilityHidden(true)
    }

    private func name(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold).smallCaps())
            .textCase(.lowercase)
            .tracking(0.6)
            .foregroundStyle(Theme.textTertiary)
            .frame(maxHeight: .infinity, alignment: .center)
    }

    private func content(blocks: [TimelineBlock], lane: CGFloat, scale: CGFloat, width: CGFloat, total: Double) -> some View {
        let inkY = Self.rulerHeight + Self.gap
        let voiceY = inkY + lane + Self.gap
        let height = voiceY + lane
        let selected = steps.selectedID
        let current = replay.mode != .off ? replay.currentStepID : nil
        let head = (replay.mode == .off ? total : replay.playhead) * scale
        return ZStack(alignment: .topLeading) {
            scrubSurface(scale: scale, total: total)
            if !blocks.isEmpty { ruler(scale: scale, total: total, width: width, head: replay.mode == .off ? nil : head) }
            ForEach([inkY, voiceY], id: \.self) { y in
                RoundedRectangle.smooth(Radius.field)
                    .fill(Theme.surfaceSunken)
                    .frame(width: width, height: lane)
                    .offset(y: y)
                    .allowsHitTesting(false)
            }
            if blocks.isEmpty {
                Text("Draw or talk. Your steps appear here.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: width, height: lane)
                    .offset(y: inkY)
                    .allowsHitTesting(false)
            }
            ForEach(blocks) { block in
                BlockView(
                    block: block,
                    height: lane - 8,
                    width: max(Self.minBlock, (block.end - block.start) * scale),
                    compact: (block.end - block.start) * scale < 64,
                    selected: block.stepID == selected || block.stepID == current,
                    dimmed: selected != nil && block.stepID != selected
                ) { onSelect(block.stepID) }
                    .offset(x: block.start * scale, y: (block.lane == .ink ? inkY : voiceY) + 4)
            }
            if replay.available, replay.mode != .off {
                Playhead(height: height + Space.s4)
                    .offset(x: head - 4)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.2), value: selected)
        .accessibilityElement(children: .contain)
    }

    private func scrubSurface(scale: CGFloat, total: Double) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard replay.available else { return }
                        if !scrubbing {
                            scrubbing = true
                            replay.scrub(began: true)
                        }
                        replay.seek(to: Double(value.location.x / scale))
                    }
                    .onEnded { _ in
                        guard scrubbing else { return }
                        scrubbing = false
                        replay.scrub(began: false)
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Replay position")
            .accessibilityValue(ClockLabel.text(replay.mode == .off ? total : replay.playhead))
            .accessibilityAdjustableAction { direction in
                let now = replay.mode == .off ? 0 : replay.playhead
                replay.seek(to: now + (direction == .increment ? 1 : -1))
            }
    }

    private func ruler(scale: CGFloat, total: Double, width: CGFloat, head: CGFloat?) -> some View {
        let step = [1.0, 2, 5, 10, 15, 30, 60, 120, 300, 600].first { $0 * scale >= 56 } ?? 600
        let count = Int((Double(width) / scale) / step)
        return ForEach(0...max(0, count), id: \.self) { i in
            let time = Double(i) * step
            let centre = i == 0 ? 12 : time * scale
            if head.map({ abs($0 - centre) >= 28 }) ?? true {
                VStack(spacing: 0) {
                    Text(ClockLabel.text(time))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize()
                        .frame(height: Self.rulerHeight - 4)
                    Rectangle().fill(Theme.separator).frame(width: Line.hairline, height: 4)
                }
                .frame(width: 48, height: Self.rulerHeight, alignment: i == 0 ? .topLeading : .top)
                .offset(x: i == 0 ? 0 : time * scale - 24)
                .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(true)
    }

    private func follow(x: CGFloat, viewport: CGFloat) {
        guard x < offset + Space.s24 || x > offset + viewport - Space.s48 else { return }
        position.scrollTo(x: max(0, x - viewport * 0.3))
    }
}

private struct BlockView: View {
    let block: TimelineBlock
    let height: CGFloat
    let width: CGFloat
    let compact: Bool
    let selected: Bool
    let dimmed: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s4) {
                Text("\(block.number)").fontWeight(.semibold).monospacedDigit()
                if block.lane == .voice, !compact, !block.text.isEmpty {
                    Text(block.text)
                }
            }
            .font(.caption)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .padding(.horizontal, compact ? 0 : Space.s8)
            .frame(width: width, height: height, alignment: compact ? .center : .leading)
            .background(block.lane == .ink ? Theme.inkTint : Theme.voiceTint, in: RoundedRectangle.smooth(Radius.block))
            .overlay {
                if selected { RoundedRectangle.smooth(Radius.block).strokeBorder(Theme.text, lineWidth: 1.5) }
            }
            .clipShape(RoundedRectangle.smooth(Radius.block))
            .contentShape(RoundedRectangle.smooth(Radius.block))
        }
        .buttonStyle(.plain)
        .opacity(dimmed ? 0.45 : 1)
        .accessibilityLabel(accessibility)
        .accessibilityHint("Selects this step")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var accessibility: String {
        switch block.lane {
        case .ink: "Step \(block.number), ink"
        case .voice: block.text.isEmpty ? "Step \(block.number), voice" : "Step \(block.number), voice, \(block.text)"
        }
    }
}

private struct Playhead: View {
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Theme.accent).frame(width: 1.5, height: height)
            Circle().fill(Theme.accent).frame(width: 8, height: 8)
        }
        .frame(width: 8, height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct CollapsedTimeline: View {
    let replay: ReplayModel
    let onPlay: () -> Void
    let onExpand: () -> Void

    private var elapsed: Double { replay.mode == .off ? replay.total : replay.playhead }

    var body: some View {
        HStack(spacing: Space.s8) {
            PlayButton(replay: replay, size: 28, action: onPlay)
            track
            Text(ClockLabel.text(elapsed))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.leading, Space.s8)
        .padding(.trailing, Space.s16)
        .frame(height: TimelineView.collapsedHeight - Line.hairline)
        .contentShape(Rectangle())
        .onTapGesture(perform: onExpand)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Show timeline", onExpand)
    }

    private var track: some View {
        GeometryReader { geo in
            let total = max(replay.total, 0.01)
            let x = { (t: Double) in geo.size.width * min(1, max(0, t / total)) }
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceSunken).frame(height: 6)
                ForEach(Array(replay.ticks.enumerated()), id: \.offset) { _, time in
                    Capsule()
                        .fill(Theme.textTertiary)
                        .frame(width: 2, height: 10)
                        .offset(x: x(time) - 1)
                }
                Capsule().fill(Theme.accent).frame(width: 2, height: 18).offset(x: x(elapsed) - 1)
            }
            .frame(height: geo.size.height)
        }
        .accessibilityElement()
        .accessibilityLabel("Show timeline")
        .accessibilityAddTraits(.isButton)
    }
}
