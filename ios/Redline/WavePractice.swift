import SwiftUI

private enum PracticeRow: String, CaseIterable {
    case overview = "Overview"
    case notes = "Trail notes"
    case packing = "Packing list"
    case map = "Trail map"

    var icon: String {
        switch self {
        case .overview: "safari"
        case .notes: "note.text"
        case .packing: "backpack"
        case .map: "map"
        }
    }
}

private enum PracticeAnchor: Hashable { case row, phrase }

private struct PracticePoints: PreferenceKey {
    static let defaultValue: [PracticeAnchor: Anchor<CGRect>] = [:]
    static func reduce(value: inout [PracticeAnchor: Anchor<CGRect>], nextValue: () -> [PracticeAnchor: Anchor<CGRect>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct WavePractice: View {
    let onFinish: () -> Void
    let onClose: () -> Void

    private enum Phase { case mark, speak, sample, matched, pick, preview }
    @State private var phase = Phase.mark
    @State private var destination = PracticeRow.notes
    @State private var after = true
    @State private var stroke: [CGPoint] = []
    @State private var elapsed = 0
    @State private var marker = false
    @State private var previousMark: [CGPoint]?
    @State private var previousPhase = Phase.speak
    @State private var previousDestination: PracticeRow?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var linked: Bool { phase == .sample || phase == .matched }
    private var order: [PracticeRow] {
        var rows = PracticeRow.allCases
        if phase == .preview && after, let index = rows.firstIndex(of: destination) {
            rows.removeLast()
            rows.insert(.map, at: index)
        }
        return rows
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 870 && geo.size.width > geo.size.height
            let compact = geo.size.width < 600 || geo.size.height < 620
            let spacing: CGFloat = compact ? 10 : 20
            let layout = wide ? AnyLayout(HStackLayout(spacing: spacing)) : AnyLayout(VStackLayout(spacing: spacing))
            VStack(spacing: spacing) {
                header(geo.size.width < 700)
                layout {
                    page(compact)
                    instructions(wide: wide, compact: compact)
                        .frame(width: wide ? min(400, geo.size.width * 0.34) : nil,
                               height: wide ? nil : min(345, geo.size.height * 0.39))
                }
            }
            .padding(.horizontal, spacing)
            .padding(.vertical, compact ? 6 : 15)
            .background(alignment: .top) { WaveHeaderArt().frame(height: 106).ignoresSafeArea() }
            .overlayPreferenceValue(PracticePoints.self) { anchors in
                GeometryReader { proxy in
                    if linked, let row = anchors[.row], let phrase = anchors[.phrase] {
                        connector(row: proxy[row], phrase: proxy[phrase], wide: wide, width: proxy.size.width)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transaction { $0.animation = nil }
            }
        }
        .foregroundStyle(WaveInk.text)
        .background(WaveInk.background.ignoresSafeArea())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: phase)
        .task(id: phase) {
            guard phase == .sample else { return }
            for second in 1...4 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard phase == .sample else { return }
                elapsed = second
            }
            phase = .matched
        }
    }

    private func connector(row: CGRect, phrase: CGRect, wide: Bool, width: CGFloat) -> some View {
        let start = CGPoint(x: row.maxX, y: row.midY)
        let end = CGPoint(x: wide ? phrase.minX : phrase.maxX, y: phrase.maxY + 4)
        let x = wide ? end.x - 22 : width - 8
        let r = min(18, abs(start.y - end.y) / 2, abs(start.x - x), abs(end.x - x))
        return Path { p in
            p.move(to: start)
            p.addArc(tangent1End: CGPoint(x: x, y: start.y), tangent2End: CGPoint(x: x, y: end.y), radius: r)
            p.addArc(tangent1End: CGPoint(x: x, y: end.y), tangent2End: end, radius: r)
            p.addLine(to: end)
        }
        .stroke(WaveInk.accent, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, dash: [1, 6]))
    }

    private func erase() {
        previousPhase = phase == .matched ? .matched : .speak
        previousMark = stroke
        stroke = []
        phase = .mark
        Haptics.light()
    }

    private func playSample() {
        elapsed = 0
        previousDestination = destination
        destination = .notes
        phase = .sample
    }

    private func practiceTool(_ symbol: String, label: String, active: Bool = false, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 19, weight: .medium))
                .foregroundStyle(active ? WaveInk.background : WaveInk.text)
                .frame(width: 42, height: 42)
                .background(active ? WaveInk.text : Color.clear, in: Circle())
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func header(_ compact: Bool) -> some View {
        let canEdit = phase == .mark || phase == .speak || phase == .matched
        return HStack(spacing: 8) {
            HStack(spacing: 14) {
                practiceTool("xmark", label: "Close practice", action: onClose)
                    .background(WaveInk.surface, in: Circle())
                Text("Fieldnotes").font(WaveInk.font(compact ? 18 : 22, .bold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !compact {
                HStack(spacing: 5) {
                    practiceTool("applepencil.tip", label: "Pen", active: !marker, enabled: canEdit) { marker = false }
                    practiceTool("highlighter", label: "Highlighter", active: marker, enabled: canEdit) { marker = true }
                    practiceTool("eraser", label: "Erase mark", enabled: canEdit && phase != .mark, action: erase)
                    Divider().frame(height: 24).padding(.horizontal, 6)
                    Button {
                        if phase == .sample { phase = .matched } else { playSample() }
                    } label: {
                        RoundedRectangle(cornerRadius: phase == .sample ? 4 : 16)
                            .fill(WaveInk.vermilion)
                            .frame(width: phase == .sample ? 17 : 27, height: phase == .sample ? 17 : 27)
                            .frame(width: 33, height: 33)
                            .overlay(Circle().strokeBorder(WaveInk.secondary.opacity(0.58)))
                            .frame(width: 46, height: 46)
                    }
                    .accessibilityLabel(phase == .sample ? "Stop sample" : "Use sample voice")
                    .disabled(phase == .pick || phase == .preview)
                }
                .padding(5).background(WaveInk.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(WaveInk.text.opacity(0.1)))
            }
            HStack(spacing: 12) {
                if !compact {
                    HStack(spacing: 0) {
                        practiceTool("arrow.uturn.backward", label: "Undo mark", enabled: canEdit && phase != .mark, action: erase)
                        practiceTool("arrow.uturn.forward", label: "Redo mark", enabled: phase == .mark && previousMark != nil) {
                            stroke = previousMark ?? []
                            previousMark = nil
                            phase = previousPhase
                            Haptics.light()
                        }
                    }
                    .padding(3).background(WaveInk.surface, in: Capsule())
                }
                practiceTool("arrow.counterclockwise", label: "Restart practice") {
                    stroke = []
                    previousMark = nil
                    previousDestination = nil
                    marker = false
                    destination = .notes
                    phase = .mark
                }
                .background(WaveInk.surface, in: Circle())
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .buttonStyle(.plain)
        .padding(.vertical, compact ? 0 : 3)
    }

    private func page(_ compact: Bool) -> some View {
        GeometryReader { proxy in
            let imageHeight = max(0, min(proxy.size.height - 184, proxy.size.height * 0.41))
            VStack(spacing: 0) {
                if imageHeight > 0 {
                    Image(decorative: "JuniperRidge").resizable()
                        .frame(width: proxy.size.width, height: imageHeight)
                        .overlay(alignment: .bottomLeading) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Juniper Ridge")
                                    .font(Font(PadFont.ui(.title, weight: 520, points: compact ? 32 : 52)))
                                    .tracking(-1.35)
                                if imageHeight > 100 {
                                    Text("8.4 km   ·   3 hours   ·   Moderate").font(WaveInk.font(compact ? 14 : 18))
                                }
                            }
                            .lineLimit(1).minimumScaleFactor(0.6)
                            .padding(compact ? 16 : 32)
                        }
                        .clipped()
                }
                ForEach(order, id: \.self) { row in
                    practiceRow(row, compact: compact)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(WaveInk.text)
            .clipShape(RoundedRectangle(cornerRadius: compact ? 21 : 28, style: .continuous))
        }
    }

    private func practiceRow(_ row: PracticeRow, compact: Bool) -> some View {
        let selected = linked && row == destination
        let target = row == .map && phase != .preview
        let moved = phase == .preview && row == .map && after
        let selectable = phase == .pick && row != .map
        return HStack(spacing: 0) {
            HStack(spacing: compact ? 12 : 21) {
                Image(systemName: row.icon)
                Text(row.rawValue).font(WaveInk.font(compact ? 19 : 26, .bold))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .overlay(alignment: .bottom) {
                        if selected { Capsule().fill(WaveInk.vermilion).frame(height: 3).offset(y: 4) }
                    }
            }
            .padding(.horizontal, compact ? 10 : 18).padding(.vertical, compact ? 8 : 14)
            .overlay {
                if target {
                    GeometryReader { geo in
                        if marker && stroke.isEmpty && phase != .mark {
                            Capsule().fill(WaveInk.vermilion.opacity(0.27)).padding(.vertical, 9)
                        } else if stroke.isEmpty {
                            Ellipse().stroke(WaveInk.vermilion, style: StrokeStyle(lineWidth: 3, dash: phase == .mark ? [6, 7] : []))
                                .rotationEffect(.degrees(-2))
                        } else {
                            Path { p in
                                p.addLines(stroke.map { CGPoint(x: $0.x * geo.size.width, y: $0.y * geo.size.height) })
                            }
                            .stroke(WaveInk.vermilion.opacity(marker ? 0.32 : 1), style: StrokeStyle(lineWidth: marker ? 20 : 3.5, lineCap: .round, lineJoin: .round))
                        }
                        Color.clear.contentShape(Rectangle()).gesture(
                            DragGesture(minimumDistance: 2).onChanged { event in
                                guard phase == .mark else { return }
                                stroke.append(CGPoint(x: event.location.x / max(1, geo.size.width),
                                                      y: event.location.y / max(1, geo.size.height)))
                            }.onEnded { _ in
                                if phase == .mark {
                                    if stroke.count < 4 { stroke = [] }
                                    phase = .speak
                                }
                            }
                        )
                    }
                }
            }
            Spacer()
            if selected {
                Image(systemName: "circle.grid.2x2.fill")
                    .font(.system(size: 16)).foregroundStyle(WaveInk.text)
                    .frame(width: compact ? 34 : 42, height: compact ? 34 : 42)
                    .background(WaveInk.vermilion, in: Circle())
                    .anchorPreference(key: PracticePoints.self, value: .bounds) { [.row: $0] }
            } else {
                Image(systemName: selectable ? "circle" : moved ? "checkmark.circle" : "chevron.down")
                    .foregroundStyle(selectable ? WaveInk.vermilion : WaveInk.forest)
                    .font(.system(size: selectable || moved ? 24 : 15))
            }
        }
        .font(.system(size: compact ? 19 : 24))
        .foregroundStyle(WaveInk.forest)
        .padding(.trailing, compact ? 12 : 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(selected ? WaveInk.selection : moved ? WaveInk.moved : Color.clear, in: RoundedRectangle(cornerRadius: 14))
        .padding(.vertical, 4).padding(.horizontal, compact ? 10 : 20)
        .overlay(alignment: .bottom) {
            if row != order.last { Divider().overlay(WaveInk.forest.opacity(0.14)).padding(.horizontal, 25) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.rawValue)
        .accessibilityAddTraits(selectable || (phase == .mark && target) || (selected && phase == .matched) ? .isButton : [])
        .onTapGesture {
            if phase == .mark && target { Haptics.selection(); phase = .speak }
            else if selectable { Haptics.selection(); destination = row; phase = .matched }
            else if selected && phase == .matched { phase = .pick }
        }
    }

    private func instructions(wide: Bool, compact: Bool) -> some View {
        let heading: CGFloat = wide ? 44 : compact ? 25 : 34
        return VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            HStack {
                Image(systemName: "waveform").foregroundStyle(WaveInk.accent)
                Text("Practice").font(WaveInk.font(18))
                Spacer()
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i < (phase == .mark ? 1 : phase == .speak ? 2 : 3) ? WaveInk.coral : WaveInk.secondary.opacity(0.3))
                        .frame(width: 25, height: 5)
                }
            }
            Spacer(minLength: 0)
            if phase == .mark || phase == .speak {
                let mark = phase == .mark
                VStack(alignment: .leading, spacing: 8) {
                    Group {
                        if wide {
                            Text(mark ? (marker ? "Highlight" : "Circle") : "Say where")
                            Text(mark ? "Trail map." : "it goes.").foregroundStyle(mark ? WaveInk.coral : WaveInk.text)
                        } else {
                            Text(mark ? (marker ? "Highlight Trail map." : "Circle Trail map.") : "Say where it goes.")
                        }
                    }
                        .font(WaveInk.font(heading, .bold)).tracking(-heading * 0.04)
                    Text(mark ? "Use Pencil or your finger." : wide ? "Try a sample voice note." : "“Above Trail notes.”")
                        .font(WaveInk.font(compact ? 17 : 21, .medium)).foregroundStyle(WaveInk.secondary)
                }
                Spacer(minLength: 0)
                if wide {
                    WaveSignal(active: !mark, meter: nil).frame(maxHeight: 155)
                        .overlay {
                            if mark {
                                Image(systemName: "pencil").font(.system(size: 98, weight: .light)).offset(x: 30, y: -22)
                            }
                        }
                    if !mark {
                        Text("“Above Trail notes.”").font(WaveInk.font(23)).frame(maxWidth: .infinity)
                    }
                    Spacer(minLength: 0)
                }
                WaveAction(mark ? "Tap instead" : "Use sample", icon: mark ? "hand.tap" : "waveform") {
                    if mark { phase = .speak } else { playSample() }
                }
            } else {
                let relation = WaveInk.font(wide ? 23 : heading, .medium)
                let command = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 9))
                command {
                    Text("Move").font(relation).foregroundStyle(WaveInk.secondary)
                    Text("Trail map").bold()
                        .overlay(alignment: .bottom) {
                            if phase == .pick { Rectangle().fill(WaveInk.secondary).frame(height: 2).offset(y: 4) }
                        }
                    Text("above").font(relation).foregroundStyle(WaveInk.secondary)
                    Button {
                        if phase == .matched { phase = .pick }
                    } label: {
                        Text(phase == .pick ? "Which row?" : destination.rawValue)
                            .foregroundStyle(phase == .preview ? WaveInk.text : WaveInk.coral)
                            .overlay(alignment: .bottom) {
                                if linked { Rectangle().fill(WaveInk.coral).frame(height: 2.5).offset(y: 4) }
                            }
                            .anchorPreference(key: PracticePoints.self, value: .bounds) { [.phrase: $0] }
                    }
                    .allowsHitTesting(phase == .matched)
                    .accessibilityRemoveTraits(phase == .matched ? [] : .isButton)
                    .buttonStyle(.plain)
                }
                .font(WaveInk.font(heading, .bold)).tracking(-heading * 0.038)
                .lineLimit(1).minimumScaleFactor(0.54)
                Spacer(minLength: 0)
                if phase == .preview {
                    Picker("Compare order", selection: $after) {
                        Text("Before").tag(false)
                        Text("After").tag(true)
                    }
                    .pickerStyle(.segmented)
                    Button("Edit") { phase = .matched }
                        .frame(maxWidth: .infinity, minHeight: 44)
                    WaveAction("Finish practice", icon: "checkmark", primary: true, action: onFinish)
                } else if phase == .pick {
                    if wide { WaveSignal(active: false, meter: nil).frame(maxHeight: 140) }
                    Text("Tap a row on the page.").foregroundStyle(WaveInk.secondary)
                    WaveAction("Cancel", icon: "xmark") { phase = .matched }
                } else {
                    let playing = phase == .sample
                    WaveSignal(active: playing, meter: nil)
                        .frame(maxHeight: wide ? 154 : 74)
                    if wide {
                        HStack {
                            Text(playing ? "Sample voice" : "Tap \(destination.rawValue) to change it.")
                            Spacer()
                            if playing { Text("0:0\(elapsed)").monospacedDigit() }
                        }
                        .font(WaveInk.font(18)).foregroundStyle(WaveInk.secondary)
                    }
                    HStack(spacing: 10) {
                        if playing {
                            WaveRecordButton(active: true) { phase = .matched }
                            Button("Cancel") {
                                destination = previousDestination ?? .notes
                                phase = .speak
                            }
                                .frame(maxWidth: .infinity, minHeight: 44)
                        } else {
                            if !wide {
                                Button("Change row") { phase = .pick }
                                    .frame(minHeight: 44)
                            }
                            WaveAction("Preview", icon: "eye") { after = true; phase = .preview }
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .font(WaveInk.font(17))
        .padding(.horizontal, compact ? 10 : 20)
        .padding(.vertical, compact ? 2 : 16)
    }
}
