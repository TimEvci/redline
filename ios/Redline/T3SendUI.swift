import SwiftUI
import UIKit

@MainActor
@Observable
final class T3SendModel {
    nonisolated static let maxBytes = 9_500_000

    let connection: T3Connection
    let delivery: T3Delivery
    private(set) var threadId: String?
    var showConnect = false
    var showReply = false
    private(set) var prepareError: String?
    var preparing: Bool { delivery.preparing }

    init(connection: T3Connection, nonce: String = "rl-" + UUID().uuidString.prefix(8).lowercased()) {
        self.connection = connection
        delivery = T3Delivery(nonce: nonce)
    }

    var thread: T3Thread? { connection.thread(threadId) }

    var destination: String? {
        guard let thread else { return nil }
        let project = connection.project(thread.projectId)?.title
        return [project, thread.title].compactMap { $0 }.joined(separator: " \u{203A} ")
    }

    var ready: Bool {
        guard connection.signedIn, let thread, !thread.blocked, !preparing else { return false }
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
        guard !delivery.bound else { return }
        Haptics.selection()
        threadId = id
        connection.remember(id)
    }

    func restore() {
        guard threadId == nil, let last = connection.lastThreadId, connection.thread(last) != nil else { return }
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
        guard preparing, let threadId = delivery.threadId, let reviewer = connection.reviewer else { return }
        let nonce = delivery.nonce
        let draft = await Task.detached(priority: .userInitiated) { Self.draft(body, nonce: nonce) }.value
        guard let draft else {
            prepareError = "Couldn\u{2019}t prepare the image. Nothing was sent."
            return
        }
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

    nonisolated static func draft(_ body: ReviewBody, nonce: String) -> T3ReviewDraft? {
        guard let png = Data(base64Encoded: body.annotatedPng), let image = UIImage(data: png) else { return nil }
        let words = SampleResult(body: body).steps.flatMap(\.words).filter { !$0.isEmpty }
        guard let encoded = encode(png: png, image: image) else { return nil }
        return T3ReviewDraft(nonce: nonce, image: encoded.image, imageWidth: encoded.width, imageHeight: encoded.height,
                             transcript: words, capture: nil, targets: [], move: nil)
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

    var body: some View {
        Group {
            switch style {
            case .side: side
            case .panel: panel
            case .dock: dock
            }
        }
        .task(id: model.connection.signedIn) {
            if model.connection.signedIn, model.connection.projects.isEmpty { await model.refresh() } else { model.restore() }
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Send to T3 Code")
                .font(WaveInk.font(15, .medium))
                .foregroundStyle(WaveInk.secondary)
            destination
            status(lines: 3)
            if case .replied(_, let outcome) = model.delivery.phase, let reply = outcome.reply, !reply.isEmpty {
                Text(reply)
                    .font(WaveInk.font(16, .medium))
                    .foregroundStyle(WaveInk.text)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.s12)
                    .background(WaveInk.surface, in: RoundedRectangle.smooth(14))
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
            status(lines: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s8) {
                destination
                action
            }
            status(lines: 1)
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
                HStack(spacing: 6) {
                    Text("To")
                        .foregroundStyle(WaveInk.secondary)
                    Text(model.destination ?? (c.loading ? "Loading threads\u{2026}" : "Choose a thread"))
                        .foregroundStyle(WaveInk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !model.delivery.bound {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(WaveInk.secondary)
                    }
                }
                .font(WaveInk.font(17, .bold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .disabled(model.delivery.bound)
            .accessibilityLabel("Destination")
            .accessibilityValue(model.destination.map { "T3 Code, \($0)" } ?? "No thread chosen")
        }
    }

    private var statusText: (String, Color)? {
        let c = model.connection
        if let error = model.prepareError { return (error, WaveInk.coral) }
        if model.preparing { return ("Preparing the image\u{2026}", WaveInk.secondary) }
        switch model.delivery.phase {
        case .idle:
            if !c.signedIn { return (c.message ?? "Share works without an account.", WaveInk.secondary) }
            if let error = c.loadError { return (error, WaveInk.coral) }
            if model.thread?.blocked == true { return ("This thread waits on a question. Answer it in T3 Code first.", WaveInk.coral) }
            if model.thread == nil { return ("Pick the thread that should get this review.", WaveInk.secondary) }
            return ("Sends the marked image and your words. Image only, no page map.", WaveInk.secondary)
        case .uploading: return ("Uploading the image\u{2026}", WaveInk.secondary)
        case .delivering: return ("Sending to the thread\u{2026}", WaveInk.secondary)
        case .waiting: return ("Sent. Waiting for the reply\u{2026}", WaveInk.text)
        case .replied(_, let outcome):
            if outcome.status == "completed" { return (outcome.reply == nil ? "Sent. The run ended without a reply." : "Sent. The agent replied.", Theme.success) }
            return ("Sent. The run ended as \(outcome.status.replacingOccurrences(of: "_", with: " ")).", WaveInk.text)
        case .needsInput: return ("Sent. The agent asked a question. Answer it in T3 Code.", WaveInk.coral)
        case .stopped(_, let message): return (message, WaveInk.text)
        case .uncertain(let message): return (message, WaveInk.coral)
        case .failed(let message): return (message, WaveInk.coral)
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
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    @ViewBuilder
    private var action: some View {
        switch model.delivery.phase {
        case .uploading, .waiting:
            small(model.delivery.phase == .uploading ? "Cancel" : "Stop waiting") { model.delivery.cancel() }
        case .replied(_, let outcome) where outcome.reply != nil:
            small("Read reply") { model.showReply = true }
        case .needsInput, .stopped:
            small("Check again") { model.checkAgain() }
        case .uncertain:
            small("Check thread") { model.checkAgain() }
        default:
            EmptyView()
        }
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

struct T3ConnectCard: View {
    @Bindable var connection: T3Connection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch connection.state {
            case .signedIn(let credential):
                HStack(spacing: Space.s12) {
                    StatusLabel(text: "Signed in", color: Theme.success)
                        .padFont(.body)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Button("Sign out") { connection.signOut() }
                        .padFont(.meta, weight: 500)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(ChromePressStyle())
                }
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 52)
                divider
                ServerAddress(text: credential.endpoint.absoluteString, expands: true)
                    .padding(.horizontal, Space.s16)
                    .frame(minHeight: 52)
                divider
                Text(summary)
                    .padFont(.note)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.horizontal, Space.s16)
                    .padding(.vertical, Space.s12)
            case .signingIn:
                HStack(spacing: Space.s12) {
                    ProgressView()
                    Text("Finish signing in in the browser\u{2026}")
                        .padFont(.body)
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 0)
                    Button("Cancel") { connection.cancelSignIn() }
                        .padFont(.meta, weight: 500)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(minHeight: 44)
                        .buttonStyle(ChromePressStyle())
                }
                .padding(.horizontal, Space.s16)
                .frame(minHeight: 56)
            case .signedOut:
                VStack(alignment: .leading, spacing: Space.s12) {
                    TextField("https://your-t3-address/mcp", text: $connection.endpointText)
                        .font(.mono(.callout))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { connection.signIn() }
                        .padding(.horizontal, Space.s12)
                        .frame(minHeight: 48)
                        .background(Theme.surfaceSunken, in: RoundedRectangle.smooth(Radius.field))
                        .accessibilityLabel("T3 Code MCP URL")
                    if let problem = connection.endpointProblem ?? connection.message {
                        Text(problem)
                            .padFont(.note)
                            .foregroundStyle(connection.endpointProblem == nil && connection.message == "Sign-in cancelled." ? Theme.textSecondary : Theme.danger)
                    }
                    Button("Sign in with T3 Code") { connection.signIn() }
                        .buttonStyle(PrimaryButtonStyle(fullWidth: true))
                        .disabled(T3Connection.endpoint(from: connection.endpointText) == nil)
                    Text("In T3 Code, open Settings \u{203A} Sharing & access and copy the MCP URL. Sign-in opens in the browser. Redline never sends until you tap Send.")
                        .padFont(.note)
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(Space.s16)
            }
        }
        .background(Theme.surface, in: RoundedRectangle.smooth(Radius.card))
        .hairlineBorder(RoundedRectangle.smooth(Radius.card))
        .animation(.easeOut(duration: 0.2), value: connection.state)
    }

    private var summary: String {
        if connection.loading { return "Loading your projects\u{2026}" }
        if let error = connection.loadError { return error }
        let count = connection.threads.values.reduce(0) { $0 + $1.count }
        let threads = count == 1 ? "1 thread" : "\(count) threads"
        return "\(threads) ready. Pick one in Preview, then tap Send."
    }

    private var divider: some View {
        Rectangle().fill(Theme.separator).frame(height: Line.hairline).padding(.leading, Space.s16)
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
                    T3ConnectCard(connection: connection)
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
                Text(reply)
                    .font(WaveInk.font(18, .medium))
                    .foregroundStyle(WaveInk.text)
                    .textSelection(.enabled)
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
