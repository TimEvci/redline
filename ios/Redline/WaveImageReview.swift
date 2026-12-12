import PhotosUI
import SwiftUI

struct LocalReview: Identifiable {
    let item: Item
    let image: UIImage
    var id: String { item.id }

    init(_ image: UIImage) {
        self.image = image
        item = Item(
            id: UUID().uuidString,
            title: "Image review",
            note: "Mark the image, then share a copy.",
            createdAt: IsoDate.string(Date()),
            status: "pending",
            imageSize: Size(w: image.size.width, h: image.size.height),
            imageUrl: "",
            annotatedUrl: nil,
            reviewedAt: nil
        )
    }
}

struct WaveImageReview: View {
    let review: LocalReview
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @State private var result: SampleResult?
    @State private var confirmClose = false
    @State private var failed = false
    @State private var t3: T3SendModel?

    var body: some View {
        NavigationStack {
            ReviewView(item: review.item, demo: .init(close: { confirmClose = true }, send: { body in
                let output = SampleResult(body: body)
                if output.image == nil { failed = true } else { result = output }
            }, image: review.image, t3: t3))
        }
        .onAppear { if t3 == nil { t3 = T3SendModel(connection: app.t3) } }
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
        .alert("Close image?", isPresented: $confirmClose) {
            Button("Keep editing", role: .cancel) {}
            Button("Close", role: .destructive, action: close)
        } message: {
            Text(closeMessage)
        }
        .alert("Couldn’t prepare the image", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }
}

extension WaveImageReview {
    private var closeMessage: String {
        let kept = "This review won\u{2019}t be saved in Drafts. Your original image stays unchanged."
        guard let t3 else { return kept }
        switch t3.delivery.phase {
        case .uploading, .delivering:
            return "Redline is still sending. If you close now, the result may stay unknown. " + kept
        case .uncertain:
            return "Redline could not confirm the send. Check the thread in T3 Code. " + kept
        default:
            if let destination = t3.destination, t3.delivery.phase.sent != nil { return "Sent to \(destination). " + kept }
            return kept
        }
    }
}

private struct ImageShareSheet: UIViewControllerRepresentable {
    let image: UIImage
    let words: String

    func makeUIViewController(context: Context) -> UIActivityViewController {
        var items: [Any] = [image]
        if !words.isEmpty { items.append(words) }
        return UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
