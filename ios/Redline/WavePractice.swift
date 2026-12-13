import PencilKit
import SwiftUI

struct WavePractice: View {
    @Bindable var voice: VoiceNotes
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scene
    @AppStorage(PencilTapAction.key) private var tap = PencilTapAction.record
    @State private var stage = Stage.draw
    @State private var paused = false
    @State private var personal = false
    @State private var showingInk = true
    @State private var progress: CGFloat = 0
    @State private var reset = 0
    @State private var pan = false
    @State private var offset = CGSize.zero
    @GestureState private var translation = CGSize.zero

    private enum Stage { case draw, speak, result }
    private var speaking: Bool { voice.phase == .listening || voice.phase == .preparing }
    private var playing: Bool { !paused && !reduced && scene == .active }
    private var after: Bool { personal ? showingInk : stage == .result }
    private var caption: String {
        if voice.phase == .preparing { return "Getting ready…" }
        let transcript = voice.transcriptTail
        let words = transcript.settled + transcript.volatile
        if !words.isEmpty { return words }
        if speaking { return "Listening on this iPad…" }
        if pan { return "Drag to explore. Tap the pen to draw." }
        if personal { return "Your marks stay on this iPad." }
        switch stage {
        case .draw: return "Draw anywhere on the page."
        case .speak: return "“Move the map above Trail notes.”"
        case .result: return "Compare the original and the revision."
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geo in
                let scale = geo.size.width / 636
                ZStack(alignment: .topLeading) {
                    page
                        .overlay {
                            PracticeInk(reset: reset, enabled: !pan, began: beginInk, doubleTap: pencilTap, squeeze: switchMode)
                                .mask { Rectangle().opacity(showingInk ? 1 : 0) }
                                .allowsHitTesting(!pan)
                        }
                        .frame(width: 636, height: 465)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        .scaleEffect(pan ? 1.65 : 1)
                        .offset(clamp(offset + translation, size: geo.size))
                    if pan {
                        Color.clear.contentShape(Rectangle())
                            .gesture(DragGesture().updating($translation) { value, state, _ in
                                state = value.translation
                            }.onEnded { value in offset = clamp(offset + value.translation, size: geo.size) })
                    }
                }
                .clipShape(RoundedRectangle.smooth(geo.size.width * 0.046))
                .overlay(alignment: .topLeading) {
                    if !personal && stage != .result && !pan {
                        PracticeStroke(progress: reduced ? 1 : progress, pencil: stage == .draw && !reduced)
                            .frame(width: 636, height: 465)
                            .scaleEffect(scale, anchor: .topLeading)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .aspectRatio(636 / 465, contentMode: .fit)
            .accessibilityLabel("Juniper Ridge practice page")
            .accessibilityHint("Draw anywhere. Your marks stay here until you restart or leave.")
            HStack(spacing: 10) {
                if voice.phase != .unavailable || stage == .speak && !personal {
                    Button(action: toggleVoice) {
                        Group {
                            if speaking {
                                Image(systemName: "stop.fill").foregroundStyle(WaveInk.coral)
                            } else if stage == .speak && !personal {
                                WaveSignal(active: true, meter: nil)
                            } else {
                                Image(systemName: "waveform").foregroundStyle(WaveInk.coral)
                            }
                        }.frame(width: 48, height: 44).contentShape(Rectangle())
                    }
                    .disabled(voice.phase == .unavailable)
                    .accessibilityLabel(speaking ? "Stop recording" : "Record a practice voice note")
                }
                if speaking { WaveSignal(active: true, meter: voice.meter).frame(width: 60, height: 44) }
                Text(caption).font(WaveInk.font(17, .medium))
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentTransition(.opacity)
                if paused {
                    control("arrow.counterclockwise", "Restart demonstration", restart)
                } else if !reduced {
                    control("pause", "Pause demonstration") { paused = true; progress = 1 }
                }
            }
            .frame(height: 48)
            HStack(spacing: 10) {
                Picker("Compare", selection: Binding(get: { after }, set: { compare($0) })) {
                    Text("Before").tag(false)
                    Text(personal ? "My marks" : "After").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 232)
                control(pan ? "pencil.tip" : "hand.draw", pan ? "Draw" : "Pan", switchMode)
            }
            Text(hint)
                .font(WaveInk.font(15, .medium)).foregroundStyle(WaveInk.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(ChromePressStyle())
        .task(id: playing) {
            guard playing else { return }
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
        .alert(item: $voice.alert) { issue in
            if case .permission = issue {
                return Alert(title: Text(issue.title), message: Text(issue.message),
                    primaryButton: .default(Text("Settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }, secondaryButton: .cancel())
            }
            return Alert(title: Text(issue.title), message: Text(issue.message))
        }
    }

    private var hint: String {
        if speaking { return "Tap stop to finish. Nothing is sent." }
        if tap == .record {
            return "Double-tap Pencil to talk  ·  Squeeze Pencil Pro to pan"
        }
        return "Squeeze Pencil Pro to pan  ·  Tap the hand to try it"
    }

    private func clamp(_ value: CGSize, size: CGSize) -> CGSize {
        guard pan else { return .zero }
        let dx = size.width * 0.325, dy = size.height * 0.325
        return CGSize(width: min(dx, max(-dx, value.width)), height: min(dy, max(-dy, value.height)))
    }

    private func control(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 44, height: 44)
                .background(WaveInk.surface, in: Circle())
        }.accessibilityLabel(label)
    }

    private func restart() {
        voice.discard()
        reset += 1
        offset = .zero
        pan = false
        personal = false
        showingInk = true
        paused = false
        stage = .draw
        progress = 0
    }

    private func compare(_ value: Bool) {
        paused = true
        Haptics.selection()
        withAnimation(reduced ? nil : .snappy(duration: 0.33)) {
            if personal { showingInk = value }
            else { stage = value ? .result : .draw; progress = 1 }
        }
    }

    private func beginInk() {
        paused = true
        personal = true
        showingInk = true
    }

    private func switchMode() {
        Haptics.selection()
        paused = true
        progress = 1
        withAnimation(reduced ? nil : .snappy(duration: 0.26)) { pan.toggle(); offset = .zero }
    }

    private func pencilTap() {
        guard tap == .record else { return }
        if voice.phase == .unavailable { voice.alert = .failure("On-device transcription is unavailable on this iPad.") }
        else { toggleVoice() }
    }

    private func toggleVoice() {
        paused = true
        progress = 1
        voice.toggle()
    }

    private var page: some View {
        let rows = stage == .result ? [0, 3, 1, 2] : [0, 1, 2, 3]
        return VStack(spacing: 0) {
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
                .background(row == 3 && stage == .result ? WaveInk.moved : WaveInk.text)
                .overlay(alignment: .top) { Divider().padding(.horizontal, 28) }
            }
        }.environment(\.colorScheme, .light)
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
    }
}

private struct PracticeInk: UIViewRepresentable {
    let reset: Int
    let enabled: Bool
    let began: () -> Void
    let doubleTap: () -> Void
    let squeeze: () -> Void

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
        return view
    }
    func updateUIView(_ view: PKCanvasView, context: Context) {
        if context.coordinator.parent.reset != reset { view.drawing = PKDrawing() }
        context.coordinator.parent = self
        view.drawingGestureRecognizer.isEnabled = enabled
    }
    final class Coordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate {
        var parent: PracticeInk
        init(_ parent: PracticeInk) { self.parent = parent }
        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { parent.began() }
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) { parent.doubleTap() }
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            if squeeze.phase == .ended { parent.squeeze() }
        }
    }
}
