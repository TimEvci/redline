import UIKit
import SwiftUI

struct PadMetrics: Equatable {
    let size: CGSize
    let safe: EdgeInsets

    var landscape: Bool { size.width > size.height }
    var phone: Bool { size.width < 500 }
    var marginX: CGFloat { (phone ? 16 : (landscape ? 44 : 28)) + safe.leading }
    var railX: CGFloat { marginX + (phone ? 0 : 1) }
    var railDiameter: CGFloat { landscape ? 30 : 26 }
    var contentLeft: CGFloat { (phone ? 36 : (landscape ? 92 : 52)) + safe.leading }
    var contentRight: CGFloat { (landscape ? 81 : 16) + safe.trailing }
    var pageInset: UIEdgeInsets {
        UIEdgeInsets(
            top: (landscape ? 64 : 60) + safe.top,
            left: contentLeft,
            bottom: 80 + safe.bottom,
            right: contentRight
        )
    }
    var railTop: CGFloat { pageInset.top + 15 }
    var railBottom: CGFloat { size.height - pageInset.bottom - 15 }
    var timelineRight: CGFloat { (landscape ? 81 : 72) + safe.trailing }
    var cardWidth: CGFloat { 330 }
    var clipLeft: CGFloat { railX + railDiameter / 2 + 4 }
    var clipTop: CGFloat { pageInset.top - 6 }
    var clipBottom: CGFloat { 66 + safe.bottom }
    var chromeRight: CGFloat { (landscape ? 22 : 16) + safe.trailing }

    #if DEBUG
    static func verify() {
        let phone = PadMetrics(size: CGSize(width: 375, height: 812), safe: EdgeInsets(top: 47, leading: 0, bottom: 34, trailing: 0))
        assert(phone.phone && phone.marginX == 16 && phone.contentLeft >= phone.clipLeft, "Compact layout uses a 16 pt margin and stays clear of the rail")
        let notch = PadMetrics(size: CGSize(width: 844, height: 390), safe: EdgeInsets(top: 0, leading: 59, bottom: 21, trailing: 59))
        assert(notch.marginX == 44 + 59 && notch.railX > 59 && notch.clipLeft == notch.railX + notch.railDiameter / 2 + 4, "Landscape notch keeps margin and rail clear of leading safe area")
        assert(notch.contentLeft > notch.clipLeft, "Page content starts right of the clip edge")
    }
    #endif
}

struct RailStep: Equatable {
    let id: UUID
    let number: Int
    let markY: CGFloat?
}

struct RailEntry: Equatable, Identifiable {
    let ids: [UUID]
    let first: Int
    let last: Int
    let y: CGFloat

    var id: UUID { ids[0] }
    var isCluster: Bool { ids.count > 1 }
    var label: String { isCluster ? "\(first)\u{2013}\(last)" : "\(first)" }
}

struct RailPlan: Equatable {
    let entries: [RailEntry]
    let positions: [UUID: CGFloat]

    static let empty = RailPlan(entries: [], positions: [:])
}

enum RailLayout {
    static let pitch: CGFloat = 38

    static func plan(steps: [RailStep], top: CGFloat, bottom: CGFloat) -> RailPlan {
        let ordered = steps.sorted { $0.number < $1.number }
        guard !ordered.isEmpty, bottom >= top else { return .empty }
        let anyMark = ordered.contains { $0.markY != nil }
        var targets: [UUID: CGFloat] = [:]
        var index = 0
        var previous: CGFloat?
        while index < ordered.count {
            if let y = ordered[index].markY {
                targets[ordered[index].id] = y
                previous = y
                index += 1
                continue
            }
            var end = index
            while end < ordered.count, ordered[end].markY == nil { end += 1 }
            let run = ordered[index..<end]
            let next = end < ordered.count ? ordered[end].markY : nil
            let from = previous ?? top
            let to = next ?? bottom
            for (offset, step) in run.enumerated() {
                targets[step.id] = anyMark ? from + (to - from) * CGFloat(offset + 1) / CGFloat(run.count + 1) : top + CGFloat(offset) * pitch
            }
            index = end
        }
        let slack = pitch / 2
        let visible = ordered
            .compactMap { step in targets[step.id].map { (step: step, y: $0) } }
            .filter { $0.y >= top - slack && ($0.y <= bottom + slack || !anyMark) }
            .map { (step: $0.step, y: min(max($0.y, top), bottom)) }
            .sorted { ($0.y, $0.step.number) < ($1.y, $1.step.number) }
        guard !visible.isEmpty else { return .empty }

        var groups: [[(step: RailStep, y: CGFloat)]] = []
        for item in visible {
            if let head = groups.last?.first, item.y - head.y < pitch {
                groups[groups.count - 1].append(item)
            } else {
                groups.append([item])
            }
        }
        func centre(_ group: [(step: RailStep, y: CGFloat)]) -> CGFloat {
            ((group.first?.y ?? top) + (group.last?.y ?? top)) / 2
        }
        var ys = groups.map(centre)
        while true {
            for i in ys.indices.dropFirst() { ys[i] = max(ys[i], ys[i - 1] + pitch) }
            if let last = ys.indices.last { ys[last] = min(ys[last], bottom) }
            for i in ys.indices.dropLast().reversed() { ys[i] = min(ys[i], ys[i + 1] - pitch) }
            guard groups.count > 1, let firstY = ys.first, firstY < top - 0.01 else { break }
            var closest = 0
            for i in 0..<(groups.count - 1) where centre(groups[i + 1]) - centre(groups[i]) < centre(groups[closest + 1]) - centre(groups[closest]) {
                closest = i
            }
            groups[closest] += groups.remove(at: closest + 1)
            ys = groups.map(centre)
        }
        ys = ys.map { min(max($0, top), bottom) }

        var entries: [RailEntry] = []
        var positions: [UUID: CGFloat] = [:]
        for (group, y) in zip(groups, ys) {
            let members = group.map(\.step).sorted { $0.number < $1.number }
            entries.append(RailEntry(ids: members.map(\.id), first: members[0].number, last: members[members.count - 1].number, y: y))
            for member in members { positions[member.id] = y }
        }
        return RailPlan(entries: entries, positions: positions)
    }

    #if DEBUG
    static func verify() {
        func mark(_ n: Int, _ y: CGFloat) -> RailStep { RailStep(id: UUID(), number: n, markY: y) }
        func spaced(_ plan: RailPlan) -> Bool {
            zip(plan.entries, plan.entries.dropFirst()).allSatisfy { $1.y - $0.y >= pitch - 0.01 }
        }
        let apart = [mark(1, 300), mark(2, 340)]
        let a = plan(steps: apart, top: 79, bottom: 650)
        assert(a.entries.count == 2 && abs(a.entries[1].y - a.entries[0].y - 40) < 0.01, "Marks 40 pt apart stay single")
        let close = [mark(1, 300), mark(2, 310)]
        let c = plan(steps: close, top: 79, bottom: 650)
        assert(c.entries.count == 1 && c.entries[0].label == "1\u{2013}2", "Marks 10 pt apart form one cluster")
        let first = mark(1, 200)
        let voice = RailStep(id: UUID(), number: 2, markY: nil)
        let last = mark(3, 400)
        let b = plan(steps: [first, voice, last], top: 79, bottom: 650)
        assert(abs((b.positions[voice.id] ?? 0) - 300) < 0.01, "A voice step sits between its marks")
        let off = plan(steps: [mark(1, -400), mark(2, 300), mark(3, 1400)], top: 79, bottom: 650)
        assert(off.entries.count == 1 && off.entries[0].first == 2, "Marks off screen do not render")
        let hundred = (1...100).map { mark($0, 100 + CGFloat(($0 - 1) / 10) * 60 + CGFloat(($0 - 1) % 10) * 3) }
        let h = plan(steps: hundred, top: 79, bottom: 1050)
        assert(h.entries.count == 10 && h.entries.allSatisfy { $0.ids.count == 10 }, "100 marks in 10 rows form 10 clusters")
        assert(h.entries[1].label == "11\u{2013}20" && spaced(h), "Clusters keep the 38 pt pitch")
        assert(h.positions.count == 100, "Every visible step has a position")
        let crowd = (1...100).map { mark($0, 79 + CGFloat($0) * 5.7) }
        let k = plan(steps: crowd, top: 79, bottom: 650)
        assert(spaced(k) && k.entries.allSatisfy { $0.y >= 79 - 0.01 && $0.y <= 650 + 0.01 }, "100 crowded marks stay spaced and in bounds")
        let voices = (1...100).map { RailStep(id: UUID(), number: $0, markY: nil) }
        let v = plan(steps: voices, top: 79, bottom: 650)
        assert(spaced(v) && v.positions.count == 100 && v.entries.last?.last == 100, "100 voice steps fit the rail")
        let big = (1...300).map { mark($0, 79 + CGFloat(($0 * 37) % 971)) }
        _ = Perf.measure("rail verify", count: big.count) { plan(steps: big, top: 79, bottom: 1050) }
    }
    #endif
}

struct MarginLines: View {
    let x: CGFloat
    let double: Bool
    var top: CGFloat = 0

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Theme.accent).frame(width: 2).offset(x: x)
            if double { Rectangle().fill(Theme.accent.opacity(0.35)).frame(width: 1).offset(x: x + 4) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, top)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MarginRail: View {
    let steps: [Step]
    let plan: RailPlan
    let metrics: PadMetrics
    let selectedID: UUID?
    let recording: Bool
    let speakingID: UUID?
    let onSelect: (UUID) -> Void
    let onCluster: (RailEntry) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var heard: Set<UUID> = []
    @State private var waiting: Set<UUID> = []
    @State private var ready = false
    @State private var pops = 0

    private var diameter: CGFloat { metrics.railDiameter }

    private var numberSize: CGFloat { metrics.landscape ? 20 : 18 }

    private var kinds: [UUID: Step.Kind] {
        Dictionary(uniqueKeysWithValues: steps.map { ($0.id, $0.kind) })
    }

    private var voiced: Set<UUID> {
        Set(steps.lazy.filter { $0.kind == .mark && !$0.words.isEmpty }.map(\.id))
    }

    var body: some View {
        let kinds = kinds
        let voiced = voiced
        ZStack(alignment: .topLeading) {
            ForEach(plan.entries) { entry in
                badge(entry, kinds: kinds, voiced: voiced)
                    .position(x: metrics.railX, y: entry.y)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.2), value: plan.entries.map(\.ids))
        .animation(.easeOut(duration: 0.18), value: selectedID)
        .sensoryFeedback(.alignment, trigger: pops)
        .onAppear {
            heard = voiced
            ready = true
        }
        .onChange(of: [voiced, shown(voiced)]) { _, value in
            let (voiced, shown) = (value[0], value[1])
            if shown.contains(where: fresh) { pops += 1 }
            waiting = waiting.union(recording ? voiced.subtracting(heard) : []).subtracting(shown).intersection(voiced)
            heard = voiced
        }
    }

    private func shown(_ voiced: Set<UUID>) -> Set<UUID> {
        Set(plan.entries.lazy.filter { !$0.isCluster }.map(\.id)).intersection(voiced)
    }

    private func fresh(_ id: UUID) -> Bool {
        ready && recording && (!heard.contains(id) || waiting.contains(id))
    }

    private func label(isMark: Bool, small: Bool) -> Color {
        isMark ? (small ? Theme.accentInk : Theme.accent) : Theme.voiceInk
    }

    private func badge(_ entry: RailEntry, kinds: [UUID: Step.Kind], voiced: Set<UUID>) -> some View {
        let selected = selectedID.map(entry.ids.contains) ?? false
        let isMark = entry.ids.contains { kinds[$0] == .mark }
        let hasVoice = !entry.isCluster && voiced.contains(entry.id)
        let shape = Capsule()
        return Button {
            if entry.isCluster { onCluster(entry) } else { onSelect(entry.id) }
        } label: {
            Text(entry.label)
                .padFont(.stepNumber, points: entry.isCluster ? (metrics.landscape ? 14 : 12) : (entry.label.count > 2 ? numberSize - 4 : numberSize))
                .fixedSize()
                .offset(y: -1)
                .foregroundStyle(selected ? Theme.onAccent : label(isMark: isMark, small: entry.isCluster || entry.label.count > 2))
                .padding(.horizontal, entry.isCluster ? (metrics.landscape ? 7 : 5) : 2)
                .frame(minWidth: diameter, minHeight: diameter)
                .overlay {
                    if hasVoice {
                        VoiceNotch(
                            diameter: diameter,
                            selected: selected,
                            pulsing: speakingID == entry.id,
                            animateIn: fresh(entry.id)
                        )
                    }
                }
                .background {
                    if selected {
                        shape.fill(Theme.accent.opacity(0.15)).padding(-5)
                        shape.fill(Theme.accentFill)
                    } else {
                        shape.fill(Theme.bg)
                        shape.strokeBorder(
                            isMark ? Theme.accent : Theme.voiceOutline,
                            style: StrokeStyle(lineWidth: 2, dash: isMark ? [] : [4, 3])
                        )
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel(entry.isCluster ? "Steps \(entry.first) to \(entry.last)" : (hasVoice ? "Step \(entry.first), ink with voice note" : "Step \(entry.first)"))
        .accessibilityHint(entry.isCluster ? "Zooms in to spread these steps out" : (isMark ? "Shows this mark" : "Shows this spoken note"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct StepCard: View {
    static let minWidth: CGFloat = 220
    static let actionHeight: CGFloat = 44

    let step: Step
    let time: Double
    let editable: Bool
    let width: CGFloat
    let maxHeight: CGFloat
    let resay: ResayControl?
    let onDelete: () -> Void
    let onHeader: (CGFloat) -> Void

    @State private var headerHeight: CGFloat = 24

    static func anchor(header: CGFloat) -> CGFloat { Space.s12 + header / 2 }

    private var headline: String {
        let words = step.words.joined(separator: " ")
        if !words.isEmpty { return "\u{201C}\(words)\u{201D}" }
        return step.kind == .mark ? step.strokeSummary : "Voice"
    }

    private var chrome: CGFloat {
        Space.s12 + headerHeight + Space.s8 + (editable ? Space.s4 + Self.actionHeight : Space.s12 + Space.s12)
    }

    var body: some View {
        let cap = Swift.max(60, maxHeight - chrome)
        HugWidth(min: Self.minWidth, max: width, maxHeight: maxHeight) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s16) {
                    Text("Step \(step.number)")
                        .padFont(.stepLabel)
                        .foregroundStyle(step.kind == .mark ? Theme.accent : Theme.voiceInk)
                    Spacer(minLength: 0)
                    Text(ClockLabel.text(time))
                        .padFont(.meta)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    headerHeight = height
                    onHeader(height)
                }
                .padding(.top, Space.s12)
                if !headline.isEmpty {
                    ViewThatFits(in: .vertical) {
                        wordsText.fixedSize(horizontal: false, vertical: true)
                        ScrollView { wordsText.frame(maxWidth: .infinity, alignment: .leading) }
                            .scrollIndicators(.automatic)
                            .frame(height: cap)
                    }
                    .frame(maxHeight: cap)
                    .padding(.top, Space.s8)
                }
                if editable {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        if let resay {
                            let voice = resay.voice(for: step.id, hasWords: !step.words.isEmpty)
                            let stop = voice == .stop
                            action(stop ? "stop.fill" : "mic", color: stop ? Theme.accent : Theme.textSecondary) { resay.start(step.id) }
                                .disabled(voice == .waiting)
                                .opacity(voice == .waiting ? 0.4 : 1)
                                .accessibilityLabel(Self.voiceLabel(voice, resaying: resay.active == step.id))
                        }
                        action("trash", color: Theme.textSecondary, run: onDelete)
                            .accessibilityLabel("Delete step")
                    }
                    .padding(.trailing, -Space.s12)
                    .frame(height: Self.actionHeight)
                    .padding(.top, Space.s4)
                } else {
                    Color.clear.frame(height: Space.s12)
                }
            }
            .padding(.horizontal, Space.s16)
        }
        .floating(in: RoundedRectangle.smooth(Radius.card))
        .accessibilityElement(children: .contain)
    }

    private static func voiceLabel(_ voice: ResayControl.Voice, resaying: Bool) -> String {
        switch voice {
        case .stop: resaying ? "Stop and keep the new words" : "Stop recording"
        case .add: "Add spoken words to this step"
        case .again, .waiting: "Say this step again"
        }
    }

    private var wordsText: some View {
        Text(headline)
            .padFont(.note)
            .foregroundStyle(step.words.isEmpty ? Theme.textSecondary : Theme.text)
    }

    private func action(_ symbol: String, color: Color, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image.icon(symbol)
                .font(.system(size: 17))
                .foregroundStyle(color)
                .frame(width: Self.actionHeight, height: Self.actionHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
    }
}

private struct HugWidth: Layout {
    let min: CGFloat
    let max: CGFloat
    let maxHeight: CGFloat

    private func width(_ subview: LayoutSubview) -> CGFloat {
        Swift.min(max, Swift.max(min, subview.sizeThatFits(.unspecified).width))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let w = width(child)
        return CGSize(width: w, height: child.sizeThatFits(ProposedViewSize(width: w, height: maxHeight)).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

struct StepCardPlacement: Layout {
    let y: CGFloat
    let anchor: CGFloat
    let leading: CGFloat
    let topLimit: CGFloat
    let bottomLimit: CGFloat
    var lockedAbove: Bool?

    static func originY(
        for cardHeight: CGFloat,
        y: CGFloat,
        anchor: CGFloat,
        topLimit: CGFloat,
        bottomLimit: CGFloat,
        lockedAbove: Bool? = nil
    ) -> CGFloat {
        let below = y - anchor
        let above = lockedAbove ?? (below + cardHeight > bottomLimit)
        let preferred = above ? y + anchor - cardHeight : below
        let maxTop = max(topLimit, bottomLimit - cardHeight)
        return min(max(preferred, topLimit), maxTop)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for child in subviews {
            let size = child.sizeThatFits(.unspecified)
            let top = Self.originY(for: size.height, y: y, anchor: anchor, topLimit: topLimit, bottomLimit: bottomLimit, lockedAbove: lockedAbove)
            child.place(at: CGPoint(x: bounds.minX + leading, y: bounds.minY + top), proposal: ProposedViewSize(size))
        }
    }

    #if DEBUG
    static func verify() {
        assert(originY(for: 120, y: 300, anchor: 23, topLimit: 60, bottomLimit: 700) == 277, "Mid-rail card centers its header on the rail number")
        assert(originY(for: 120, y: 650, anchor: 23, topLimit: 60, bottomLimit: 700) == 553, "Near-bottom card flips above the rail number")
        assert(originY(for: 120, y: 500, anchor: 23, topLimit: 60, bottomLimit: 700, lockedAbove: true) == 403, "Locked-above card stays above as zoom lifts its rail number")
        assert(originY(for: 120, y: 70, anchor: 23, topLimit: 60, bottomLimit: 700) == 60, "Near-top card clamps below the top chrome")
        assert(originY(for: 320, y: 690, anchor: 23, topLimit: 60, bottomLimit: 700) == 380, "Tall card near the bottom stays within bounds")
    }
    #endif
}

@MainActor
enum WindowInsets {
    static func merged(with insets: EdgeInsets) -> EdgeInsets {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
        let w = window?.safeAreaInsets ?? .zero
        return EdgeInsets(
            top: max(insets.top, w.top),
            leading: max(insets.leading, w.left),
            bottom: max(insets.bottom, w.bottom),
            trailing: max(insets.trailing, w.right)
        )
    }
}
