import OSLog
import PencilKit
import SwiftUI
import UIKit

struct ReviewView: View {
    struct Demo {
        let close: () -> Void
        let send: (ReviewBody) -> Void
    }

    private static let panelWidth: CGFloat = 300
    private static let smallDetent = PresentationDetent.height(232)

    let item: Item
    var demo: Demo?

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var canvas = CanvasModel()
    @State private var steps: StepsModel
    @State private var replay = ReplayModel()
    @State private var image: UIImage?
    @State private var loadError: String?
    @State private var sending = false
    @State private var sendError: String?
    @State private var voice = VoiceNotes()
    @State private var resay = VoiceNotes()
    @State private var resayingID: UUID?
    @State private var resayFinishing = false
    @State private var panelOpen: Bool
    @State private var detent = Self.smallDetent
    @State private var stepToast: Toast?
    @State private var toastTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(item: Item, demo: Demo? = nil) {
        self.item = item
        self.demo = demo
        _steps = State(initialValue: (item.isDone ? ReplayArchive.model(for: item.id) : nil) ?? StepsModel())
        _panelOpen = State(initialValue: UIDevice.current.userInterfaceIdiom == .pad)
    }

    private var sidePanel: Bool { UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular }

    private var hasPanel: Bool { item.isDone ? !steps.steps.isEmpty : true }

    private var showSide: Bool { hasPanel && sidePanel && panelOpen }

    private var activeVoice: VoiceNotes { resayingID == nil ? voice : resay }

    private var voiceAlert: VoiceAlert? { voice.alert ?? resay.alert }

    var body: some View {
        HStack(spacing: 0) {
            stage
            if showSide {
                Rectangle().fill(Theme.separator).frame(width: 1).ignoresSafeArea(edges: .bottom)
                panel(compact: false)
                    .frame(width: Self.panelWidth)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .background(Theme.surfaceSunken.ignoresSafeArea())
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.2), value: showSide)
        .animation(.easeOut(duration: 0.2), value: canvas.zoom.isOffFit)
        .animation(.easeOut(duration: 0.2), value: voice.phase)
        .animation(.easeOut(duration: 0.2), value: resay.phase)
        .animation(.easeOut(duration: 0.2), value: replay.caption)
        .onChange(of: voice.spoken) { _, spoken in
            canvas.speech = spoken
            refreshSteps()
        }
        .onChange(of: canvas.revision) {
            if replay.mode != .off { replay.stop() }
            steps.selectedID = nil
            refreshSteps()
        }
        .onChange(of: steps.selectedID) { applyHighlight() }
        .onChange(of: replay.mode) { _, mode in
            if mode != .off { steps.selectedID = nil }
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
            }
        }
        .onDisappear {
            replay.stop()
            voice.discard()
            resay.discard()
            toastTask?.cancel()
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .background(SwipeBackEnabler())
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { if let demo { demo.close() } else { app.selection = nil } } label: {
                    HStack(spacing: Space.s4) {
                        Image(systemName: "chevron.backward").fontWeight(.semibold)
                        Text(demo == nil ? "Inbox" : "Back")
                    }
                }
                .accessibilityLabel(demo == nil ? "Inbox" : "Back")
            }
            if item.isDone {
                ToolbarItem(placement: .principal) { header }
                if hasPanel { ToolbarItem(placement: .topBarTrailing) { panelToggle } }
            }
            if !item.isDone { reviewToolbar }
        }
        .sheet(isPresented: Binding(
            get: { hasPanel && !sidePanel && panelOpen },
            set: { if !$0 { panelOpen = false } }
        )) {
            panel(compact: detent == Self.smallDetent)
                .presentationDetents([Self.smallDetent, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: Self.smallDetent))
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.surface)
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
            replay.canvas = canvas
            canvas.onBeginDrawing = { [steps] in steps.selectedID = nil }
            canvas.onReplayTouch = { [replay] in replay.stop() }
            await loadImage()
            #if DEBUG
            if app.debugPanel { panelOpen = true }
            await autoSend()
            #endif
        }
    }

    private var stage: some View {
        ZStack(alignment: .topLeading) {
            Theme.surfaceSunken.ignoresSafeArea()
            content
            if !item.isDone, image != nil {
                AskCard(title: item.title, note: item.note, link: item.link.flatMap(Self.openableLink)) { openURL($0) }
                    .padding(Space.s16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            if image != nil, canvas.zoom.isOffFit {
                Button { canvas.zoom.fit() } label: {
                    Label("Fit", systemImage: "arrow.down.right.and.arrow.up.left")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(.horizontal, Space.s12)
                        .frame(minHeight: 36)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().stroke(Theme.separator, lineWidth: 1))
                }
                .accessibilityLabel("Fit to screen")
                .padding(Space.s16)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if activeVoice.phase == .preparing || activeVoice.phase == .listening {
                VoiceCapsule(notes: activeVoice)
                    .padding(.bottom, Space.s48 * 2)
                    .transition(.opacity)
            } else if replay.mode != .off, let caption = replay.caption {
                CaptionCapsule(text: caption)
                    .id(caption)
                    .padding(.bottom, Space.s48 * 2)
                    .transition(.opacity)
            }
        }
    }

    private func panel(compact: Bool) -> some View {
        StepsPanel(
            steps: steps,
            replay: replay,
            editable: !item.isDone,
            compact: compact,
            resay: resayControl,
            toast: stepToast,
            onSelect: select,
            onDelete: deleteStep
        )
    }

    private var resayControl: ResayControl? {
        guard voice.phase != .unavailable else { return nil }
        return ResayControl(active: resayingID, busy: voice.phase != .idle || resayingID != nil, start: toggleResay)
    }

    private var panelToggle: some View {
        Button { panelOpen.toggle() } label: { Image(systemName: "list.number") }
            .accessibilityLabel(panelOpen ? "Hide steps" : "Show steps")
    }

    private var header: some View {
        VStack(spacing: 2) {
            Text(item.title)
                .font(.display(.title3))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            if item.isDone {
                HStack(spacing: 6) {
                    item.statusLabel
                    if let date = item.displayDate { Text("\u{00B7} \(date.relativeLabel)") }
                    if let origin = item.originLabel { Text("\u{00B7} \(origin)").lineLimit(1) }
                    if let branch = item.branch {
                        Text(branch).font(.mono(.footnote)).lineLimit(1).truncationMode(.middle)
                    }
                }
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private static func openableLink(_ raw: String) -> URL? {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased() else { return nil }
        return ["javascript", "data", "file", "vbscript", "blob"].contains(scheme) ? nil : url
    }

    @ViewBuilder
    private var content: some View {
        if let image {
            CanvasView(image: image, model: canvas, interactive: !item.isDone)
        } else if let loadError {
            VStack(spacing: Space.s12) {
                Text("Couldn\u{2019}t load the image")
                    .font(.display(.title3))
                    .foregroundStyle(Theme.text)
                Text(loadError)
                    .font(.subheadline)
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
            SkeletonBlock(radius: 2, fill: Theme.paper)
                .aspectRatio(max(0.2, 1.4 * item.imageSize.w / max(1, item.imageSize.h)), contentMode: .fit)
                .shadow(color: .black.opacity(Double(Theme.shadowOpacity(dark: false))), radius: 24, y: 8)
                .padding(Space.s24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ToolbarContentBuilder
    private var reviewToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if voice.phase != .unavailable {
                Button { voice.toggle() } label: { micIcon }
                    .accessibilityLabel(voice.phase == .listening ? "Stop voice notes" : voice.phase == .preparing ? "Cancel voice notes" : "Start voice notes")
                    .disabled(sending || resayingID != nil)
            }
            panelToggle
            Button { Haptics.light(); replay.stop(); canvas.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .accessibilityLabel("Undo")
                .disabled(!canvas.canUndo || sending)
            Button { Haptics.light(); replay.stop(); canvas.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .accessibilityLabel("Redo")
                .disabled(!canvas.canRedo || sending)
            Button { Task { await send() } } label: { Text("Send") }
                .buttonStyle(PrimaryButtonStyle(isLoading: sending))
                .disabled(!canvas.hasDrawing || image == nil)
                .accessibilityLabel(sending ? "Sending" : "Send")
        }
    }

    @ViewBuilder
    private var micIcon: some View {
        switch voice.phase {
        case .preparing:
            ProgressView().frame(width: 24, height: 24)
        case .listening:
            Image(systemName: "mic.fill")
                .foregroundStyle(Theme.accent)
                .symbolEffect(.pulse, isActive: !reduceMotion)
        default:
            Image(systemName: "mic")
        }
    }

    private func refreshSteps() {
        guard !item.isDone else { return }
        steps.update(drawing: canvas.canvas.drawing, speech: voice.spoken)
        replay.load(steps.timeline)
    }

    private func select(_ id: UUID) {
        if replay.mode != .off {
            replay.seek(toStep: id)
        } else {
            Haptics.selection()
            steps.selectedID = steps.selectedID == id ? nil : id
        }
    }

    private func applyHighlight() {
        guard let id = steps.selectedID, let step = steps.steps.first(where: { $0.id == id }) else {
            canvas.clearHighlight()
            return
        }
        let all = steps.drawing.strokes
        let chosen = Set(step.strokeIndexes)
        canvas.showHighlight(
            selected: step.strokeIndexes.map { all[$0] },
            others: all.indices.filter { !chosen.contains($0) }.map { all[$0] }
        )
        canvas.zoom.zoom(to: step.rect)
    }

    private func deleteStep(_ id: UUID) {
        guard let step = steps.steps.first(where: { $0.id == id }) else { return }
        replay.stop()
        steps.selectedID = nil
        steps.dismiss(step)
        canvas.replaceDrawing(steps.drawing(without: step), actionName: CanvasModel.deleteActionName)
        Haptics.light()
        showStepToast("Deleted step \(step.number)")
    }

    private func showStepToast(_ message: String) {
        toastTask?.cancel()
        stepToast = Toast(message: message, actionTitle: "Undo") { [canvas] in
            if canvas.canUndoDeletion { canvas.undo() }
            stepToast = nil
            Haptics.light()
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            stepToast = nil
        }
    }

    private func toggleResay(_ id: UUID) {
        if resayingID == id {
            Task { await finishResay(id) }
        } else if resayingID == nil, voice.phase == .idle {
            replay.stop()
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
            guard let decoded = UIImage(data: data) else { throw ApiError(message: "The image is unreadable.") }
            show(Composer.normalized(decoded))
        } catch {
            loadError = Plain.message(error)
        }
    }

    private func show(_ loaded: UIImage) {
        image = loaded
        steps.configure(pixelWidth: loaded.size.width)
        guard item.isDone, !steps.steps.isEmpty else { return }
        canvas.canvas.drawing = steps.drawing
        canvas.refresh()
        replay.load(steps.timeline)
    }

    private func send() async {
        guard let image, !sending else { return }
        sending = true
        defer { sending = false }
        do {
            replay.stop()
            await voice.stop(haptic: false)
            refreshSteps()
            let body = try Composer.body(image: image, drawing: canvas.canvas.drawing, speech: voice.speech, plan: steps.plan())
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
            ReplayArchive.keep(steps, for: item.id)
            await app.sendSucceeded()
        } catch {
            Haptics.error()
            sendError = Plain.message(error)
        }
    }

    #if DEBUG
    private func autoSend() async {
        guard app.debugAutoSend, !item.isDone, let image else { return }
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
        try? await Task.sleep(for: .seconds(1))
        let now = Date()
        let first = now.addingTimeInterval(-4)
        voice.inject([
            SpokenSegment(text: "Make this line much thicker", start: first.addingTimeInterval(-0.5), end: first.addingTimeInterval(1.5)),
            SpokenSegment(text: "And move this note to the left", start: now.addingTimeInterval(-0.5), end: now.addingTimeInterval(1.5)),
        ])
        if demo != nil {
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
        if app.debugReplay {
            Task {
                try? await Task.sleep(for: .seconds(1))
                refreshSteps()
                replay.play()
            }
        }
        if app.debugHighlight > 0 {
            Task {
                try? await Task.sleep(for: .milliseconds(500))
                refreshSteps()
                if app.debugHighlight <= steps.steps.count { steps.selectedID = steps.steps[app.debugHighlight - 1].id }
            }
        }
        try? await Task.sleep(for: .seconds(app.debugAutoSendDelay > 0 ? app.debugAutoSendDelay : 2))
        await send()
    }
    #endif
}

private struct AskCard: View {
    let title: String
    let note: String
    let link: URL?
    let open: (URL) -> Void
    @State private var collapsed: Bool

    init(title: String, note: String, link: URL?, open: @escaping (URL) -> Void) {
        self.title = title
        self.note = note
        self.link = link
        self.open = open
        _collapsed = State(initialValue: note.count > 150 || note.filter(\.isNewline).count >= 3 || title.count > 60)
    }

    private var expandable: Bool { !note.isEmpty || title.count > 30 }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            toggle
            if let link {
                Button { open(link) } label: {
                    Label("Open conversation", systemImage: "arrow.up.right.square")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Space.s12)
        .padding(.leading, Space.s4)
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .overlay(RoundedRectangle.smooth(Radius.card).stroke(Theme.separator, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .frame(maxWidth: 420)
    }

    private var toggle: some View {
        Button {
            guard expandable else { return }
            withAnimation(.snappy(duration: 0.2)) { collapsed.toggle() }
        } label: {
            HStack(alignment: .top, spacing: Space.s12) {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: Space.s4) {
                        Text(title)
                            .font(.display(.headline))
                            .foregroundStyle(Theme.text)
                            .lineLimit(collapsed ? 1 : nil)
                        if !note.isEmpty {
                            Text(note)
                                .font(.subheadline)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(collapsed ? 1 : nil)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDisabled(collapsed)
                .frame(maxHeight: collapsed ? nil : 180)
                .fixedSize(horizontal: false, vertical: true)
                if expandable {
                    Image(systemName: collapsed ? "chevron.down" : "chevron.up")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(minWidth: 24, minHeight: 24)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(note.isEmpty ? "" : (collapsed ? "Collapsed. \(note)" : note))
        .accessibilityHint(expandable ? (collapsed ? "Expands the request" : "Collapses the request") : "")
    }
}

private struct SwipeBackEnabler: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            navigationController?.interactivePopGestureRecognizer?.delegate = nil
            navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
}
