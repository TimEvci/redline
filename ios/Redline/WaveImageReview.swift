import PhotosUI
import SwiftUI

struct LocalReview: Identifiable {
    let item: Item
    let image: UIImage
    var id: String { item.id }
    let recovery: ReviewRecovery?

    init(_ image: UIImage, title: String = "Image review", fromThread: Bool = false, recovery: ReviewRecovery? = nil) {
        self.recovery = recovery
        self.image = image
        item = Item(
            id: recovery?.entry.id.uuidString ?? UUID().uuidString,
            title: title,
            note: fromThread ? "Mark it and talk. Then send it back to this thread." : "Mark the image, then share a copy.",
            createdAt: IsoDate.string(Date()),
            status: "pending",
            imageSize: Size(w: image.size.width, h: image.size.height),
            imageUrl: "",
            annotatedUrl: nil,
            reviewedAt: nil,
            project: fromThread ? T3ReviewCopy.threadOrigin : nil
        )
    }
}

struct T3ReviewTarget: Identifiable {
    let id = UUID()
    let review: LocalReview
    let source: T3ReviewSource?

    init(review: LocalReview) {
        self.review = review
        source = review.recovery?.entry.source
    }

    init(image: UIImage, title: String, source: T3ReviewSource? = nil) {
        review = LocalReview(image, title: T3ReviewCopy.title(for: title), fromThread: source != nil)
        self.source = source
    }
}

struct T3ReviewFlow: View {
    @State var target: T3ReviewTarget
    let threadId: String
    let close: () -> Void

    var body: some View {
        WaveImageReview(review: target.review, threadId: threadId, source: target.source, next: { target = $0 }, close: close)
            .id(target.id)
    }
}

struct WaveImageReview: View {
    let review: LocalReview
    var threadId: String? = nil
    var source: T3ReviewSource? = nil
    var next: ((T3ReviewTarget) -> Void)? = nil
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var result: SampleResult?
    @State private var failed = false
    @State private var t3: T3SendModel?

    var body: some View {
        NavigationStack {
            ReviewView(item: review.item, demo: .init(close: close, send: { body in
                let output = SampleResult(body: body)
                if output.image == nil { failed = true } else { result = output }
            }, image: review.image, t3: t3, recovery: review.recovery))
        }
        .onAppear {
            guard t3 == nil else { return }
            let model = T3SendModel(connection: app.t3, device: app.device, source: source,
                                    nonce: review.recovery?.entry.nonce ?? "rl-" + UUID().uuidString.prefix(8).lowercased())
            if let threadId, source == nil { model.select(threadId) }
            #if DEBUG
            if threadId == T3DebugLoop.threadId { T3DebugLoop.configure(model, device: app.device) }
            #endif
            if let threadId, review.recovery?.entry.status == .checking {
                model.delivery.restorePending(threadId: threadId)
            }
            t3 = model
        }
        .onChange(of: t3?.delivery.phase) { old, new in
            t3?.track()
            T3SendFeedback.play(from: old, to: new)
        }
        .onChange(of: app.device.paired) { _, paired in if paired { t3?.pairChanged() } }
        .task(id: t3?.revision?.revision?.id) { await t3?.loadRevision() }
        .onChange(of: t3?.revisionImage != nil) { _, ready in
            if ready { Haptics.success() }
            if ready, t3?.showReply == false { t3?.showRevision = true }
        }
        .sheet(isPresented: Binding(get: { t3?.showPairing ?? false }, set: { t3?.showPairing = $0 })) {
            T3PairSheet { t3?.showPairing = false }
        }
        .fullScreenCover(isPresented: Binding(get: { t3?.showRevision ?? false }, set: { t3?.showRevision = $0 })) {
            if let t3, let revised = t3.revisionImage, let item = t3.revision?.revision {
                T3RevisionView(original: review.image, originalLabel: source?.label ?? "Original", revision: revised, label: item.label,
                               destination: t3.destination, parts: t3.destinationParts, reply: t3.reply, more: next == nil ? nil : {
                    t3.showRevision = false
                    let round = (source?.round ?? 1) + 1
                    next?(T3ReviewTarget(image: revised, title: "Revision", source: T3ReviewSource(
                        threadId: t3.revision?.threadId ?? threadId ?? "", itemId: item.id, label: item.label, round: round)))
                }) { t3.showRevision = false }
            }
        }
        .sheet(isPresented: Binding(get: { t3?.showConnect ?? false }, set: { t3?.showConnect = $0 })) {
            T3ConnectSheet(connection: app.t3) { t3?.showConnect = false }
        }
        .sheet(isPresented: Binding(get: { t3?.showReply ?? false }, set: { t3?.showReply = $0 })) {
            if let t3, case .replied(_, let outcome) = t3.delivery.phase, let reply = outcome.reply {
                T3ReplySheet(destination: t3.destination ?? "T3 Code", reply: reply) { t3.showReply = false }
            }
        }
        .sheet(item: $result) { output in
            if let image = output.image {
                let words = output.steps.flatMap(\.words).joined(separator: "\n")
                ImageShareSheet(image: image, words: words)
            }
        }
        .alert("Couldn’t prepare the image", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }
}

struct ImageShareSheet: UIViewControllerRepresentable {
    let image: UIImage
    let words: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = [image]
        if !words.isEmpty { items.append(words) }
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension T3SendFeedback {
    @MainActor
    static func play(from old: T3SendPhase?, to new: T3SendPhase?) {
        switch cue(from: old, to: new) {
        case .delivered?: Haptics.light()
        case .problem?: Haptics.error()
        case nil: break
        }
    }
}
