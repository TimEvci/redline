import SwiftUI
import UIKit

@MainActor
@Observable
final class T3SendModel {
    nonisolated static let maxBytes = 9_500_000

    let connection: T3Connection
    let device: T3DeviceLink?
    let delivery: T3Delivery
    let source: T3ReviewSource?
    private(set) var threadId: String?
    private(set) var pinned = false
    private(set) var revision: T3RevisionWatch?
    var showConnect = false
    var showReply = false
    var showRevision = false
    var showPairing = false
    private(set) var prepareError: String?
    var preparing: Bool { delivery.preparing }
    #if DEBUG
    @ObservationIgnored var debugReader: T3RevisionWatch.Reader?
    @ObservationIgnored var debugRun: (T3Sent, T3Outcome)?
    @ObservationIgnored var debugDelays: [Duration]?
    var debugDestination: String?
    #endif

    init(connection: T3Connection, device: T3DeviceLink? = nil, source: T3ReviewSource? = nil,
         nonce: String = "rl-" + UUID().uuidString.prefix(8).lowercased()) {
        self.connection = connection
        self.device = device
        self.source = source
        delivery = T3Delivery(nonce: nonce)
        if let source {
            threadId = source.threadId
            pinned = true
        }
    }

    var revisionImage: UIImage? {
        guard let revision, let item = revision.revision, case .image(let image)? = device?.asset(item, threadId: revision.threadId) else { return nil }
        return image
    }

    var reply: String? {
        if case .replied(_, let outcome) = delivery.phase { return outcome.reply }
        return nil
    }

    private var reader: T3RevisionWatch.Reader? {
        #if DEBUG
        if let debugReader { return debugReader }
        #endif
        guard let device, device.paired else { return nil }
        let connection = connection
        return { [device, weak self] id in
            let content = try await device.read(threadId: id, mcpEnvironmentId: connection.environmentId)
            if let watch = self?.revision, let run = watch.runId {
                let n = T3RevisionMatch.counts(content, runId: run, baseline: watch.baseline)
                T3Log.library.info("revision read agentImages=\(n.agent, privacy: .public) runImages=\(n.run, privacy: .public) newRunImages=\(n.new, privacy: .public)")
            }
            return content
        }
    }

    func track() {
        let phase = delivery.phase
        guard phase != .idle, let threadId = delivery.threadId else { return }
        if revision?.threadId != threadId {
            let watch = T3RevisionWatch(threadId: threadId)
            #if DEBUG
            if let debugDelays { watch.delays = debugDelays }
            #endif
            watch.baseline = Set(device?.contents[threadId]?.items.map(\.id) ?? [])
            revision = watch
        }
        revision?.own = T3RevisionMatch.ownItems(attachmentId: delivery.attachmentId)
        revision?.observe(phase, reader: reader)
    }

    func pairChanged() {
        guard let revision, case .unavailable(let problem) = revision.phase, problem.fix == .pair else { return }
        refreshRevision()
    }

    func refreshRevision() {
        guard let revision else { return }
        if reader == nil {
            showPairing = true
            return
        }
        revision.refresh(reader: reader)
    }

    func loadRevision() async {
        guard let item = revision?.revision, let device, let threadId = revision?.threadId else { return }
        await device.load(item, threadId: threadId)
    }

    var thread: T3Thread? { connection.thread(threadId) }

    var destination: String? {
        #if DEBUG
        if let debugDestination { return debugDestination }
        #endif
        guard let thread else { return nil }
        let project = connection.project(thread.projectId)?.title
        return [project, thread.title].compactMap { $0 }.joined(separator: " \u{203A} ")
    }

    var destinationParts: (project: String?, thread: String)? {
        #if DEBUG
        if let debugDestination {
            let parts = debugDestination.components(separatedBy: " \u{203A} ")
            return parts.count > 1 ? (parts.dropLast().joined(separator: " \u{203A} "), parts.last ?? "") : (nil, debugDestination)
        }
        #endif
        guard let thread else { return nil }
        return (connection.project(thread.projectId)?.title, thread.title)
    }

    var ready: Bool {
        #if DEBUG
        if debugRun != nil { return !preparing && delivery.canSend }
        #endif
        guard connection.signedIn, !connection.needsSupervisedAccess, let thread, !thread.blocked, !preparing else { return false }
        return delivery.canSend
    }

    var sendTitle: String {
        if preparing { return "Sending\u{2026}" }
        return switch delivery.phase {
        case .uploading, .delivering: "Sending\u{2026}"
        case .waiting, .replied, .needsInput, .stopped: "Sent"
        case .uncertain: "Unconfirmed"
        case .idle, .failed: "Send"
        }
    }

    func select(_ id: String) {
        guard !delivery.bound, !pinned || id == threadId else { return }
        Haptics.selection()
        threadId = id
        connection.remember(id)
    }

    func restore() {
        guard threadId == nil, !pinned, let last = connection.lastThreadId, connection.thread(last) != nil else { return }
        threadId = last
    }

    func refresh() async {
        await connection.loadProjects()
        restore()
    }

    func beginPreparation() -> Bool {
        guard ready, let threadId, delivery.beginPreparation(threadId: threadId) else { return false }
        prepareError = nil
        return true
    }

    func sendPrepared(_ body: ReviewBody) async {
        guard preparing, let threadId = delivery.threadId else { return }
        let nonce = delivery.nonce
        let label = source?.label
        let draft = await Task.detached(priority: .userInitiated) { Self.draft(body, nonce: nonce, source: label) }.value
        guard let draft else {
            prepareError = "Couldn\u{2019}t prepare the image. Nothing was sent."
            return
        }
        #if DEBUG
        if let (sent, outcome) = debugRun {
            delivery.debugRun(sent, outcome: outcome)
            return
        }
        #endif
        guard let reviewer = connection.reviewer else { return }
        delivery.onUnauthorized = { [connection] in connection.expired() }
        delivery.send(draft, threadId: threadId, reviewer: reviewer)
    }

    func checkAgain() {
        guard let reviewer = connection.reviewer else {
            showConnect = true
            return
        }
        delivery.onUnauthorized = { [connection] in connection.expired() }
        delivery.checkAgain(reviewer: reviewer)
    }

    nonisolated static func draft(_ body: ReviewBody, nonce: String, source: String? = nil) -> T3ReviewDraft? {
        guard let png = Data(base64Encoded: body.annotatedPng), let image = UIImage(data: png) else { return nil }
        let words = SampleResult(body: body).steps.flatMap(\.words).filter { !$0.isEmpty }
        guard let encoded = encode(png: png, image: image) else { return nil }
        return T3ReviewDraft(nonce: nonce, image: encoded.image, imageWidth: encoded.width, imageHeight: encoded.height,
                             transcript: words, capture: nil, targets: [], move: nil, source: source)
    }

    nonisolated static func encode(png: Data, image: UIImage) -> (image: T3Image, width: Int, height: Int)? {
        let pixels = { (i: UIImage) in (Int(i.size.width * i.scale), Int(i.size.height * i.scale)) }
        if png.count <= maxBytes {
            let size = pixels(image)
            return (T3Image(name: "redline-review.png", mimeType: "image/png", bytes: png), size.0, size.1)
        }
        var current = image
        for _ in 0..<6 {
            for quality in [0.9, 0.75, 0.6] {
                if let jpeg = current.jpegData(compressionQuality: quality), jpeg.count <= maxBytes {
                    let size = pixels(current)
                    return (T3Image(name: "redline-review.jpg", mimeType: "image/jpeg", bytes: jpeg), size.0, size.1)
                }
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let next = CGSize(width: (current.size.width * current.scale * 0.75).rounded(), height: (current.size.height * current.scale * 0.75).rounded())
            current = UIGraphicsImageRenderer(size: next, format: format).image { _ in current.draw(in: CGRect(origin: .zero, size: next)) }
        }
        return nil
    }
}

struct T3SendBar: View {
    enum Style {
        case side
        case panel
        case dock
    }

    @Bindable var model: T3SendModel
    let style: Style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch style {
            case .side: side
            case .panel: panel
            case .dock: dock
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.22), value: model.delivery.phase)
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .snappy(duration: 0.22), value: model.revisionImage != nil)
        .task(id: model.connection.signedIn) {
            if model.connection.signedIn, model.connection.projects.isEmpty { await model.refresh() } else { model.restore() }
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            destination
            status(lines: 3)
            if case .replied(_, let outcome) = model.delivery.phase, let reply = outcome.reply, !reply.isEmpty {
                Button { model.showReply = true } label: {
                    T3ReplyExcerpt(reply: reply, lines: 4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, Space.s12)
                        .overlay(alignment: .leading) { Capsule().fill(WaveInk.secondary.opacity(0.4)).frame(width: 2) }
                        .contentShape(Rectangle())
                }
                .buttonStyle(ChromePressStyle())
                .accessibilityHint("Shows the full reply")
                .transition(.opacity)
            }
            action
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Space.s8) {
                destination
                action
            }
            status(lines: 1).frame(minHeight: 18, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s8) {
                destination
                action
            }
            status(lines: 1).frame(minHeight: 18, alignment: .leading)
        }
    }

    @ViewBuilder
    private var destination: some View {
        let c = model.connection
        if !c.signedIn {
            Button {
                model.showConnect = true
            } label: {
                Label("Connect T3 Code", systemImage: "link")
                    .font(WaveInk.font(17, .bold))
                    .foregroundStyle(WaveInk.text)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ChromePressStyle())
            .accessibilityHint("Sign in to send this review to a T3 Code thread")
        } else if model.pinned {
            destinationLabel(fallback: "This thread", chevron: false)
                .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Destination")
            .accessibilityValue(model.destination.map { "T3 Code, \($0)" } ?? "This thread")
        } else {
            Menu {
                ForEach(c.projects, id: \.id) { project in
                    Section(project.title) {
                        ForEach(c.threads[project.id] ?? [], id: \.threadId) { thread in
                            Button {
                                model.select(thread.threadId)
                            } label: {
                                if thread.threadId == model.threadId {
                                    Label(thread.title, systemImage: "checkmark")
                                } else if thread.blocked {
                                    Label("\(thread.title) \u{00B7} waits for an answer", systemImage: "questionmark.bubble")
                                } else {
                                    Text(thread.title)
                                }
                            }
                        }
                    }
                }
                Button("Refresh threads", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
            } label: {
                destinationLabel(fallback: c.loading ? "Loading threads\u{2026}" : "Choose a thread", chevron: !model.delivery.bound)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(model.delivery.bound)
            .accessibilityLabel("Destination")
            .accessibilityValue(model.destination.map { "T3 Code, \($0)" } ?? "No thread chosen")
        }
    }

    @ViewBuilder
    private func destinationLabel(fallback: String, chevron: Bool) -> some View {
        let parts = model.destinationParts
        if style == .side, let parts {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("To")
                    .font(WaveInk.font(17, .bold))
                    .foregroundStyle(WaveInk.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(parts.thread)
                        .font(WaveInk.font(17, .bold))
                        .foregroundStyle(WaveInk.text)
                        .lineLimit(2)
                    if let project = parts.project {
                        Text(project)
                            .font(WaveInk.font(14, .medium))
                            .foregroundStyle(WaveInk.secondary)
                            .lineLimit(1)
                    }
                }
                if chevron { chevronIcon }
            }
            .multilineTextAlignment(.leading)
        } else {
            HStack(spacing: 6) {
                Text("To")
                    .foregroundStyle(WaveInk.secondary)
                Text("\(Text(parts?.thread ?? fallback).foregroundStyle(WaveInk.text))\(Text(parts?.project.map { "  \($0)" } ?? "").font(WaveInk.font(15, .medium)).foregroundStyle(WaveInk.secondary))")
                    .lineLimit(1)
                    .truncationMode(.tail)
                if chevron { chevronIcon }
            }
            .font(WaveInk.font(17, .bold))
        }
    }

    private var chevronIcon: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(WaveInk.secondary)
    }

    private var statusText: (String, Color)? {
        let c = model.connection
        if let error = model.prepareError { return (error, WaveInk.coral) }
        if model.preparing { return ("Preparing the image\u{2026}", WaveInk.secondary) }
        switch model.delivery.phase {
        case .idle:
            if !c.signedIn { return (c.message ?? "Share works without an account.", WaveInk.secondary) }
            if c.needsSupervisedAccess { return ("This sign-in cannot send. Reconnect with Supervised access.", WaveInk.coral) }
            if let error = c.loadError { return (error, WaveInk.coral) }
            if model.thread?.blocked == true { return ("This thread waits on a question. Answer it in T3 Code first.", WaveInk.coral) }
            if model.thread == nil {
                #if DEBUG
                if model.debugRun != nil { return T3ReviewCopy.sendsHint(label: model.source?.label).map { ($0, WaveInk.secondary) } }
                #endif
                return (model.pinned ? "Loading this thread\u{2026}" : "Pick the thread that should get this review.", WaveInk.secondary)
            }
            return model.source.flatMap { T3ReviewCopy.marksLine(label: $0.label) }.map { ($0, WaveInk.secondary) }
        case .uploading: return ("Uploading the image\u{2026}", WaveInk.secondary)
        case .delivering: return ("Sending to the thread\u{2026}", WaveInk.secondary)
        case .waiting: return ("Sent. Waiting for the reply\u{2026}", WaveInk.text)
        case .replied(_, let outcome):
            if outcome.status == "completed" { return revisionStatus(replied: outcome.reply != nil) }
            return (T3RunWords.ended(outcome.status), WaveInk.text)
        case .needsInput: return ("Sent. The agent asked a question. Answer it in T3 Code.", WaveInk.coral)
        case .stopped(_, let message): return (message, WaveInk.text)
        case .uncertain(let message): return (message, WaveInk.coral)
        case .failed(let message): return (message, WaveInk.coral)
        }
    }

    private func revisionStatus(replied: Bool) -> (String, Color) {
        let fallback = replied ? "Sent. The agent replied." : "Sent. The run ended without a reply."
        switch model.revision?.phase {
        case .looking?: return ("Replied. Looking for the new image\u{2026}", WaveInk.text)
        case .found?: return model.revisionImage == nil ? ("Replied. Loading the new image\u{2026}", WaveInk.text) : ("Replied with a new image.", Theme.success)
        case .textOnly?: return (replied ? "Replied in words. No new image yet." : "The run ended without a reply or image.", WaveInk.text)
        case .unmatched?: return ("\(fallback) Open the thread to see any new image.", WaveInk.text)
        case .unavailable(let problem)?: return ("Replied. \(problem.message)", problem.fix == .pair ? WaveInk.secondary : WaveInk.coral)
        default: return (fallback, Theme.success)
        }
    }

    @ViewBuilder
    private func status(lines: Int) -> some View {
        if let (text, color) = statusText {
            Text(text)
                .font(WaveInk.font(15, .medium))
                .foregroundStyle(color)
                .lineLimit(lines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: lines > 1)
                .transaction { $0.animation = nil }
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    @ViewBuilder
    private var action: some View {
        if model.connection.needsSupervisedAccess && model.delivery.canSend {
            small("Reconnect") { model.connection.reconnectWithSupervisedAccess() }
        } else { switch model.delivery.phase {
        case .uploading, .waiting:
            small(model.delivery.phase == .uploading ? "Cancel" : "Stop waiting") { model.delivery.cancel() }
        case .replied(_, let outcome) where outcome.status == "completed":
            HStack(spacing: Space.s8) {
                if model.revisionImage != nil {
                    small("See revision") { model.showRevision = true }
                } else if let revision = model.revision, !revision.looking, revision.revision == nil, revision.phase != .unmatched {
                    if case .unavailable(let problem) = revision.phase, problem.fix == .pair {
                        small("Pair") { model.showPairing = true }
                    } else {
                        icon("arrow.clockwise", label: "Check for a new image") { model.refreshRevision() }
                    }
                }
                if outcome.reply != nil, model.revisionImage == nil { small("Read reply") { model.showReply = true } }
            }
        case .replied(_, let outcome) where outcome.reply != nil:
            small("Read reply") { model.showReply = true }
        case .needsInput, .stopped:
            small("Check again") { model.checkAgain() }
        case .uncertain:
            small("Check thread") { model.checkAgain() }
        default:
            EmptyView()
        } }
    }

    private func icon(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(WaveInk.text)
                .frame(width: 44, height: 44)
                .background(WaveInk.surface, in: Circle())
        }
        .buttonStyle(ChromePressStyle())
        .accessibilityLabel(label)
    }

    private func small(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(WaveInk.font(16, .bold))
            .foregroundStyle(WaveInk.text)
            .padding(.horizontal, Space.s12)
            .frame(minHeight: 44)
            .background(WaveInk.surface, in: Capsule())
            .buttonStyle(ChromePressStyle())
            .fixedSize()
    }
}

struct T3ConnectSheet: View {
    let connection: T3Connection
    let done: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Text("Connect T3 Code")
                        .font(WaveInk.font(30, .bold))
                        .tracking(-1)
                        .foregroundStyle(WaveInk.text)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your marks stay as they are. You choose the thread and tap Send yourself.")
                        .padFont(.body)
                        .foregroundStyle(Theme.textSecondary)
                    T3SignInCard(connection: connection)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(Space.screen)
            }
            .background(WaveInk.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: connection.signedIn) { _, signedIn in
            if signedIn { done() }
        }
    }
}

struct T3ReplySheet: View {
    let destination: String
    let reply: String
    let done: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                T3MarkdownView(text: reply, size: 18)
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(Space.screen)
            }
            .background(WaveInk.background.ignoresSafeArea())
            .navigationTitle(destination)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) }
            }
        }
        .preferredColorScheme(.dark)
    }
}

enum T3RunWords {
    static func ended(_ status: String) -> String {
        switch status.lowercased() {
        case "failed", "error", "errored": "Sent. The run failed. Open the thread in T3 Code."
        case "cancelled", "canceled", "interrupted", "stopped", "aborted": "Sent. The run stopped before it finished."
        case "rolled_back": "Sent. The agent rolled back its changes."
        default: "Sent. The run ended without a result."
        }
    }

    static func excerpt(_ reply: String) -> String {
        T3MarkdownBlock.parse(reply).compactMap { block -> String? in
            switch block {
            case .heading(_, let text), .paragraph(let text), .bullet(let text), .quote(let text): text
            case .numbered(let n, let text): "\(n). \(text)"
            case .code, .rule: nil
            }
        }
        .joined(separator: " ")
    }
}

struct T3ReplyExcerpt: View {
    let reply: String
    let lines: Int

    var body: some View {
        Text(attributed)
            .font(WaveInk.font(16, .medium))
            .foregroundStyle(WaveInk.text)
            .lineLimit(lines)
            .truncationMode(.tail)
            .multilineTextAlignment(.leading)
    }

    private var attributed: AttributedString {
        let text = T3RunWords.excerpt(reply)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
