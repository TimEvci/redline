import AVFoundation
import OSLog
import PencilKit
import SwiftUI
import UIKit

struct ReviewView: View {
    struct Demo {
        let close: () -> Void
        let send: (ReviewBody) -> Void
        var guided = false
        var image: UIImage? = nil
        var t3: T3SendModel? = nil
        var recovery: ReviewRecovery? = nil
    }

    let item: Item
    let demo: Demo

    @Environment(AppModel.self) private var app
    @State private var saveTask: Task<Void, Never>?
    @State private var saveFailed = false
    @State private var closing = false
    @State private var typeInstead = false
    @State private var canvas = CanvasModel()
    @State private var steps: StepsModel
    @State private var image: UIImage?
    @State private var loadError: String?
    @State private var sending = false
    @State private var sendError: String?
    @State private var voice = VoiceNotes()
    @State private var resay = VoiceNotes()
    @State private var resayingID: UUID?
    @State private var penHoldTriggered = false
    @State private var suppressPenTap = false
    @State private var penSuppressTask: Task<Void, Never>?
    @State private var resayFinishing = false
    @State private var stepToast: Toast?
    @State private var toastTask: Task<Void, Never>?
    @AppStorage(PencilTapAction.key) private var pencilAction = PencilTapAction.record
    @State private var pencilAnnounce = false
    @State private var stepsStale = false
    @Namespace private var toolSelection
    @State private var previewing = false
    @State private var original = false
    @State private var collapsed = false
    @State private var elements: [PageElement] = []
    @State private var targets: [UUID: PageElement] = [:]
    @State private var sendArmed = false
    @State private var armTask: Task<Void, Never>?
    @State private var takeStart: Date?
    @State private var takeTarget: UUID?
    @State private var listenStart: Date?
    @State private var dropped: Set<SpokenSegment> = []
    @State private var droppingFrom: Date?
    @State private var routeMemory = WaveRouteMemory()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(item: Item, demo: Demo) {
        self.item = item
        self.demo = demo
        _steps = State(initialValue: StepsModel())
    }

    private var activeVoice: VoiceNotes { resayingID == nil ? voice : resay }

    private var voiceActive: Bool { activeVoice.phase == .preparing || activeVoice.phase == .listening }

    private var voiceAlert: VoiceAlert? { voice.alert ?? resay.alert }

    private var headerLink: URL? { item.link.flatMap(Self.openableLink) }

    private var layout: some View {
        GeometryReader { geo in
            let safe = WindowInsets.merged(with: geo.safeAreaInsets)
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
            let m = PadMetrics.waves(size: full, safe: safe, collapsed: collapsed && !previewing)
            ZStack(alignment: .topLeading) {
                WaveInk.background
                WaveHeaderArt()
                    .frame(maxWidth: .infinity)
                    .frame(height: m.clipTop + 24)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                content(m)
                    .animation(.easeOut(duration: 0.2), value: image == nil)
                chrome(m)
                bottomLayer(m)
                inspectorLayer(m)
                pageLayer(m)
                toastLayer(m)
                guideLayer(m)
                connectorLayer(m)
            }
            .coordinateSpace(.named(WaveSpace.name))
            .onWaveAnchors { [routeMemory] in routeMemory.anchors = $0 }
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .ignoresSafeArea()
        }
        .animation(.easeOut(duration: 0.2), value: canvas.zoom.isOffFit)
    }

    private var editingCanvas: some View {
        layout
            .onChange(of: voice.spoken) { refreshSteps() }
            .onChange(of: canvas.revision) {
                steps.selectedID = nil
                if canvas.isDrawing {
                    stepsStale = true
                } else {
                    refreshAfterStroke()
                }
            }
            .onChange(of: elements) { syncMarks() }
            .onChange(of: demo.t3?.delivery.phase) { _ = saveReview() }
            .onChange(of: steps.revision) {
                saveTask?.cancel()
                if demo.image != nil && !closing {
                    saveTask = Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        if !Task.isCancelled { saveReview() }
                    }
                }
                syncMarks()
                if steps.steps.isEmpty { leavePreview() }
            }
            .onChange(of: steps.selectedID) { applyHighlight() }
            .onChange(of: voiceActive) { _, active in
                if active {
                    canvas.setTools(false)
                    leavePreview()
                }
            }
            .onChange(of: activeVoice.phase) { _, phase in
                listenStart = phase == .listening ? (listenStart ?? Date()) : nil
            }
            .onChange(of: canvas.isDrawing) { _, drawing in
                if drawing {
                    leavePreview()
                } else if stepsStale {
                    refreshAfterStroke()
                }
            }
    }

    private var observed: some View {
        editingCanvas
            .onChange(of: voice.phase) { old, new in
                announcePencil(from: old, to: new)
                canvas.ownsPencilTap = pencilAction == .record && new != .unavailable
            }
            .onChange(of: resay.phase) { _, phase in
                if phase == .idle, resayingID != nil, !resayFinishing { resayingID = nil }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    typeInstead = false
                } else if phase == .inactive {
                    saveReview()
                    Task { _ = await finishInput() }
                }
            }
            .onChange(of: pencilAction) { _, action in
                canvas.ownsPencilTap = action == .record && voice.phase != .unavailable
            }
            .onDisappear {
                #if DEBUG
                Trace.end("send")
                #endif
                canvas.onPencilTap = nil
                canvas.onPencilSqueeze = nil
                canvas.onTapPage = nil
                canvas.onBeginDrawing = nil
                toastTask?.cancel()
                penSuppressTask?.cancel()
                armTask?.cancel()
                saveTask?.cancel()
                guard closing || demo.image == nil else { return }
                voice.discard()
                resay.discard()
            }
    }

    var body: some View {
        observed
            .preferredColorScheme(.dark)
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .alert("Couldn’t save this review", isPresented: $saveFailed) {
                Button("Retry") { saveReview() }
                Button("Keep editing", role: .cancel) {}
            } message: { Text("Check the space on your iPad. Your review is still open.") }
            .alert(
                "Couldn\u{2019}t send",
                isPresented: Binding(get: { sendError != nil }, set: { if !$0 { sendError = nil } })
            ) {
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text(sendError ?? "")
            }
            .alert(
                voiceAlert?.title ?? "",
                isPresented: Binding(
                    get: { voiceAlert != nil },
                    set: { if !$0 { voice.alert = nil; resay.alert = nil } }
                ),
                presenting: voiceAlert
            ) { alert in
                Button("Type instead") { typeInstead = true }
                if case .permission = alert {
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    Button("Not now", role: .cancel) {}
                } else {
                    Button("OK", role: .cancel) {}
                }
            } message: { alert in
                Text(alert.message)
            }
            .task {
                Haptics.prepare()
                #if DEBUG
                Trace.end("open chrome")
                let meter = FrameMeter()
                meter.start()
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    meter.stop("open frames")
                }
                #endif
                canvas.onBeginDrawing = { [steps] in steps.selectedID = nil }
                canvas.onTapPage = { [steps, $previewing, $sending] id in
                    guard !$previewing.wrappedValue, !$sending.wrappedValue else { return }
                    steps.selectedID = id
                    if id != nil { Haptics.selection() }
                }
                canvas.ownsPencilTap = pencilAction == .record && voice.phase != .unavailable
                canvas.onPencilTap = { pencilTap() }
                canvas.onPencilSqueeze = { pencilSqueeze() }
                guard image == nil else { return }
                await loadImage()
                #if DEBUG
                debugVoice()
                debugPencilTap()
                debugPencilSqueeze()
                debugScrollMode()
                if demo.recovery == nil { await autoSend() }
                #endif
            }
    }

    private func chrome(_ m: PadMetrics) -> some View {
        let compactTop: CGFloat = m.landscape ? 11 : 7
        let wide = m.size.width >= 780
        return HStack(spacing: 12) {
            HStack(spacing: Space.s12) {
                backButton
                ReviewHeader(item: item, link: headerLink, showMeta: m.landscape, showOrigin: m.slimDock || item.agent != nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !item.isDone && !previewing {
                tools(m)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: canvas.activeTool)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: canvas.inputMode)
                    .fixedSize()
                    .padding(.horizontal, 5)
                    .frame(height: 54)
                    .background(WaveInk.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(WaveInk.text.opacity(0.12)))
                if wide {
                    HStack(spacing: 14) {
                        HStack(spacing: 0) {
                            toolButton("arrow.uturn.backward", active: false, label: "Undo", action: undo)
                                .disabled(!canvas.canUndo || sending)
                                .opacity(canvas.canUndo ? 1 : 0.35)
                            toolButton("arrow.uturn.forward", active: false, label: "Redo", action: redo)
                                .disabled(!canvas.canRedo || sending)
                                .opacity(canvas.canRedo ? 1 : 0.35)
                        }
                        .padding(4).background(WaveInk.surface, in: Capsule())
                        if m.landscape && m.size.width >= 870 && m.size.height >= 620 {
                            toolButton("sidebar.right", active: collapsed, label: collapsed ? "Show inspector" : "Hide inspector") {
                                Haptics.selection()
                                collapsed.toggle()
                            }
                            .padding(4).background(WaveInk.surface, in: Circle())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .padding(.leading, m.contentLeft - 5)
        .padding(.trailing, m.chromeRight)
        .padding(.top, compactTop + m.safe.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var backButton: some View {
        Button { closeReview() } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WaveInk.text)
                .frame(width: 44, height: 44)
                .background(WaveInk.surface, in: Circle())
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel("Back")
    }

    private func tools(_ m: PadMetrics) -> some View {
        let enabled = image != nil && !sending
        let drawing = canvas.inputMode == .draw
        return HStack(spacing: 2) {
            if canScrollWithPencil {
                Button {
                    Haptics.selection()
                    canvas.setInputMode(InputMode.tap(mode: canvas.inputMode, control: .hand).mode)
                } label: {
                    toolGlyph("hand.draw", active: !drawing)
                }
                .buttonStyle(ChromePressStyle())
                .disabled(!enabled)
                .accessibilityLabel("Scroll with Pencil")
                .accessibilityHint("Pencil scrolls the page and does not draw")
                .accessibilityAddTraits(!drawing ? .isSelected : [])
            }
            Button {
                if suppressPenTap {
                    suppressPenTap = false
                    penSuppressTask?.cancel()
                    penSuppressTask = nil
                    return
                }
                let next = InputMode.tap(mode: canvas.inputMode, control: .tool)
                canvas.setInputMode(next.mode)
                guard next.opensPalette else {
                    canvas.select(.pen)
                    return
                }
                if canvas.activeTool == .pen { canvas.setTools(!canvas.toolsVisible) } else { canvas.select(.pen) }
            } label: {
                toolGlyph("applepencil.tip", active: drawing && canvas.activeTool == .pen, tint: WaveInk.accent)
            }
            .buttonStyle(ChromePressStyle())
            .disabled(!enabled)
            .accessibilityLabel("Pen")
            .accessibilityHint(drawing && canvas.activeTool == .pen ? "Tap again for the palette" : "")
            .accessibilityAddTraits(drawing && canvas.activeTool == .pen ? .isSelected : [])
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.5)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        guard canScrollWithPencil, enabled, !penHoldTriggered else { return }
                        if case .second(true, _) = value {
                            penHoldTriggered = true
                            penSuppressTask?.cancel()
                            penSuppressTask = nil
                            suppressPenTap = true
                            togglePencilScroll()
                        }
                    }
                    .onEnded { _ in
                        penHoldTriggered = false
                        guard suppressPenTap else { return }
                        penSuppressTask?.cancel()
                        penSuppressTask = Task {
                            try? await Task.sleep(for: .milliseconds(250))
                            guard !Task.isCancelled else { return }
                            suppressPenTap = false
                            penSuppressTask = nil
                        }
                    }
            )
            .accessibilityActions {
                if canScrollWithPencil {
                    Button(drawing ? "Scroll with Pencil" : "Draw with Pencil") { togglePencilScroll() }
                }
            }
            if m.size.width >= 640 {
                toolButton("highlighter", active: drawing && canvas.activeTool == .highlighter, label: "Highlighter") {
                    Haptics.selection()
                    let wasDrawing = canvas.inputMode == .draw
                    canvas.setInputMode(InputMode.tap(mode: canvas.inputMode, control: .tool).mode)
                    canvas.select(wasDrawing && canvas.activeTool == .highlighter ? .pen : .highlighter)
                }
                .disabled(!enabled)
                toolButton("eraser", active: drawing && canvas.activeTool == .eraser, label: "Eraser") {
                    Haptics.selection()
                    let wasDrawing = canvas.inputMode == .draw
                    canvas.setInputMode(InputMode.tap(mode: canvas.inputMode, control: .tool).mode)
                    canvas.select(wasDrawing && canvas.activeTool == .eraser ? .pen : .eraser)
                }
                .disabled(!enabled)
            }
            if m.size.width >= 780 {
                if voice.phase != .unavailable && !typeInstead {
                    Divider().frame(height: 24).padding(.horizontal, 7)
                    Button(action: tapPill) {
                        RoundedRectangle(cornerRadius: voiceActive ? 4 : 16)
                            .fill(WaveInk.vermilion)
                            .frame(width: voiceActive ? 18 : 27, height: voiceActive ? 18 : 27)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(WaveInk.secondary.opacity(0.6)))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(ChromePressStyle())
                    .accessibilityLabel(voiceActive ? "Stop voice" : "Start voice")
                    .disabled(!enabled)
                }
            } else {
                Menu {
                    if voice.phase != .unavailable {
                        Button(voiceActive ? "Stop recording" : "Record voice note", systemImage: "waveform") {
                            typeInstead = false
                            tapPill()
                        }
                    }
                    Button { redo() } label: {
                        Label { Text("Redo") } icon: { Image.icon("arrow.uturn.forward") }
                    }
                    .disabled(!canvas.canRedo)
                } label: {
                    toolGlyph("arrow.uturn.backward", active: false)
                        .opacity(canvas.canUndo ? 1 : 0.45)
                } primaryAction: {
                    undo()
                }
                .buttonStyle(ChromePressStyle())
                .accessibilityLabel("Undo")
                .disabled(sending || (!canvas.canUndo && !canvas.canRedo && voice.phase == .unavailable))
            }
        }
    }

    private var canScrollWithPencil: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private func togglePencilScroll() {
        Haptics.selection()
        canvas.setInputMode(InputMode.tap(mode: canvas.inputMode, control: .penHold).mode)
    }

    private func toolGlyph(_ symbol: String, active: Bool, tint: Color? = nil) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(active ? WaveInk.background : (tint ?? WaveInk.text))
            .frame(width: 40, height: 40)
            .background {
                if active {
                    if reduceMotion || symbol == "sidebar.right" {
                        Circle().fill(WaveInk.text)
                    } else {
                        Circle().fill(WaveInk.text).matchedGeometryEffect(id: "tool", in: toolSelection)
                    }
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: active)
    }

    private func toolButton(_ symbol: String, active: Bool, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { toolGlyph(symbol, active: active) }
            .buttonStyle(ChromePressStyle())
            .accessibilityLabel(label)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func bottomLayer(_ m: PadMetrics) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if image != nil, canvas.zoom.isOffFit {
                let liftFit = m.phone && stepToast != nil
                Button {
                    canvas.zoom.followPaused = true
                    canvas.zoom.fit()
                } label: {
                    Label { Text("Fit") } icon: { Image.icon("arrow.down.right.and.arrow.up.left") }
                        .padFont(.label)
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, Space.s12)
                        .frame(minHeight: 36)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: Line.border))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ChromePressStyle())
                .accessibilityLabel("Fit to screen")
                .padding(.leading, m.contentLeft)
                .padding(.bottom, (liftFit ? 82 : 16) + m.dockBottom)
                .animation(.easeOut(duration: 0.2), value: liftFit)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var guideStage: TryItGuide.Stage? {
        guard demo.guided, image != nil, !sending, !previewing else { return nil }
        switch voice.phase {
        case .preparing, .listening:
            return canvas.hasDrawing && !canvas.isDrawing ? .stop : .circle
        case .unavailable:
            return canvas.hasDrawing && !canvas.isDrawing ? .send : .draw
        default:
            if !steps.steps.isEmpty { return .send }
            return AVAudioApplication.shared.recordPermission == .denied ? .draw : .talk
        }
    }

    @ViewBuilder
    private func guideLayer(_ m: PadMetrics) -> some View {
        if let stage = guideStage {
            TryItGuide(stage: stage, tap: { tapPill() }, skip: demo.close)
                .padding(.top, m.clipTop + Space.s12)
                .padding(.leading, m.clipLeft)
                .padding(.horizontal, Space.s16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(.opacity)
        }
    }

    private func pageLayer(_ m: PadMetrics) -> some View {
        ZStack {
            if let page = canvas.visiblePage, let pages = item.pages {
                Text("\(page) / \(pages)")
                    .padFont(.meta)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Space.s12)
                    .padding(.vertical, Space.s4)
                    .background(Theme.surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.separator, lineWidth: Line.border))
                    .transition(.opacity)
                    .accessibilityLabel("Page \(page) of \(pages)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.top, m.clipTop + Space.s8)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.2), value: canvas.visiblePage == nil)
    }

    private func toastLayer(_ m: PadMetrics) -> some View {
        ZStack {
            if let toast = stepToast {
                ToastView(toast: toast)
                    .id(toast.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, 72 + m.dockBottom)
        .animation(.easeOut(duration: 0.2), value: stepToast)
    }

    private static func openableLink(_ raw: String) -> URL? {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased() else { return nil }
        return ["https", "http", "t3"].contains(scheme) ? url : nil
    }

    @ViewBuilder
    private func content(_ m: PadMetrics) -> some View {
        if let image {
            let inset = m.pageInset
            CanvasView(
                image: image,
                model: canvas,
                interactive: !item.isDone,
                previewing: previewing,
                original: previewing && original,
                fit: UIEdgeInsets(top: inset.top - m.clipTop, left: m.contentLeft - m.clipLeft, bottom: inset.bottom - m.clipBottom, right: inset.right - m.clipRight),
                top: m.clipTop,
                document: item.isDocument,
                pages: item.pages
            )
            .frame(width: m.canvasWidth, height: m.size.height - m.clipTop - m.clipBottom)
            .offset(x: m.clipLeft, y: m.clipTop)
            .transition(.opacity)
        } else if let loadError {
            VStack(spacing: Space.s12) {
                Text("Couldn\u{2019}t load the image")
                    .padFont(.display)
                    .foregroundStyle(Theme.text)
                Text(loadError)
                    .padFont(.note)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("Try again") { Task { await loadImage() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.top, Space.s8)
            }
            .padding(Space.s32)
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let document = item.isDocument
            SkeletonBlock(radius: Radius.block, fill: Theme.surfaceSunken)
                .aspectRatio(document ? DocumentSheet.width / DocumentSheet.height : max(0.2, item.imageSize.w / max(1, item.imageSize.h)), contentMode: .fit)
                .shadow(color: Theme.shadow.opacity(document ? 0 : Double(Theme.pageLiftOpacity(dark: colorScheme == .dark))), radius: 22, y: 18)
                .padding(EdgeInsets(top: m.pageInset.top, leading: m.pageInset.left, bottom: m.pageInset.bottom, trailing: m.pageInset.right))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: document ? .top : .center)
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Loading page")
        }
    }

    private var keptSpoken: [SpokenSegment] {
        if dropped.isEmpty && droppingFrom == nil { return voice.spoken }
        return voice.spoken.filter { segment in
            !dropped.contains(segment) && !(droppingFrom.map { segment.start >= $0 } ?? false)
        }
    }

    private var keptSpeech: [SpeechSegment]? {
        let wire = keptSpoken.sorted { $0.start < $1.start }.map(\.wire)
        return wire.isEmpty ? nil : wire
    }

    private var move: WaveMove? { WaveMove.match(steps.steps, targets: targets) }

    private var focusStep: Step? {
        if voiceActive, let id = resayingID ?? takeTarget, let step = steps.steps.first(where: { $0.id == id }) {
            return step
        }
        if let id = steps.selectedID, let step = steps.steps.first(where: { $0.id == id }) { return step }
        return steps.steps.last
    }

    private var inspectorMode: WaveReviewInspector.Mode {
        if item.isDone { return .done }
        switch activeVoice.phase {
        case .preparing: return .preparing
        case .listening: return .recording(since: listenStart)
        default: return previewing ? .preview : .editing
        }
    }

    private var inspectorPhrase: WaveReviewInspector.Phrase {
        if voiceActive {
            let tail = activeVoice.transcriptTail
            let caption = resayingID == nil ? "Voice" : "Replacing words"
            return .init(caption: caption, lines: [], settled: tail.settled, volatile: tail.volatile, live: true)
        }
        if let step = focusStep {
            return .init(
                caption: targets[step.id]?.label ?? (step.kind == .mark ? "On the page" : "Voice note"),
                lines: step.words.isEmpty ? ["Marked area"] : step.words
            )
        }
        return .init(caption: "", lines: [], placeholder: T3ReviewCopy.idleHint(note: item.note, fromThread: item.project == T3ReviewCopy.threadOrigin))
    }

    private var inspectorSummary: [WaveReviewInspector.Summary] {
        steps.steps.map { step in
            let words = step.words.joined(separator: " ")
            let fallback = targets[step.id]?.label ?? (step.kind == .mark ? "Marked area" : "Voice note")
            return .init(id: step.id, text: words.isEmpty ? fallback : words, mark: step.kind == .mark, words: words)
        }
    }

    @ViewBuilder
    private func inspectorLayer(_ m: PadMetrics) -> some View {
        let inspector = WaveReviewInspector(
            placement: m.sideInspector ? .side : (m.slimDock ? .dock : .panel(compact: m.size.width < 700)),
            mode: inspectorMode,
            agent: item.agent,
            origin: item.originLabel,
            local: demo.image != nil,
            sample: demo.image == nil,
            phrase: inspectorPhrase,
            move: voiceActive ? nil : move,
            original: $original,
            swap: {
                guard let move else { return }
                steps.setLines([move.reversed.sentence], for: move.owner)
                select(move.source.id)
            },
            meter: voiceActive ? activeVoice.meter : nil,
            voiceAvailable: voiceActive || (voice.phase != .unavailable && !typeInstead),
            enabled: image != nil && !sending && !item.isDone,
            hasTarget: focusStep?.kind == .mark,
            canUndo: canvas.canUndo && !sending && !item.isDone,
            summary: inspectorSummary,
            focused: focusStep?.id,
            select: select,
            change: { id, words in
                let owner = move?.owner ?? id
                steps.setLines([words], for: owner)
                select(owner)
            },
            resay: toggleResay,
            remove: deleteStep,
            sending: sending,
            sendArmed: sendArmed,
            record: { tapPill() },
            cancel: { Task { await cancelTake() } },
            preview: { Task { await enterPreview() } },
            edit: { leavePreview() },
            send: { sendFromPreview() },
            undo: { undo() },
            onWave: { rect in if routeMemory.wave != rect { routeMemory.wave = rect } },
            t3: demo.t3,
            addWords: { words in
                let now = Date()
                voice.inject([SpokenSegment(text: words, start: now, end: now)])
                refreshSteps()
            },
            sendT3: { sendFromPreview(toT3: true) }
        )
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: inspectorMode)
        if m.sideInspector {
            inspector
                .frame(width: m.inspectorWidth - m.safe.trailing)
                .frame(maxHeight: .infinity)
                .padding(.top, m.clipTop)
                .padding(.bottom, m.safe.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.trailing, m.safe.trailing)
        } else {
            inspector
                .frame(maxWidth: m.slimDock ? 780 : .infinity)
                .frame(height: m.panelHeight - m.safe.bottom)
                .background(m.slimDock ? WaveInk.surface : Color.clear, in: Capsule())
                .padding(.leading, m.safe.leading)
                .padding(.trailing, m.safe.trailing)
                .padding(.bottom, m.safe.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    @ViewBuilder
    private func connectorLayer(_ m: PadMetrics) -> some View {
        ZStack {
            if let points = connectorPoints(m) {
                WaveConnector(points: points, color: WaveInk.accent)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func connectorPoints(_ m: PadMetrics) -> [CGPoint]? {
        routeMemory.hold(connectorSample(m), active: voiceActive)
    }

    private func connectorSample(_ m: PadMetrics) -> WaveRouteMemory.Sample {
        let phrase = inspectorPhrase
        guard !m.slimDock, !previewing, phrase.live || !phrase.lines.isEmpty,
              image != nil, !canvas.isDrawing,
              let step = focusStep, step.kind == .mark,
              let edge = canvas.markEdges[step.id],
              voiceActive || move.map({ $0.source.id == step.id || $0.destination.id == step.id }) ?? true
        else { return .init() }
        let page = m.canvasRect
        let x = page.minX + edge.x + 5
        let y = edge.y
        guard page.insetBy(dx: 4, dy: 8).contains(CGPoint(x: x, y: y)) else { return .init() }
        let target = CGPoint(x: x, y: y)
        let owner = WaveRouteMemory.Owner(mark: step.id, caption: phrase.caption, lines: phrase.lines)
        var sample = WaveRouteMemory.Sample(
            owner: owner,
            target: target,
            avoid: [routeMemory.wave],
            bounds: CGRect(origin: .zero, size: m.size).insetBy(dx: 2, dy: 2),
            layout: page
        )
        guard let anchor = routeMemory.anchors.rect(for: owner) else {
            sample.anchorMissing = true
            return sample
        }
        if m.sideInspector {
            sample.route = WaveRoute.side(
                target: target, gutter: page.maxX + 5,
                phrase: CGPoint(x: anchor.minX, y: anchor.midY),
                avoiding: sample.avoid,
                bounds: sample.bounds
            )
        } else {
            sample.route = WaveRoute.panel(
                target: target,
                phrase: CGPoint(x: anchor.maxX, y: anchor.midY),
                avoiding: sample.avoid,
                bounds: sample.bounds
            )
        }
        return sample
    }

    private func cancelTake() async {
        if resayingID != nil {
            resayFinishing = true
            await resay.stop(haptic: false)
            resay.discard()
            resayingID = nil
            resayFinishing = false
            Haptics.light()
            return
        }
        let start = takeStart ?? Date()
        droppingFrom = start
        await voice.stop(haptic: false)
        dropped.formUnion(voice.spoken.filter { $0.start >= start })
        droppingFrom = nil
        takeStart = nil
        refreshSteps()
        Haptics.light()
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement("Take dropped. Ink kept.").post()
        }
    }

    private func enterPreview() async {
        guard !item.isDone, image != nil, !sending else { return }
        canvas.setTools(false)
        if voice.phase == .preparing || voice.phase == .listening { await voice.stop(haptic: false) }
        if let id = resayingID { await finishResay(id) }
        refreshSteps()
        guard !steps.steps.isEmpty else { return }
        if let move, steps.lines(for: move.owner) != [move.sentence] {
            steps.setLines([move.sentence], for: move.owner)
        }
        original = false
        sendArmed = false
        previewing = true
        Haptics.selection()
        armTask?.cancel()
        armTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, previewing else { return }
            sendArmed = true
        }
    }

    private func leavePreview() {
        armTask?.cancel()
        armTask = nil
        sendArmed = false
        if previewing { previewing = false }
    }

    private func sendFromPreview(toT3: Bool = false) {
        guard previewing, sendArmed, !sending, !steps.steps.isEmpty else { return }
        let destination = toT3 ? demo.t3 : nil
        if toT3 { guard destination?.beginPreparation() == true else { return } }
        Task {
            defer { destination?.delivery.endPreparation() }
            await send(destination: destination)
        }
    }

    private func undo() {
        guard canvas.canUndo else { return }
        Haptics.light()
        canvas.undo()
    }

    private func redo() {
        guard canvas.canRedo else { return }
        Haptics.light()
        canvas.redo()
    }

    private func refreshAfterStroke() {
        stepsStale = false
        refreshSteps()
        #if DEBUG
        DispatchQueue.main.async { Trace.end("stroke", "steps=\(steps.steps.count)") }
        #endif
    }

    private func refreshSteps() {
        guard !item.isDone else { return }
        steps.update(drawing: canvas.canvas.drawing, speech: keptSpoken)
    }

    private func syncMarks() {
        let marks = steps.steps.compactMap { step in step.rect.map { (id: step.id, rect: $0) } }
        canvas.setMarks(marks, immediate: item.isDone)
        guard !elements.isEmpty else { targets = [:]; return }
        let scale = CanvasLayout.scale(forPixelWidth: item.imageSize.w)
        targets = Dictionary(uniqueKeysWithValues: marks.compactMap { mark in
            PageElement.match(mark.rect, scale: scale, in: elements).map { (mark.id, $0) }
        })
    }

    private func tapPill() {
        if let id = resayingID {
            Task { await finishResay(id) }
            return
        }
        if voice.phase == .idle {
            if let selected = steps.selectedID {
                toggleResay(selected)
                return
            }
            takeTarget = focusStep?.id
            takeStart = Date()
        }
        voice.toggle()
    }

    private func pencilSqueeze() {
        guard !item.isDone, image != nil, !sending, !previewing else { return }
        guard canScrollWithPencil else { return }
        togglePencilScroll()
        UIAccessibility.post(notification: .announcement, argument: canvas.inputMode == .draw ? "Draw with Pencil" : "Scroll with Pencil")
    }

    private func pencilTap() {
        guard !item.isDone, image != nil, !sending, !previewing else { return }
        switch PencilRouting.action(setting: pencilAction, voiceAvailable: voice.phase != .unavailable, toolsVisible: canvas.toolsVisible) {
        case .voice:
            pencilAnnounce = true
            tapPill()
        case .system: canvas.runPreferredTapAction()
        case .ignore: break
        }
    }

    private func announcePencil(from old: VoicePhase, to new: VoicePhase) {
        guard pencilAnnounce, new != .preparing else { return }
        pencilAnnounce = false
        guard UIAccessibility.isVoiceOverRunning else { return }
        if new == .listening {
            AccessibilityNotification.Announcement("Recording voice notes").post()
        } else if old == .listening {
            AccessibilityNotification.Announcement("Stopped").post()
        }
    }

    private func select(_ id: UUID?) {
        guard !voiceActive, !sending else { return }
        leavePreview()
        steps.selectedID = id
        Haptics.selection()
    }

    private func applyHighlight() {
        guard let id = steps.selectedID, let step = steps.steps.first(where: { $0.id == id }), step.rect != nil else {
            canvas.clearHighlight()
            return
        }
        let all = steps.drawing.strokes
        let chosen = Set(step.strokeIndexes)
        canvas.showHighlight(
            selected: step.strokeIndexes.map { all[$0] },
            others: all.indices.filter { !chosen.contains($0) }.map { all[$0] }
        )
    }

    private func deleteStep(_ id: UUID) {
        guard let step = steps.steps.first(where: { $0.id == id }) else { return }
        steps.selectedID = nil
        steps.dismiss(step)
        switch step.kind {
        case .mark:
            canvas.replaceDrawing(steps.drawing(without: step), actionName: CanvasModel.deleteActionName)
            showStepToast("Mark removed") { [canvas] in
                if canvas.canUndoDeletion { canvas.undo() }
            }
        case .voice:
            showStepToast("Voice note removed") { [steps] in
                steps.restore(step)
            }
        }
        Haptics.light()
    }

    private func showStepToast(_ message: String, undo: @escaping @MainActor () -> Void) {
        present(Toast(message: message, actionTitle: "Undo") {
            undo()
            stepToast = nil
            Haptics.light()
        }, for: 4)
        AccessibilityNotification.Announcement("\(message). Undo available.").post()
    }

    private func present(_ toast: Toast, for seconds: Double) {
        toastTask?.cancel()
        stepToast = toast
        toastTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            stepToast = nil
        }
    }

    private func toggleResay(_ id: UUID) {
        if resayingID == id {
            Task { await finishResay(id) }
        } else if resayingID == nil, voice.phase == .preparing || voice.phase == .listening {
            tapPill()
        } else if resayingID == nil, voice.phase == .idle {
            canvas.setTools(false)
            resayingID = id
            resay.toggle()
        }
    }

    private func finishResay(_ id: UUID) async {
        resayFinishing = true
        await resay.stop()
        let lines = resay.spoken.sorted { $0.start < $1.start }.map(\.text)
        resay.discard()
        resayingID = nil
        resayFinishing = false
        if !lines.isEmpty { steps.setLines(lines, for: id) }
    }

    private func loadImage() async {
        loadError = nil
        guard let sample = demo.image ?? SampleReview.image() else {
            loadError = "The sample image is missing."
            return
        }
        if demo.image == nil {
            elements = SampleReview.elements
        }
        show(demo.image ?? Composer.normalized(sample))
    }

    private func show(_ loaded: UIImage) {
        image = loaded
        steps.configure(pixelWidth: loaded.size.width)
        if let saved = demo.recovery {
            steps.restore(saved.record, drawing: saved.drawing)
            voice.inject(steps.spokenSegments)
            canvas.canvas.drawing = saved.drawing
            canvas.refresh()
            syncMarks()
        }
    }

    private func closeReview() {
        guard !closing, !sending else { return }
        guard demo.image != nil else { demo.close(); return }
        closing = true
        saveTask?.cancel()
        Task {
            if await finishInput() { demo.close() } else { closing = false }
        }
    }

    @discardableResult
    private func finishInput() async -> Bool {
        await voice.stop(haptic: false)
        if let id = resayingID { await finishResay(id) }
        refreshSteps()
        return saveReview()
    }

    @discardableResult
    private func saveReview(pending: Bool = false) -> Bool {
        guard let image = demo.image, let model = demo.t3, let id = UUID(uuidString: item.id),
              !steps.steps.isEmpty else { return true }
        if app.library.entries.contains(where: { $0.id == id && $0.status == .sent }) { return true }
        let status: SavedReview.Status
        switch model.delivery.phase {
        case .uploading, .delivering, .uncertain: status = .checking
        case .idle, .failed: status = pending ? .checking : .draft
        default: status = .sent
        }
        do {
            let entry = SavedReview(id: id, title: item.title, modified: Date(), destination: model.destination,
                environment: app.t3.environmentId ?? demo.recovery?.entry.environment, thread: model.threadId,
                source: model.source, nonce: model.delivery.nonce, status: status,
                words: steps.steps.flatMap(\.words), ink: canvas.canvas.drawing.dataRepresentation(),
                record: try JSONEncoder().encode(steps.record()))
            try app.library.save(entry, image: image)
            return true
        } catch {
            saveFailed = true
            return false
        }
    }

    private func send(destination: T3SendModel? = nil) async {
        guard let image, !sending else { return }
        #if DEBUG
        Trace.begin("send")
        #endif
        sending = true
        defer { sending = false }
        do {
            canvas.setTools(false)
            await voice.stop(haptic: false)
            if let id = resayingID { await finishResay(id) }
            refreshSteps()
            #if DEBUG
            Trace.begin("compose")
            #endif
            let drawing = canvas.canvas.drawing
            let speech = keptSpeech
            let plan = steps.plan()
            let filled = await Handwriting.fill(plan, drawing: drawing)
            let body = try await Task.detached(priority: .userInitiated) {
                try Composer.body(image: image, drawing: drawing, speech: speech, plan: filled)
            }.value
            #if DEBUG
            Trace.end("compose")
            #endif

            #if DEBUG
            if let json = try? JSONEncoder().encode(body.speech) {
                Logger(subsystem: "dev.tevci.redline", category: "voice").debug("speech: \(String(decoding: json, as: UTF8.self))")
            }
            if let json = try? JSONEncoder().encode(body.steps) {
                Logger(subsystem: "dev.tevci.redline", category: "voice").debug("steps: \(String(decoding: json, as: UTF8.self))")
            }
            #endif
            if let destination {
                Haptics.selection()
                guard saveReview(pending: true) else { return }
                await destination.sendPrepared(body)
            } else {
                Haptics.success()
                demo.send(body)
            }
        } catch {
            Haptics.error()
            sendError = Plain.message(error)
        }
    }

    #if DEBUG
    private func debugVoice() {
        switch app.debugVoice {
        case "idle": voice.debugShow(.idle)
        case "preparing": voice.debugShow(.preparing)
        case "listening":
            voice.debugShow(.listening, settled: "Make the header calmer and", volatile: "drop the second")
        default: break
        }
    }

    private func debugScrollMode() {
        guard app.debugScrollMode, canScrollWithPencil else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            canvas.setInputMode(.scroll)
        }
    }

    private func debugPencilSqueeze() {
        guard app.debugPencilSqueeze else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            pencilSqueeze()
        }
    }

    private func debugPencilTap() {
        guard app.debugPencilTap else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            if VoiceNotes.isSupported || pencilAction == .system {
                pencilTap()
            } else {
                voice.debugShow(.listening, settled: "Make the header calmer and", volatile: "drop the second")
            }
        }
    }

    private func autoSend() async {
        guard app.debugAutoSend || app.debugStrokes > 0 || app.debugWaves, !item.isDone, let image else { return }
        let size = CanvasLayout.imageSize(pixels: image.size)
        func stroke(_ points: [CGPoint], at created: Date) -> PKStroke {
            let controls = points.enumerated().map { i, point in
                PKStrokePoint(
                    location: point,
                    timeOffset: Double(i) * 0.03,
                    size: CGSize(width: 4, height: 4),
                    opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
                )
            }
            let path = PKStrokePath(controlPoints: controls, creationDate: created)
            return PKStroke(ink: PKInk(.pen, color: Theme.light(Theme.accentUI)), path: path)
        }
        func line(_ a: CGPoint, _ b: CGPoint, at created: Date) -> PKStroke {
            stroke((0...20).map { i in
                let t = CGFloat(i) / 20
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }, at: created)
        }
        func ellipse(center: CGPoint, rx: CGFloat, ry: CGFloat, at created: Date) -> PKStroke {
            stroke((0...48).map { i in
                let t = CGFloat(i) / 48 * 2 * .pi * 1.05
                return CGPoint(x: center.x + rx * cos(t), y: center.y + ry * sin(t))
            }, at: created)
        }
        guard canvas.canvas.drawing.strokes.isEmpty else { return }
        try? await Task.sleep(for: .seconds(1))
        let now = Date()
        let first = now.addingTimeInterval(-4)
        let last = now.addingTimeInterval(1)
        func say(_ text: String, at start: Date, for length: TimeInterval = 1.5) -> SpokenSegment {
            SpokenSegment(text: text, start: start, end: start.addingTimeInterval(length))
        }
        if app.debugStrokes == 0 && !app.debugWaves { voice.inject([
            say("Start with the header, it feels heavy", at: first.addingTimeInterval(-10)),
            say("Make this line much thicker", at: first.addingTimeInterval(-0.5), for: 2),
            say("And move this note to the left", at: now.addingTimeInterval(-0.5), for: 2),
            say("Then check the spacing on mobile", at: last.addingTimeInterval(5)),
            say("and keep the footer as it is", at: last.addingTimeInterval(8.5)),
        ]) }
        if app.debugWaves, T3DebugLoop.enabled {
            voice.inject([say("Move this above that", at: first.addingTimeInterval(1.5), for: 3)])
            let marks = T3DebugLoop.marks(in: size)
            canvas.canvas.drawing = PKDrawing(strokes: [
                ellipse(center: CGPoint(x: marks.circle.midX, y: marks.circle.midY), rx: marks.circle.width / 2, ry: marks.circle.height / 2, at: first),
                line(marks.under.0, marks.under.1, at: now),
            ])
        } else if app.debugWaves {
            voice.inject([say("Move this above that", at: first.addingTimeInterval(1.5), for: 3)])
            canvas.canvas.drawing = PKDrawing(strokes: [
                ellipse(center: CGPoint(x: size.width * 0.74, y: size.height * 0.584), rx: size.width * 0.207, ry: size.height * 0.034, at: first),
                line(CGPoint(x: size.width * 0.60, y: size.height * 0.416), CGPoint(x: size.width * 0.79, y: size.height * 0.416), at: now),
            ])
        } else if app.debugStrokes > 0 {
            let stress = StressFixture.make(count: app.debugStrokes, size: size, end: now) { stroke($0, at: $1) }
            voice.inject(stress.speech)
            canvas.canvas.drawing = PKDrawing(strokes: stress.strokes)
        } else if app.debugVoiceOnly {
            canvas.canvas.drawing = PKDrawing()
        } else if T3DebugLoop.enabled {
            let marks = T3DebugLoop.separateMarks(in: size)
            let x = marks.cross
            canvas.canvas.drawing = PKDrawing(strokes: [
                ellipse(center: CGPoint(x: marks.circle.midX, y: marks.circle.midY), rx: marks.circle.width / 2, ry: marks.circle.height / 2, at: first),
                line(CGPoint(x: x.minX, y: x.minY), CGPoint(x: x.maxX, y: x.maxY), at: now),
                line(CGPoint(x: x.maxX, y: x.minY), CGPoint(x: x.minX, y: x.maxY), at: now.addingTimeInterval(1)),
            ])
        } else {
            canvas.canvas.drawing = PKDrawing(strokes: [
                ellipse(center: CGPoint(x: size.width * 0.27, y: size.height * 0.4), rx: size.width * 0.22, ry: size.height * 0.11, at: first),
                line(CGPoint(x: size.width * 0.58, y: size.height * 0.62), CGPoint(x: size.width * 0.9, y: size.height * 0.72), at: now),
                line(CGPoint(x: size.width * 0.9, y: size.height * 0.62), CGPoint(x: size.width * 0.58, y: size.height * 0.72), at: now.addingTimeInterval(1)),
            ])
        }
        canvas.refresh()
        if app.debugTools { canvas.setTools(true) }
        if app.debugHighlight > 0 {
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                refreshSteps()
                if app.debugHighlight <= steps.steps.count { steps.selectedID = steps.steps[app.debugHighlight - 1].id }
            }
        }
        if !app.debugAutoSend { return }
        try? await Task.sleep(for: .seconds(app.debugAutoSendDelay > 0 ? app.debugAutoSendDelay : 2))
        if app.debugDrawOnly {
            refreshSteps()
            return
        }
        await send()
    }
    #endif
}
