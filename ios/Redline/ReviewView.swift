import OSLog
import PencilKit
import SwiftUI
import UIKit

struct ReviewView: View {
    struct Demo {
        let close: () -> Void
        let send: (ReviewBody) -> Void
    }

    let item: Item
    var demo: Demo?

    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var canvas = CanvasModel()
    @State private var image: UIImage?
    @State private var loadError: String?
    @State private var sending = false
    @State private var sendError: String?
    @State private var voice = VoiceNotes()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.surfaceSunken.ignoresSafeArea()
            content
            if !item.isDone, image != nil {
                AskCard(title: item.title, note: item.note, link: item.link.flatMap(Self.openableLink)) { openURL($0) }
                    .padding(Space.s16)
            }
        }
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
            if voice.phase == .preparing || voice.phase == .listening {
                VoiceCapsule(notes: voice)
                    .padding(.bottom, Space.s48 * 2)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: canvas.zoom.isOffFit)
        .animation(.easeOut(duration: 0.2), value: voice.phase)
        .onChange(of: voice.spoken) { _, spoken in canvas.speech = spoken }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { Task { await voice.stop() } }
        }
        .onDisappear { voice.discard() }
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
            if item.isDone { ToolbarItem(placement: .principal) { header } }
            if !item.isDone { reviewToolbar }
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
            voice.alert?.title ?? "",
            isPresented: Binding(get: { voice.alert != nil }, set: { if !$0 { voice.alert = nil } }),
            presenting: voice.alert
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
            await loadImage()
            #if DEBUG
            await autoSend()
            #endif
        }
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
                    .disabled(sending)
            }
            Button { Haptics.light(); canvas.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .accessibilityLabel("Undo")
                .disabled(!canvas.canUndo || sending)
            Button { Haptics.light(); canvas.redo() } label: { Image(systemName: "arrow.uturn.forward") }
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

    private func loadImage() async {
        loadError = nil
        if demo != nil {
            guard let sample = SampleReview.image() else {
                loadError = "The sample image is missing."
                return
            }
            image = Composer.normalized(sample)
            return
        }
        do {
            let data = item.isDone ? try await app.api.annotated(item) : try await app.api.image(item)
            guard let decoded = UIImage(data: data) else { throw ApiError(message: "The image is unreadable.") }
            image = Composer.normalized(decoded)
        } catch {
            loadError = Plain.message(error)
        }
    }

    private func send() async {
        guard let image, !sending else { return }
        sending = true
        defer { sending = false }
        do {
            await voice.stop(haptic: false)
            let body = try Composer.body(image: image, drawing: canvas.canvas.drawing, speech: voice.speech)
            #if DEBUG
            if let json = try? JSONEncoder().encode(body.speech) {
                Logger(subsystem: "dev.tevci.redline", category: "voice").debug("speech: \(String(decoding: json, as: UTF8.self))")
            }
            #endif
            if let demo {
                Haptics.success()
                demo.send(body)
                return
            }
            try await app.api.send(item.id, body: body)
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
                    timeOffset: Double(i) * 0.01,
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
                line(CGPoint(x: size.width + 30, y: 120), CGPoint(x: size.width + 260, y: 150), at: now),
                line(CGPoint(x: size.width + 30, y: 170), CGPoint(x: size.width + 200, y: 190), at: now),
            ])
        } else {
            canvas.canvas.drawing = PKDrawing(strokes: [
                line(CGPoint(x: size.width * 0.1, y: size.height * 0.2), CGPoint(x: size.width * 0.5, y: size.height * 0.3), at: first),
                line(CGPoint(x: size.width + 20, y: 40), CGPoint(x: size.width + 200, y: 120), at: now),
            ])
        }
        canvas.refresh()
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
