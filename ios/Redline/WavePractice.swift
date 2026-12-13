import PencilKit
import SwiftUI

struct WaveDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @State private var stage = Stage.draw
    @State private var progress: CGFloat = 0

    private enum Stage { case draw, speak, result }
    private var playing: Bool { !reduced && scene == .active }

    private var caption: String {
        if reduced { return "Circle it, say it, and your agent revises it." }
        switch stage {
        case .draw: return "Circle what needs to change."
        case .speak: return "“Move the map above Trail notes.”"
        case .result: return "Your agent sends back the revision."
        }
    }

    var body: some View {
        VStack(spacing: 18) {
            GeometryReader { geo in
                let scale = geo.size.width / 636
                JuniperPage(revised: stage == .result)
                    .frame(width: 636, height: 465)
                    .overlay(alignment: .topLeading) {
                        if stage != .result {
                            PracticeStroke(progress: reduced ? 1 : progress, pencil: stage == .draw && !reduced)
                                .allowsHitTesting(false)
                        }
                    }
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .clipShape(RoundedRectangle.smooth(geo.size.width * 0.046))
            }
            .aspectRatio(636 / 465, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel("A trail guide page. A red circle marks Trail map, and the revision moves it up the list.")
            HStack(spacing: 10) {
                if stage == .speak && !reduced {
                    WaveSignal(active: true, meter: nil).frame(width: 48, height: 32)
                }
                Text(caption)
                    .font(WaveInk.font(18, .medium))
                    .foregroundStyle(stage == .speak ? WaveInk.text : WaveInk.secondary)
                    .contentTransition(.opacity)
            }
            .frame(height: 32)
            .accessibilityHidden(true)
        }
        .task(id: playing) {
            guard playing else { stage = .draw; progress = 1; return }
            do {
                while !Task.isCancelled {
                    stage = .draw
                    progress = 0
                    try await Task.sleep(for: .milliseconds(400))
                    withAnimation(.easeInOut(duration: 1.45)) { progress = 1 }
                    try await Task.sleep(for: .seconds(2))
                    withAnimation(.easeOut(duration: 0.24)) { stage = .speak }
                    try await Task.sleep(for: .seconds(3))
                    withAnimation(.snappy(duration: 0.55)) { stage = .result }
                    try await Task.sleep(for: .seconds(3))
                }
            } catch {}
        }
    }
}

struct WavePractice: View {
    @Environment(AppModel.self) private var app
    @Bindable var voice: VoiceNotes
    let wide: Bool
    let next: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(PencilTapAction.key) private var tap = PencilTapAction.record
    @State private var reset = 0
    @State private var scroll = false
    @State private var offset = CGSize.zero
    @State private var drew = false
    @State private var talked = false
    @State private var switched = false
    @AppStorage(PencilKind.key) private var pencilKind = PencilKind.unknown
    @State private var probe = PencilProbe()
    @GestureState private var translation = CGSize.zero
    @State private var zoom: CGFloat = 1
    @State private var pageSize = CGSize.zero
    @State private var ink = CGRect.null
    @GestureState private var pinch = Pinch()

    private struct Pinch {
        var scale: CGFloat = 1
        var anchor = UnitPoint.center
    }

    private var speaking: Bool { voice.phase == .listening || voice.phase == .preparing }
    private var voiceOff: Bool { voice.phase == .unavailable }
    private var heard: String {
        let tail = voice.transcriptTail
        return tail.settled + tail.volatile
    }

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 48)) : AnyLayout(VStackLayout(spacing: 28))
        layout {
            if !wide { heading.frame(maxWidth: 560, alignment: .leading) }
            practicePage
            VStack(alignment: .leading, spacing: 0) {
                if wide { heading.padding(.bottom, 24) }
                VStack(spacing: 12) {
                    lesson(1, "Mark something", drawDetail, done: drew, active: !drew)
                    lesson(2, "Say what to change", talkDetail, done: talked, active: drew && !talked && !voiceOff) {
                        if !voiceOff { roundControl(speaking ? "stop.fill" : "mic", speaking ? "Stop talking" : "Talk", on: speaking, action: toggleVoice) }
                    }
                    lesson(3, "Switch to scroll", scrollDetail, done: switched, active: drew && (talked || voiceOff) && !switched) {
                        roundControl(scroll ? "pencil.tip" : "hand.draw", scroll ? "Draw with Pencil" : "Scroll with Pencil", on: scroll,
                                     callout: pencilKind == .other && !switched, action: switchMode)
                    }
                }
                WaveAction(allDone ? "Connect your agent" : "Continue", icon: "arrow.right", primary: allDone, action: next)
                    .frame(width: 300)
                    .padding(.top, 28)
                    .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
            }
            .frame(maxWidth: wide ? 400 : 560)
        }
        .buttonStyle(ChromePressStyle())
        .animation(reduced ? nil : .snappy(duration: 0.22), value: drew)
        .animation(reduced ? nil : .snappy(duration: 0.22), value: talked)
        .animation(reduced ? nil : .snappy(duration: 0.22), value: switched)
        .onChange(of: heard) { _, words in if !words.isEmpty { talked = true } }
        .alert(item: $voice.alert) { issue in
            if case .permission = issue {
                return Alert(title: Text(issue.title), message: Text(issue.message),
                    primaryButton: .default(Text("Settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }, secondaryButton: .cancel())
            }
            return Alert(title: Text(issue.title), message: Text(issue.message))
        }
        #if DEBUG
        .task { await debugGestures() }
        #endif
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Try it")
                .font(WaveInk.font(wide ? 44 : 40, .bold))
                .tracking(-1.4)
                .accessibilityAddTraits(.isHeader)
            Text("Practice on this page. Nothing is sent.")
                .font(WaveInk.font(18, .medium))
                .foregroundStyle(WaveInk.secondary)
        }
    }

    private var allDone: Bool { drew && (talked || voiceOff) && switched }

    private var drawDetail: String {
        drew ? "That mark tells your agent where to look." : "Cross out, circle or write on the page with Apple Pencil."
    }

    private var talkDetail: String {
        if voiceOff { return "Voice notes are not available on this iPad." }
        if !heard.isEmpty { return "“\(heard)”" }
        if speaking { return tap == .record ? "Listening… Double-tap again to stop." : "Listening… Tap stop to finish." }
        if tap == .record { return "Double-tap the side of your Pencil to start talking. Double-tap again to stop." }
        return "Tap the microphone to start talking."
    }

    private var scrollDetail: String {
        switch pencilKind {
        case .pro:
            return scroll ? "Pinch to zoom, then drag with the Pencil to move around. Squeeze again to draw." : "Squeeze your Pencil to switch from pen to scroll."
        case .other:
            return scroll ? "Pinch to zoom, then drag with the Pencil to move around. Tap the pen to draw." : "Tap the hand to switch from pen to scroll."
        case .unknown:
            return scroll ? "Pinch to zoom, then drag with the Pencil to move around. Squeeze again or tap the pen to draw." : "Squeeze Apple Pencil Pro to switch from pen to scroll. Or tap the hand."
        }
    }

    private func lesson(_ number: Int, _ title: String, _ detail: String, done: Bool, active: Bool,
                        @ViewBuilder control: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                Circle().fill(done ? WaveInk.accent : WaveInk.background)
                Circle().strokeBorder(done ? .clear : active ? WaveInk.text.opacity(0.7) : WaveInk.text.opacity(0.22))
                if done {
                    Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(WaveInk.text)
                } else {
                    Text("\(number)").font(WaveInk.font(15, .bold)).foregroundStyle(active ? WaveInk.text : WaveInk.secondary)
                }
            }
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(WaveInk.font(19, .bold)).foregroundStyle(active || done ? WaveInk.text : WaveInk.secondary)
                Text(detail).font(WaveInk.font(16, .medium)).foregroundStyle(WaveInk.secondary)
                    .lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(16)
        .background(WaveInk.surface.opacity(active ? 1 : 0.55), in: RoundedRectangle.smooth(18))
        .overlay(RoundedRectangle.smooth(18).strokeBorder(active ? WaveInk.text.opacity(0.18) : .clear))
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Done" : "")
    }

    private func roundControl(_ symbol: String, _ label: String, on: Bool, callout: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(on ? WaveInk.background : WaveInk.text)
                .frame(width: 44, height: 44)
                .background(on ? WaveInk.text : callout ? WaveInk.accent : WaveInk.background, in: Circle())
                .overlay(Circle().strokeBorder(WaveInk.text.opacity(on || callout ? 0 : 0.22)))
                .symbolEffect(.bounce, options: .repeat(.periodic(delay: 1.6)), isActive: callout && !reduced)
        }
        .accessibilityLabel(label)
    }

    private var practicePage: some View {
        GeometryReader { geo in
            let scale = geo.size.width / 636
            ZStack(alignment: .topLeading) {
                JuniperPage(revised: false)
                    .frame(width: 636, height: Self.pageHeight, alignment: .top)
                    .background(WaveInk.text)
                    .overlay {
                        PracticeInk(reset: reset, enabled: !scroll, began: { drew = true }, doubleTap: pencilTap, squeeze: pencilSqueeze, rolled: noteRoll, inked: { ink = $0 })
                            .allowsHitTesting(!scroll)
                    }
                    .frame(width: 636, height: Self.pageHeight)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .scaleEffect(liveZoom)
                    .offset(clamp(anchored(offset, size: geo.size, anchor: pinch.anchor, to: liveZoom) + translation, size: geo.size, zoom: liveZoom))
                if scroll {
                    Color.clear.contentShape(Rectangle())
                        .gesture(
                            DragGesture()
                                .updating($translation) { value, state, _ in state = value.translation }
                                .onEnded { value in offset = clamp(offset + value.translation, size: geo.size, zoom: zoom) }
                                .simultaneously(with: MagnifyGesture()
                                    .updating($pinch) { value, state, _ in state = Pinch(scale: value.magnification, anchor: value.startAnchor) }
                                    .onEnded { value in
                                        let next = Self.clampZoom(zoom * value.magnification)
                                        offset = clamp(anchored(offset, size: geo.size, anchor: value.startAnchor, to: next), size: geo.size, zoom: next)
                                        zoom = next
                                    })
                        )
                        .onTapGesture(count: 2) {
                            withAnimation(reduced ? nil : .snappy(duration: 0.26)) { zoom = 1; offset = .zero }
                        }
                }
            }
            .clipShape(RoundedRectangle.smooth(geo.size.width * 0.046))
            .onAppear { pageSize = geo.size }
            .onChange(of: geo.size) { _, size in pageSize = size }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 8) {
                    if drew && !scroll {
                        Button { reset += 1 } label: {
                            Image(systemName: "eraser").font(.system(size: 16, weight: .medium))
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .accessibilityLabel("Clear marks")
                    }
                    Label(scroll ? "Scroll" : "Pen", systemImage: scroll ? "hand.draw" : "pencil.tip")
                        .font(WaveInk.font(15, .bold))
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(scroll ? AnyShapeStyle(WaveInk.accent) : AnyShapeStyle(.ultraThinMaterial), in: Capsule())
                        .contentTransition(.opacity)
                        .accessibilityLabel(scroll ? "Pencil scrolls the page" : "Pencil draws")
                }
                .foregroundStyle(WaveInk.text)
                .environment(\.colorScheme, .dark)
                .padding(12)
            }
        }
        .aspectRatio(636 / Self.pageHeight, contentMode: .fit)
        .frame(maxWidth: wide ? .infinity : 620)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Practice page, drawing canvas")
        .accessibilityHint("Draw with Apple Pencil to mark the page")
    }

    private static let pageHeight: CGFloat = 512
    private var liveZoom: CGFloat { Self.clampZoom(zoom * pinch.scale) }

    private func anchored(_ base: CGSize, size: CGSize, anchor: UnitPoint, to next: CGFloat) -> CGSize {
        let ax = anchor.x * size.width - size.width / 2, ay = anchor.y * size.height - size.height / 2
        let keep = 1 - next / zoom
        return CGSize(width: base.width + (ax - base.width) * keep, height: base.height + (ay - base.height) * keep)
    }
    private static func clampZoom(_ value: CGFloat) -> CGFloat { min(3, max(1, value)) }

    private func clamp(_ value: CGSize, size: CGSize, zoom: CGFloat) -> CGSize {
        let dx = size.width * (zoom - 1) / 2, dy = size.height * (zoom - 1) / 2
        return CGSize(width: min(dx, max(-dx, value.width)), height: min(dy, max(-dy, value.height)))
    }

    private func switchMode() {
        Haptics.selection()
        withAnimation(reduced ? nil : .snappy(duration: 0.26)) {
            scroll.toggle()
            switched = true
        }
        UIAccessibility.post(notification: .announcement, argument: scroll ? "Scroll with Pencil" : "Draw with Pencil")
    }

    private func pencilSqueeze() {
        noteKind(probe.squeezed())
        switchMode()
    }

    private func noteRoll(_ roll: CGFloat) {
        guard pencilKind != .pro else { return }
        noteKind(probe.observe(roll: roll))
    }

    private func noteKind(_ kind: PencilKind) {
        if kind != .unknown, kind != pencilKind {
            withAnimation(reduced ? nil : .snappy(duration: 0.22)) { pencilKind = kind }
        }
    }

    private func pencilTap() {
        guard tap == .record else { return }
        if voiceOff { voice.alert = .failure("On-device transcription is unavailable on this iPad.") }
        else { toggleVoice() }
    }

    private func toggleVoice() {
        voice.toggle()
    }

    #if DEBUG
    private func debugGestures() async {
        if UserDefaults.standard.bool(forKey: "RedlineDebugTour") {
            voice.debugShow(.idle)
            while !drew { try? await Task.sleep(for: .milliseconds(200)) }
            try? await Task.sleep(for: .seconds(1.2))
            let words = ["Cut", "the", "packing", "list", "from", "this", "page"]
            for count in 1...words.count {
                voice.debugShow(.listening, volatile: words.prefix(count).joined(separator: " "))
                try? await Task.sleep(for: .milliseconds(340))
            }
            try? await Task.sleep(for: .seconds(0.8))
            voice.debugShow(.idle, settled: words.joined(separator: " "))
            try? await Task.sleep(for: .seconds(1.6))
            pencilSqueeze()
            try? await Task.sleep(for: .seconds(0.9))
            let zoomed: CGFloat = 2.2
            let marks = ink.isNull ? CGRect(x: 100, y: 330, width: 200, height: 40) : ink
            let start = UnitPoint(x: (marks.minX + 50) / 636, y: marks.midY / Self.pageHeight)
            withAnimation(.easeInOut(duration: 0.9)) {
                offset = clamp(anchored(.zero, size: pageSize, anchor: start, to: zoomed), size: pageSize, zoom: zoomed)
                zoom = zoomed
            }
            try? await Task.sleep(for: .seconds(1.4))
            let along = max(0, marks.width - 100) / 636 * pageSize.width * zoomed
            withAnimation(.easeInOut(duration: 1.4)) {
                offset = clamp(CGSize(width: offset.width - along, height: offset.height), size: pageSize, zoom: zoomed)
            }
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(.easeInOut(duration: 0.6)) { zoom = 1; offset = .zero }
            try? await Task.sleep(for: .seconds(0.9))
            pencilSqueeze()
            return
        }
        if app.debugVoice == "listening" {
            drew = true
            voice.debugShow(.listening, settled: "Move the map above", volatile: "Trail notes")
        }
        if app.debugPencilTap {
            try? await Task.sleep(for: .seconds(2))
            pencilTap()
        }
        if app.debugPencilSqueeze {
            try? await Task.sleep(for: .seconds(2))
            switchMode()
        }
    }
    #endif
}

private struct JuniperPage: View {
    let revised: Bool

    var body: some View {
        let rows = revised ? [0, 3, 1, 2] : [0, 1, 2, 3]
        VStack(spacing: 0) {
            Image(decorative: "JuniperRidge").resizable().frame(width: 636, height: 193)
                .overlay(alignment: .bottomLeading) {
                    Text("Juniper Ridge")
                        .font(Font(PadFont.ui(.title, weight: 520, points: 50)))
                        .tracking(-1.4).padding(24)
                }
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 20) {
                    Image(systemName: ["safari", "note.text", "backpack", "map"][row]).frame(width: 28)
                    Text(["Overview", "Trail notes", "Packing list", "Trail map"][row])
                    Spacer()
                    Image(systemName: "chevron.down").font(.system(size: 16))
                }
                .font(WaveInk.font(23, .bold)).foregroundStyle(WaveInk.forest)
                .padding(.horizontal, 32).frame(height: 68)
                .background(row == 3 && revised ? WaveInk.moved : WaveInk.text)
                .overlay(alignment: .top) { Divider().padding(.horizontal, 28) }
            }
        }
        .frame(width: 636, height: 465, alignment: .top)
        .environment(\.colorScheme, .light)
    }
}

private extension CGSize {
    static func + (lhs: CGSize, rhs: CGSize) -> CGSize {
        CGSize(width: lhs.width + rhs.width, height: lhs.height + rhs.height)
    }
}

private struct PracticeStroke: View, Animatable {
    nonisolated var progress: CGFloat
    let pencil: Bool
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    private func point(_ fraction: CGFloat) -> CGPoint {
        let angle = 2 * CGFloat.pi * (fraction * 1.05 - 0.1)
        return CGPoint(x: 119 + 104 * cos(angle), y: 431 + 27 * sin(angle) - 3 * cos(angle))
    }
    var body: some View {
        let tip = point(progress)
        ZStack(alignment: .topLeading) {
            Path { path in
                path.move(to: point(0))
                for i in 1...100 { path.addLine(to: point(progress * CGFloat(i) / 100)) }
            }.stroke(WaveInk.vermilion, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            if pencil {
                Image(decorative: "WavePencil").resizable().frame(width: 280, height: 130)
                    .rotationEffect(.degrees(-38), anchor: .leading)
                    .shadow(color: .black.opacity(0.3), radius: 7, x: 3, y: 10)
                    .offset(x: tip.x, y: tip.y - 65)
            }
        }
        .frame(width: 636, height: 465, alignment: .topLeading)
    }
}

private struct PracticeInk: UIViewRepresentable {
    let reset: Int
    let enabled: Bool
    let began: () -> Void
    let doubleTap: () -> Void
    let squeeze: () -> Void
    let rolled: (CGFloat) -> Void
    let inked: (CGRect) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> PKCanvasView {
        let view = PKCanvasView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isScrollEnabled = false
        view.drawingPolicy = .anyInput
        view.tool = PKInkingTool(.pen, color: UIColor(WaveInk.vermilion), width: 4)
        view.delegate = context.coordinator
        view.addInteraction(UIPencilInteraction(delegate: context.coordinator))
        let roll = RollProbe { context.coordinator.parent.rolled($0) }
        roll.delegate = context.coordinator
        view.addGestureRecognizer(roll)
        return view
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {
        if context.coordinator.parent.reset != reset { view.drawing = PKDrawing() }
        context.coordinator.parent = self
        view.drawingGestureRecognizer.isEnabled = enabled
    }
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate, UIGestureRecognizerDelegate {
        var parent: PracticeInk
        init(_ parent: PracticeInk) { self.parent = parent }
        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { parent.began() }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { parent.inked(canvasView.drawing.bounds) }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) { parent.doubleTap() }
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            if squeeze.phase == .ended { parent.squeeze() }
        }
    }
}

private final class RollProbe: UIGestureRecognizer {
    private let report: (CGFloat) -> Void

    init(report: @escaping (CGFloat) -> Void) {
        self.report = report
        super.init(target: nil, action: nil)
        allowedTouchTypes = [UITouch.TouchType.pencil.rawValue as NSNumber]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches where touch.type == .pencil { report(touch.rollAngle) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .failed }
}
