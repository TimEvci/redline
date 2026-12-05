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
    }

    let item: Item
    var demo: Demo?

    @Environment(AppModel.self) private var app
    @State private var canvas = CanvasModel()
    @State private var steps: StepsModel
    @State private var replay = ReplayModel()
    @State private var image: UIImage?
    @State private var loadError: String?
    @State private var sending = false
    @State private var sent = false
    @State private var sendError: String?
    @State private var sendGone = false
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
    @State private var timelineAway = false
    @State private var returnTask: Task<Void, Never>?
    @State private var pencilAnnounce = false
    @State private var measuredCardID: UUID?
    @State private var measuredCardWidth: CGFloat = 0
    @State private var zoomedStepID: UUID?
    @State private var cardLockedAbove: Bool?
    @State private var cardAnchor: CGFloat = 23
    @State private var phoneLayout = false
    @State private var hintShown = false
    @State private var stepsStale = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    init(item: Item, demo: Demo? = nil) {
        self.item = item
        self.demo = demo
        _steps = State(initialValue: (item.isDone ? ReviewArchive.model(for: item.id) : nil) ?? StepsModel())
    }

    private var hasTimeline: Bool { !steps.steps.isEmpty }

    private var showTimeline: Bool {
        Self.timelineVisible(hasSteps: hasTimeline, away: timelineAway, toolsVisible: canvas.toolsVisible, voiceActive: voiceActive)
    }

    static func timelineVisible(hasSteps: Bool, away: Bool, toolsVisible: Bool, voiceActive: Bool) -> Bool {
        hasSteps && !away && !toolsVisible && !voiceActive
    }

    static func showRevealStrip(hasSteps: Bool, away: Bool, toolsVisible: Bool, voiceActive: Bool) -> Bool {
        hasSteps && away && !toolsVisible && !voiceActive
    }

    #if DEBUG
    static func verifyTimeline() {
        assert(!timelineVisible(hasSteps: true, away: false, toolsVisible: false, voiceActive: true), "Timeline stays hidden while voice records")
        assert(!showRevealStrip(hasSteps: true, away: true, toolsVisible: false, voiceActive: true), "Reveal strip is disabled while voice records")
        assert(!showRevealStrip(hasSteps: true, away: true, toolsVisible: true, voiceActive: false), "Reveal strip is disabled while tool palette is open")
        assert(showRevealStrip(hasSteps: true, away: true, toolsVisible: false, voiceActive: false), "Reveal strip shows only when idle and hidden")
    }
    #endif

    private var busy: Bool { canvas.isDrawing || voiceActive }

    private var activeVoice: VoiceNotes { resayingID == nil ? voice : resay }

    private var voiceActive: Bool { activeVoice.phase == .preparing || activeVoice.phase == .listening }

    private var voiceAlert: VoiceAlert? { voice.alert ?? resay.alert }

    private var showPill: Bool {
        !item.isDone && image != nil && voice.phase != .unavailable && replay.mode == .off
    }

    private var headerLink: URL? { item.link.flatMap(Self.openableLink) }

    private func railPlan(_ m: PadMetrics) -> RailPlan {
        let railSteps: [RailStep] = steps.steps.compactMap { step in
            switch step.kind {
            case .mark: canvas.railY[step.id].map { RailStep(id: step.id, number: step.number, markY: $0) }
            case .voice: RailStep(id: step.id, number: step.number, markY: nil)
            }
        }
        #if DEBUG
        return Perf.measure("rail", count: railSteps.count) { RailLayout.plan(steps: railSteps, top: m.railTop, bottom: m.railBottom) }
        #else
        return RailLayout.plan(steps: railSteps, top: m.railTop, bottom: m.railBottom)
        #endif
    }

    private var layout: some View {
        GeometryReader { geo in
            let safe = WindowInsets.merged(with: geo.safeAreaInsets)
            let full = CGSize(width: geo.size.width + safe.leading + safe.trailing, height: geo.size.height + safe.top + safe.bottom)
            let m = PadMetrics(size: full, safe: safe)
            let plan = railPlan(m)
            ZStack(alignment: .topLeading) {
                Theme.bg
                content(m)
                    .animation(.easeOut(duration: 0.2), value: image == nil)
                MarginLines(x: m.marginX, double: !m.phone, top: m.safe.top)
                MarginRail(
                    steps: steps.steps,
                    plan: plan,
                    metrics: m,
                    selectedID: steps.selectedID,
                    recording: activeVoice.phase == .listening,
                    speakingID: replay.mode == .playing ? replay.speakingStepID : nil,
                    onSelect: select,
                    onCluster: spread
                )
                .allowsHitTesting(!canvas.railLocked)
                chrome(m)
                bottomLayer(m)
                stepCard(m, positions: plan.positions)
                    .animation(.easeOut(duration: 0.18), value: steps.selectedID)
                pageLayer(m)
                toastLayer(m)
                guideLayer(m)
            }
            .frame(width: full.width, height: full.height, alignment: .topLeading)
            .ignoresSafeArea()
            .onGeometryChange(for: Bool.self) { $0.size.width < 500 } action: { phoneLayout = $0 }
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { orientationHint(landscape: $0) }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.2), value: showTimeline)
        .animation(.easeOut(duration: 0.2), value: canvas.zoom.isOffFit)
        .animation(.easeOut(duration: 0.2), value: replay.caption)
        .animation(.easeOut(duration: 0.2), value: showPill)
    }

    private var observed: some View {
        layout
            .onChange(of: voice.spoken) { refreshSteps() }
            .onChange(of: canvas.revision) {
                if replay.mode != .off { replay.stop() }
                steps.selectedID = nil
                if canvas.isDrawing {
                    stepsStale = true
                } else {
                    refreshAfterStroke()
                }
            }
            .onChange(of: steps.revision) { syncMarks() }
            .onChange(of: steps.selectedID) {
                canvas.setHasSelection(steps.selectedID != nil)
                if steps.selectedID != measuredCardID {
                    measuredCardID = nil
                    measuredCardWidth = 0
                    cardLockedAbove = nil
                }
                if steps.selectedID != zoomedStepID { zoomedStepID = nil }
                applyHighlight()
            }
            .onChange(of: measuredCardWidth) { applyHighlight() }
            .onChange(of: replay.currentStepID) { _, id in
                guard replay.mode == .playing, let id, let rect = steps.steps.first(where: { $0.id == id })?.rect else { return }
                canvas.zoom.follow(rect, maxFactor: 2.5, animated: !reduceMotion)
            }
            .onChange(of: replay.finishes) {
                canvas.zoom.fit(animated: !reduceMotion)
            }
            .onChange(of: replay.mode) { _, mode in
                if mode != .off {
                    steps.selectedID = nil
                    bringTimelineBack()
                }
            }
            .onChange(of: busy) { _, now in
                if now {
                    steps.selectedID = nil
                    sendTimelineAway()
                } else {
                    scheduleTimelineReturn()
                }
            }
            .onChange(of: voiceActive) { _, active in
                if active { canvas.setTools(false) }
            }
            .onChange(of: canvas.isDrawing) { _, drawing in
                if drawing {
                    sendTimelineAway()
                } else if stepsStale {
                    refreshAfterStroke()
                }
            }
            .onChange(of: voice.phase) { old, new in
                announcePencil(from: old, to: new)
                canvas.ownsPencilTap = pencilAction == .record && new != .unavailable
            }
            .onChange(of: resay.phase) { _, phase in
                if phase == .idle, resayingID != nil, !resayFinishing { resayingID = nil }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase != .active else { return }
                replay.stop()
                Task {
                    await voice.stop()
                    await resay.stop()
                    await saveDraft()
                }
            }
            .onChange(of: pencilAction) { _, action in
                canvas.ownsPencilTap = action == .record && voice.phase != .unavailable
            }
            .onDisappear {
                #if DEBUG
                Trace.end("send")
                #endif
                replay.stop()
                toastTask?.cancel()
                returnTask?.cancel()
                penSuppressTask?.cancel()
                Task {
                    await saveDraft()
                    voice.discard()
                    resay.discard()
                }
            }
    }

    var body: some View {
        observed
            .toolbar(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(true)
            .background(SwipeBackEnabler(active: demo == nil, canPop: !canvas.zoom.isOffFit))
            .alert(
                "This review was deleted",
                isPresented: $sendGone
            ) {
                Button("Back to inbox") { app.selection = nil }
            } message: {
                Text("It is no longer on the server, so there is nowhere to send it.")
            }
            .alert(
                "Couldn\u{2019}t send",
                isPresented: Binding(get: { sendError != nil }, set: { if !$0 { sendError = nil } })
            ) {
                Button("Try again") { Task { await send() } }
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
                replay.canvas = canvas
                canvas.onBeginDrawing = { [steps] in steps.selectedID = nil }
                canvas.onReplayTouch = { [replay] in replay.stop() }
                canvas.onTapPage = { [steps] in steps.selectedID = nil }
                canvas.ownsPencilTap = pencilAction == .record && voice.phase != .unavailable
                canvas.onPencilTap = { pencilTap() }
                canvas.onPencilSqueeze = { pencilSqueeze() }
                await loadImage()
                #if DEBUG
                debugVoice()
                debugPencilTap()
                debugPencilSqueeze()
                debugScrollMode()
                await autoSend()
                #endif
            }
    }

    private func chrome(_ m: PadMetrics) -> some View {
        let compactTop: CGFloat = m.landscape ? 11 : 7
        return HStack(spacing: Space.s16) {
            HStack(spacing: Space.s12) {
                backButton
                ReviewHeader(item: item, link: headerLink, showMeta: m.landscape)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !item.isDone {
                tools(m)
                    .fixedSize()
            }
        }
        .padding(.leading, m.contentLeft - 5)
        .padding(.trailing, m.chromeRight)
        .padding(.top, compactTop + m.safe.top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var backButton: some View {
        Button { if let demo { demo.close() } else { app.selection = nil } } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 34, height: 34)
                .background(Theme.surface, in: Circle())
                .overlay(Circle().strokeBorder(Theme.separator, lineWidth: Line.border))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel(demo == nil ? "Back to inbox" : "Back")
    }

    private func tools(_ m: PadMetrics) -> some View {
        let enabled = image != nil && !sending
        let drawing = canvas.inputMode == .draw
        return HStack(spacing: -4) {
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
                toolGlyph("applepencil.tip", active: drawing && canvas.activeTool == .pen, tint: Theme.accent)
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
            if m.landscape {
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
            Menu {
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
            .disabled((!canvas.canUndo && !canvas.canRedo) || sending)
            sendButton(glyph: !m.phone)
                .padding(.leading, Space.s12)
        }
    }

    private var canScrollWithPencil: Bool {
        item.isDocument && UIDevice.current.userInterfaceIdiom == .pad
    }

    private func togglePencilScroll() {
        Haptics.selection()
        canvas.setInputMode(InputMode.tap(mode: canvas.inputMode, control: .penHold).mode)
    }

    private func toolGlyph(_ symbol: String, active: Bool, tint: Color? = nil) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .medium))
            .foregroundStyle(tint ?? (active ? Theme.text : Theme.textSecondary))
            .frame(width: 34, height: 34)
            .background(active ? Theme.surface : .clear, in: Circle())
            .overlay(Circle().strokeBorder(active ? Theme.separator : .clear, lineWidth: Line.border))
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

    private func sendButton(glyph: Bool) -> some View {
        let ready = !steps.steps.isEmpty && image != nil
        let ink = ready ? Theme.onAccent : Theme.textSecondary
        return Button { Task { await send() } } label: {
            HStack(spacing: Space.s8) {
                if glyph {
                    LoopGlyph()
                        .stroke(ink, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                        .frame(width: 22, height: 16)
                }
                Text("Send").padFont(.cardTitle, points: 14)
            }
            .foregroundStyle(ink)
            .opacity(sending ? 0 : 1)
            .overlay { if sending { ProgressView().controlSize(.small).tint(Theme.onAccent) } }
            .padding(.leading, glyph ? 10 : Space.s12)
            .padding(.trailing, Space.s12)
            .frame(height: 36)
            .background(ready ? Theme.accentFill : Theme.surfaceSunken, in: Capsule())
            .overlay(Capsule().strokeBorder(ready ? .clear : Theme.separator, lineWidth: Line.border))
            .frame(height: 44)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.2), value: sending)
            .animation(.easeOut(duration: 0.2), value: ready)
        }
        .buttonStyle(ChromePressStyle())
        .disabled(!ready || sending || sent)
        .accessibilityLabel(sending ? "Sending" : "Send")
        .accessibilityHint(steps.steps.isEmpty ? "Draw or speak first" : "")
    }

    private func bottomLayer(_ m: PadMetrics) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            if image != nil, canvas.zoom.isOffFit {
                let liftFit = m.phone && (stepToast != nil || (replay.mode != .off && replay.caption != nil))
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
                .padding(.bottom, (liftFit ? 124 : 68) + m.safe.bottom)
                .animation(.easeOut(duration: 0.2), value: liftFit)
                .transition(.opacity)
            }
            if replay.mode != .off, let caption = replay.caption {
                CaptionCapsule(text: caption)
                    .id(caption)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 72 + m.safe.bottom)
            }
            if hasTimeline {
                timeline(m)
                    .padding(.leading, m.contentLeft - 8)
                    .padding(.trailing, m.timelineRight)
                    .padding(.bottom, 18 + m.safe.bottom)
                    .opacity(showTimeline ? 1 : 0)
                    .offset(y: showTimeline || reduceMotion ? 0 : 12)
                    .allowsHitTesting(showTimeline)
                if Self.showRevealStrip(hasSteps: hasTimeline, away: timelineAway, toolsVisible: canvas.toolsVisible, voiceActive: voiceActive) {
                    Color.clear
                        .frame(height: 44)
                        .contentShape(Rectangle())
                        .onTapGesture { bringTimelineBack() }
                        .padding(.bottom, m.safe.bottom)
                        .accessibilityElement()
                        .accessibilityLabel("Show timeline")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { bringTimelineBack() }
                }
            }
            if replay.mode == .off, showPill {
                let talking = voiceActive
                let wordsMax = min(360, max(120, m.size.width - m.clipLeft - m.safe.trailing - 124))
                let capsule = VoiceCapsule(notes: activeVoice, maxWordsWidth: wordsMax) { tapPill() }
                    .disabled(sending)
                    .frame(maxWidth: .infinity, alignment: talking ? .center : .trailing)
                    .padding(.leading, talking ? m.clipLeft + Space.s12 : 0)
                    .padding(.trailing, talking ? m.safe.trailing + Space.s12 : m.chromeRight)
                    .padding(.bottom, (m.landscape && !talking ? 76 : 18) + m.safe.bottom)
                ZStack {
                    if reduceMotion {
                        capsule
                            .id(talking)
                            .transition(.opacity)
                    } else {
                        capsule
                    }
                }
                .transition(.opacity)
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.25), value: talking)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func stepCard(_ m: PadMetrics, positions: [UUID: CGFloat]) -> some View {
        ZStack(alignment: .topLeading) {
            if replay.mode == .off, let id = steps.selectedID, let step = steps.steps.first(where: { $0.id == id }) {
                let time = steps.timeline?.replayTime(ofStep: id) ?? 0
                let y = positions[id] ?? m.railTop
                let bottomLimit = m.size.height - 88 - m.safe.bottom
                let card = StepCard(
                    step: step,
                    time: time,
                    editable: !item.isDone,
                    width: m.phone ? max(200, m.size.width - m.contentLeft - 16 - m.safe.trailing) : m.cardWidth,
                    maxHeight: m.size.height * 0.4,
                    resay: resayControl,
                    onDelete: { deleteStep(id) },
                    onHeader: { cardAnchor = StepCard.anchor(header: $0) }
                )
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    guard steps.selectedID == id else { return }
                    if cardLockedAbove == nil, size.height > 0 {
                        cardLockedAbove = (y - cardAnchor + size.height) > bottomLimit
                    }
                    measuredCardID = id
                    if abs(measuredCardWidth - size.width) > 0.5 { measuredCardWidth = size.width }
                }
                let transition: AnyTransition = reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -6))
                if m.phone {
                    card
                        .padding(.leading, m.contentLeft)
                        .padding(.bottom, 64 + m.safe.bottom)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .id(id)
                        .transition(transition)
                } else {
                    StepCardPlacement(
                        y: y,
                        anchor: cardAnchor,
                        leading: m.contentLeft,
                        topLimit: m.clipTop,
                        bottomLimit: bottomLimit,
                        lockedAbove: cardLockedAbove
                    ) {
                        card
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(id)
                    .transition(transition)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var guideStage: TryItGuide.Stage? {
        guard let demo, demo.guided, image != nil, !sending else { return nil }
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
        if let stage = guideStage, let demo {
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
        .padding(.bottom, 72 + m.safe.bottom)
        .animation(.easeOut(duration: 0.2), value: stepToast)
    }

    private func timeline(_ m: PadMetrics) -> some View {
        TimelineView(
            steps: steps,
            replay: replay,
            showTime: m.landscape || !m.phone,
            onSelect: select,
            onPlay: { Task { await togglePlay() } },
            onClose: closeReplay
        )
    }

    private var resayControl: ResayControl? {
        guard voice.phase != .unavailable else { return nil }
        let recording = voice.phase == .preparing || voice.phase == .listening
        return ResayControl(active: resayingID, recording: recording, busy: voice.phase != .idle || resayingID != nil, start: toggleResay)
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
                fit: UIEdgeInsets(top: inset.top - m.clipTop, left: m.contentLeft - m.clipLeft, bottom: inset.bottom - m.clipBottom, right: inset.right),
                top: m.clipTop,
                document: item.isDocument,
                pages: item.pages
            )
            .frame(width: m.size.width - m.clipLeft, height: m.size.height - m.clipTop - m.clipBottom)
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

    private func undo() {
        guard canvas.canUndo else { return }
        Haptics.light()
        replay.stop()
        canvas.undo()
    }

    private func redo() {
        guard canvas.canRedo else { return }
        Haptics.light()
        replay.stop()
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
        steps.update(drawing: canvas.canvas.drawing, speech: voice.spoken)
        replay.load(steps.timeline)
    }

    private func syncMarks() {
        canvas.setMarks(
            steps.steps.compactMap { step in step.rect.map { (id: step.id, number: step.number, rect: $0) } },
            immediate: item.isDone
        )
    }

    private func tapPill() {
        if let id = resayingID {
            Task { await finishResay(id) }
            return
        }
        if voice.phase == .idle { replay.stop() }
        voice.toggle()
    }

    private func sendTimelineAway() {
        returnTask?.cancel()
        returnTask = nil
        if !timelineAway { timelineAway = true }
    }

    private func scheduleTimelineReturn() {
        returnTask?.cancel()
        returnTask = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            timelineAway = false
        }
    }

    private func bringTimelineBack() {
        returnTask?.cancel()
        returnTask = nil
        if timelineAway { timelineAway = false }
    }

    private func pencilSqueeze() {
        guard !item.isDone, image != nil, !sending else { return }
        if canvas.toolsVisible && !canvas.ownsPencilTap { return }
        canvas.runPreferredSqueezeAction()
    }

    private func pencilTap() {
        guard !item.isDone, image != nil, !sending else { return }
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

    private func togglePlay() async {
        if voice.phase == .preparing || voice.phase == .listening {
            await voice.stop(haptic: false)
            refreshSteps()
        }
        if let id = resayingID { await finishResay(id) }
        if replay.mode == .off { canvas.setTools(false) }
        replay.toggle()
    }

    private func closeReplay() {
        replay.stop()
        canvas.zoom.fit()
    }

    private func select(_ id: UUID) {
        Haptics.selection()
        if replay.mode != .off {
            replay.seek(toStep: id)
        } else {
            steps.selectedID = steps.selectedID == id ? nil : id
        }
    }

    private func spread(_ entry: RailEntry) {
        let members = steps.steps.filter { entry.ids.contains($0.id) }
        let rects = members.compactMap(\.rect)
        let ys = members.compactMap { canvas.railY[$0.id] }
        if let rect = rects.dropFirst().reduce(rects.first, { $0?.union($1) }),
           let low = ys.min(), let high = ys.max(),
           canvas.zoom.spread(rect, factor: RailLayout.pitch * CGFloat(entry.ids.count) / max(1, high - low), animated: !reduceMotion) {
            return
        }
        let ordered = entry.ids
        let next = steps.selectedID.flatMap(ordered.firstIndex).map { ordered[($0 + 1) % ordered.count] } ?? ordered[0]
        select(next)
    }

    private func applyHighlight() {
        guard let id = steps.selectedID, let step = steps.steps.first(where: { $0.id == id }), let rect = step.rect else {
            zoomedStepID = nil
            canvas.clearHighlight()
            canvas.zoom.releaseReserve(animated: !reduceMotion)
            return
        }
        let all = steps.drawing.strokes
        let chosen = Set(step.strokeIndexes)
        canvas.showHighlight(
            selected: step.strokeIndexes.map { all[$0] },
            others: all.indices.filter { !chosen.contains($0) }.map { all[$0] }
        )
        guard zoomedStepID != id else { return }
        if !phoneLayout, measuredCardID != id || measuredCardWidth <= 0 { return }
        zoomedStepID = id
        canvas.zoom.zoom(to: rect, leadingObstruction: phoneLayout ? 0 : measuredCardWidth + Space.s16)
    }

    private func deleteStep(_ id: UUID) {
        guard let step = steps.steps.first(where: { $0.id == id }) else { return }
        replay.stop()
        steps.selectedID = nil
        steps.dismiss(step)
        switch step.kind {
        case .mark:
            canvas.replaceDrawing(steps.drawing(without: step), actionName: CanvasModel.deleteActionName)
            showStepToast("Deleted step \(step.number)") { [canvas] in
                if canvas.canUndoDeletion { canvas.undo() }
            }
        case .voice:
            replay.load(steps.timeline)
            showStepToast("Deleted step \(step.number)") { [steps, replay] in
                steps.restore(step)
                replay.load(steps.timeline)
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

    private func orientationHint(landscape: Bool) {
        guard !hintShown, demo == nil, UIDevice.current.userInterfaceIdiom == .pad, landscape == item.isDocument else { return }
        let key = item.isDocument ? "orientationHintDocument" : "orientationHintImage"
        let count = UserDefaults.standard.integer(forKey: key)
        guard count < 3 else { return }
        hintShown = true
        UserDefaults.standard.set(count + 1, forKey: key)
        present(Toast(message: item.isDocument ? "Documents read best in portrait" : "Pages read best in landscape"), for: 3)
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
            replay.stop()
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
        if demo != nil {
            guard let sample = SampleReview.image() else {
                loadError = "The sample image is missing."
                return
            }
            show(Composer.normalized(sample))
            return
        }
        do {
            let replayable = item.isDone && !steps.steps.isEmpty
            let data = item.isDone && !replayable ? try await app.api.annotated(item) : try await app.api.image(item)
            let decoded = await Task.detached(priority: .userInitiated) { Composer.decode(data) }.value
            guard let decoded else { throw ApiError(message: "The image is unreadable.") }
            guard !Task.isCancelled else { return }
            show(decoded)
        } catch {
            loadError = Plain.message(error)
        }
    }

    private func saveDraft() async {
        guard demo == nil, !item.isDone, !sent, image != nil else { return }
        await voice.stop(haptic: false)
        if let id = resayingID { await finishResay(id) }
        guard !sent else { return }
        refreshSteps()
        app.setDraft(item.id, ReviewArchive.saveDraft(steps, for: item.id))
    }

    private func restoreDraft() {
        guard demo == nil, !item.isDone, canvas.canvas.drawing.strokes.isEmpty, voice.spoken.isEmpty,
              ReviewArchive.restoreDraft(into: steps, for: item.id)
        else { return }
        canvas.canvas.drawing = steps.drawing
        canvas.refresh()
        voice.inject(steps.spokenSegments)
        refreshSteps()
        syncMarks()
    }

    private func show(_ loaded: UIImage) {
        image = loaded
        steps.configure(pixelWidth: loaded.size.width)
        restoreDraft()
        guard item.isDone, !steps.steps.isEmpty else { return }
        canvas.canvas.drawing = steps.drawing
        canvas.refresh()
        replay.load(steps.timeline)
        syncMarks()
    }

    private func send() async {
        guard let image, !sending, !sent else { return }
        #if DEBUG
        Trace.begin("send")
        #endif
        sending = true
        defer { sending = false }
        do {
            replay.stop()
            canvas.setTools(false)
            await voice.stop(haptic: false)
            if let id = resayingID { await finishResay(id) }
            refreshSteps()
            #if DEBUG
            Trace.begin("compose")
            #endif
            let drawing = canvas.canvas.drawing
            let speech = voice.speech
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
            if let demo {
                Haptics.success()
                demo.send(body)
                return
            }
            try await app.api.send(item.id, body: body)
            ReviewArchive.save(steps, for: item.id)
            sent = true
            ReviewArchive.removeDraft(item.id)
            app.setDraft(item.id, false)
            await app.sendSucceeded()
        } catch let error as ApiError where error.status == 404 && demo == nil {
            Haptics.error()
            sendGone = true
        } catch {
            Haptics.error()
            if demo == nil { app.setDraft(item.id, ReviewArchive.saveDraft(steps, for: item.id)) }
            sendError = Plain.message(error) + " Your drawing is saved."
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
        guard app.debugAutoSend || app.debugStrokes > 0, !item.isDone, let image else { return }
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
        let last = demo != nil ? now.addingTimeInterval(1) : now
        func say(_ text: String, at start: Date, for length: TimeInterval = 1.5) -> SpokenSegment {
            SpokenSegment(text: text, start: start, end: start.addingTimeInterval(length))
        }
        if app.debugStrokes == 0 { voice.inject([
            say("Start with the header, it feels heavy", at: first.addingTimeInterval(-10)),
            say("Make this line much thicker", at: first.addingTimeInterval(-0.5), for: 2),
            say("And move this note to the left", at: now.addingTimeInterval(-0.5), for: 2),
            say("Then check the spacing on mobile", at: last.addingTimeInterval(5)),
            say("and keep the footer as it is", at: last.addingTimeInterval(8.5)),
        ]) }
        if app.debugStrokes > 0 {
            let stress = StressFixture.make(count: app.debugStrokes, size: size, end: now) { stroke($0, at: $1) }
            voice.inject(stress.speech)
            canvas.canvas.drawing = PKDrawing(strokes: stress.strokes)
        } else if app.debugVoiceOnly {
            canvas.canvas.drawing = PKDrawing()
        } else if demo != nil {
            canvas.canvas.drawing = PKDrawing(strokes: [
                ellipse(center: CGPoint(x: size.width * 0.27, y: size.height * 0.4), rx: size.width * 0.22, ry: size.height * 0.11, at: first),
                line(CGPoint(x: size.width * 0.58, y: size.height * 0.62), CGPoint(x: size.width * 0.9, y: size.height * 0.72), at: now),
                line(CGPoint(x: size.width * 0.9, y: size.height * 0.62), CGPoint(x: size.width * 0.58, y: size.height * 0.72), at: now.addingTimeInterval(1)),
            ])
        } else {
            canvas.canvas.drawing = PKDrawing(strokes: [
                line(CGPoint(x: size.width * 0.1, y: size.height * 0.2), CGPoint(x: size.width * 0.5, y: size.height * 0.3), at: first),
                line(CGPoint(x: size.width * 0.3, y: size.height * 0.7), CGPoint(x: size.width * 0.7, y: size.height * 0.75), at: now),
            ])
        }
        canvas.refresh()
        if app.debugTools { canvas.setTools(true) }
        if app.debugReplay {
            Task {
                try? await Task.sleep(for: .seconds(1))
                refreshSteps()
                replay.play()
                if app.debugPauseAt > 0 {
                    try? await Task.sleep(for: .seconds(app.debugPauseAt))
                    replay.pause()
                }
            }
        }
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
            app.selection = nil
            return
        }
        await send()
    }
    #endif
}

private struct SwipeBackEnabler: UIViewControllerRepresentable {
    let active: Bool
    let canPop: Bool

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var active = false { didSet { sync() } }
        var canPop = true
        private weak var installedOn: UIGestureRecognizer?
        private weak var previousDelegate: (any UIGestureRecognizerDelegate)?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil {
                restore()
            } else {
                sync()
            }
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restore()
        }

        private func sync() {
            guard active, let recognizer = navigationController?.interactivePopGestureRecognizer else {
                restore()
                return
            }
            if installedOn !== recognizer {
                restore()
                previousDelegate = recognizer.delegate
                installedOn = recognizer
            }
            recognizer.delegate = self
            recognizer.isEnabled = true
        }

        private func restore() {
            guard let recognizer = installedOn else { return }
            if recognizer.delegate === self { recognizer.delegate = previousDelegate }
            installedOn = nil
            previousDelegate = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard active, canPop, let nav = navigationController else { return false }
            return nav.viewControllers.count > 1
        }
    }

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.active = active
        controller.canPop = canPop
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.canPop = canPop
        controller.active = active
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.active = false
    }
}
