import UIKit
import SwiftUI

struct PadMetrics: Equatable {
    let size: CGSize
    let safe: EdgeInsets

    var landscape: Bool { size.width > size.height }
    var phone: Bool { size.width < 500 }
    var marginX: CGFloat { landscape ? 44 : 28 }
    var railX: CGFloat { marginX + 1 }
    var railDiameter: CGFloat { landscape ? 30 : 26 }
    var contentLeft: CGFloat { (landscape ? 92 : 52) + safe.leading }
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
    var clipLeft: CGFloat { railX + railDiameter / 2 + 4 + safe.leading }
    var clipTop: CGFloat { pageInset.top - 6 }
    var chromeRight: CGFloat { (landscape ? 22 : 16) + safe.trailing }

}

struct RailStep: Equatable {
    let id: UUID
    let number: Int
    let markY: CGFloat?
}

enum RailLayout {
    static func pitch(count: Int, top: CGFloat, bottom: CGFloat) -> CGFloat {
        min(38, (bottom - top) / CGFloat(max(1, count - 1)))
    }

    static func positions(steps: [RailStep], top: CGFloat, bottom: CGFloat) -> [UUID: CGFloat] {
        let ordered = steps.sorted { $0.number < $1.number }
        guard !ordered.isEmpty else { return [:] }
        let anyMark = ordered.contains { $0.markY != nil }
        var targets: [UUID: CGFloat] = [:]
        var index = 0
        var previous: CGFloat?
        while index < ordered.count {
            if let y = ordered[index].markY {
                let clamped = min(max(y, top), bottom)
                targets[ordered[index].id] = clamped
                previous = clamped
                index += 1
                continue
            }
            var end = index
            while end < ordered.count, ordered[end].markY == nil { end += 1 }
            let run = ordered[index..<end]
            let next = end < ordered.count ? ordered[end].markY.map { min(max($0, top), bottom) } : nil
            let from = previous ?? top
            let to = next ?? bottom
            for (offset, step) in run.enumerated() {
                targets[step.id] = anyMark ? from + (to - from) * CGFloat(offset + 1) / CGFloat(run.count + 1) : top
            }
            index = end
        }
        let sorted = ordered.sorted { (targets[$0.id] ?? 0, $0.number) < (targets[$1.id] ?? 0, $1.number) }
        var ys = sorted.map { targets[$0.id] ?? top }
        let p = pitch(count: ys.count, top: top, bottom: bottom)
        for i in ys.indices.dropFirst() { ys[i] = max(ys[i], ys[i - 1] + p) }
        if let last = ys.indices.last { ys[last] = min(ys[last], bottom) }
        for i in ys.indices.dropLast().reversed() { ys[i] = min(ys[i], ys[i + 1] - p) }
        return Dictionary(uniqueKeysWithValues: zip(sorted.map(\.id), ys))
    }

    #if DEBUG
    static func verify() {
        func mark(_ n: Int, _ y: CGFloat) -> RailStep { RailStep(id: UUID(), number: n, markY: y) }
        let close = [mark(1, 300), mark(2, 310)]
        let a = positions(steps: close, top: 79, bottom: 650)
        assert(abs((a[close[1].id] ?? 0) - (a[close[0].id] ?? 0) - 38) < 0.01, "Marks 10 pt apart must end 38 pt apart")
        let first = mark(1, 200)
        let voice = RailStep(id: UUID(), number: 2, markY: nil)
        let last = mark(3, 400)
        let b = positions(steps: [first, voice, last], top: 79, bottom: 650)
        assert(abs((b[voice.id] ?? 0) - 300) < 0.01, "A voice step sits between its marks")
        let many = (1...20).map { mark($0, CGFloat($0 % 3) * 20 + 100) }
        let c = positions(steps: many, top: 79, bottom: 650)
        assert(c.values.allSatisfy { $0 >= 79 - 0.01 && $0 <= 650 + 0.01 }, "20 steps stay inside the bounds")
    }
    #endif
}

struct MarginLines: View {
    let x: CGFloat
    let double: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Theme.accent).frame(width: 2).offset(x: x)
            if double { Rectangle().fill(Theme.accent.opacity(0.35)).frame(width: 1).offset(x: x + 4) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct MarginRail: View {
    let steps: [Step]
    let positions: [UUID: CGFloat]
    let metrics: PadMetrics
    let selectedID: UUID?
    let onSelect: (UUID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var compact: Bool {
        RailLayout.pitch(count: positions.count, top: metrics.railTop, bottom: metrics.railBottom) < 32
    }

    private var diameter: CGFloat { compact ? 24 : metrics.railDiameter }

    private var numberSize: CGFloat { compact ? 16 : (metrics.landscape ? 20 : 18) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(steps) { step in
                if let y = positions[step.id] {
                    number(step)
                        .position(x: metrics.railX, y: y)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeOut(duration: 0.2), value: positions)
        .animation(.easeOut(duration: 0.18), value: Set(positions.keys))
    }

    private func number(_ step: Step) -> some View {
        let selected = step.id == selectedID
        let isMark = step.kind == .mark
        return Button { onSelect(step.id) } label: {
            ZStack {
                if selected {
                    Circle().fill(Theme.accent.opacity(0.15)).frame(width: diameter + 10, height: diameter + 10)
                    Circle().fill(Theme.accentFill).frame(width: diameter, height: diameter)
                } else {
                    Circle().fill(Theme.bg).frame(width: diameter, height: diameter)
                    Circle()
                        .strokeBorder(
                            isMark ? Theme.accent : Theme.voiceOutline,
                            style: StrokeStyle(lineWidth: 2, dash: isMark ? [] : [4, 3])
                        )
                        .frame(width: diameter, height: diameter)
                }
                Text("\(step.number)")
                    .padFont(.stepNumber, points: numberSize)
                    .foregroundStyle(selected ? Theme.onAccent : (isMark ? Theme.accent : Theme.voiceInk))
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(step.number)")
        .accessibilityHint(isMark ? "Shows this mark" : "Shows this spoken note")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct StepCard: View {
    let step: Step
    let time: Double
    let editable: Bool
    let width: CGFloat
    let resay: ResayControl?
    let onDelete: () -> Void

    private var headline: String {
        let words = step.words.joined(separator: " ")
        if !words.isEmpty { return "\u{201C}\(words)\u{201D}" }
        return step.kind == .mark ? step.strokeSummary : "Voice"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Step \(step.number)")
                .padFont(.stepLabel)
                .foregroundStyle(step.kind == .mark ? Theme.accent : Theme.voiceInk)
            Text(headline)
                .padFont(.note)
                .foregroundStyle(step.words.isEmpty ? Theme.textSecondary : Theme.text)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                if editable {
                    if let resay {
                        let active = resay.active == step.id
                        let fresh = step.words.isEmpty
                        action(active ? "Stop" : (fresh ? "Add voice" : "Say again"), color: active ? Theme.accent : Theme.textSecondary) { resay.start(step.id) }
                            .disabled(resay.busy && !active)
                            .accessibilityLabel(active ? "Stop and keep the new words" : (fresh ? "Add spoken words to this step" : "Say this step again"))
                    }
                    action("Delete", color: Theme.textSecondary, run: onDelete)
                        .accessibilityLabel("Delete step")
                }
                Spacer(minLength: 0)
                Text(ClockLabel.text(time))
                    .padFont(.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(height: 18)
            .padding(.top, 8)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 12)
        .frame(width: width, alignment: .leading)
        .floating(in: RoundedRectangle.smooth(Radius.card))
        .accessibilityElement(children: .contain)
    }

    private func action(_ title: String, color: Color, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title)
                .padFont(.meta, weight: 500)
                .foregroundStyle(color)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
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
