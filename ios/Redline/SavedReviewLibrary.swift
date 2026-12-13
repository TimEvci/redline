import PencilKit
import SwiftUI

@MainActor @Observable
final class SavedReviewLibrary {
    private let files: ReviewFiles
    private(set) var entries: [SavedReview] = []
    var error: String?

    init() {
        var folder = "ImageReviews"
        #if DEBUG
        if T3DebugLoop.enabled { folder = "SampleReviews" }
        #endif
        files = ReviewFiles(root: URL.applicationSupportDirectory.appendingPathComponent(folder))
        do { entries = try files.list() }
        catch { self.error = "Couldn’t open saved reviews." }
    }

    func save(_ entry: SavedReview, image: UIImage) throws {
        try files.save(entry) {
            guard let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
            return data
        }
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
    }

    func remove(_ entry: SavedReview) throws {
        try files.remove(entry.id)
        entries.removeAll { $0.id == entry.id }
    }

    func reopen(_ entry: SavedReview) throws -> LocalReview {
        guard let image = UIImage(data: try files.image(entry.id)) else { throw CocoaError(.fileReadCorruptFile) }
        let record = try JSONDecoder().decode(ReviewRecord.self, from: entry.record)
        guard record.version == ReviewRecord.current, record.pixelWidth == image.size.width else { throw CocoaError(.fileReadCorruptFile) }
        return LocalReview(image, title: entry.title, fromThread: entry.source != nil,
                           recovery: ReviewRecovery(entry: entry, drawing: try PKDrawing(data: entry.ink), record: record))
    }
}

struct ReviewRecovery {
    let entry: SavedReview
    let drawing: PKDrawing
    let record: ReviewRecord
}

struct SavedReviewList: View {
    let sent: Bool
    let open: (LocalReview) -> Void
    @Environment(AppModel.self) private var app
    @State private var receipt: LocalReview?
    @State private var removing: SavedReview?

    var body: some View {
        let entries = app.library.entries.filter { ($0.status == .sent) == sent }
        if entries.isEmpty {
            WaveLibraryMessage(title: sent ? "Nothing sent yet" : "No drafts",
                               detail: sent ? "Sent reviews will appear here." : "Your marks and words save on this iPad.")
        } else {
            LazyVStack(spacing: 0) {
                ForEach(entries) { entry in
                    HStack {
                        Button {
                            do {
                                let review = try app.library.reopen(entry)
                                if sent { receipt = review }
                                else if let host = entry.environment, host != app.t3.environmentId, entry.thread != nil {
                                    app.library.error = "Connect to the original T3 Code host to resume this review."
                                } else { open(review) }
                            }
                            catch { app.library.error = "Couldn’t open this review. The saved copy is intact." }
                        } label: {
                            HStack(spacing: Space.s16) {
                                Image(systemName: sent ? "paperplane" : "pencil.tip")
                                    .foregroundStyle(WaveInk.accent)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(entry.words.first ?? entry.title).font(WaveInk.font(19, .bold)).lineLimit(2)
                                    Text(entry.status == .checking ? "Check delivery" : entry.destination ?? "On this iPad")
                                        .font(WaveInk.font(15)).foregroundStyle(WaveInk.secondary).lineLimit(1)
                                    Text(entry.modified, style: .relative).font(WaveInk.font(13)).foregroundStyle(WaveInk.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, Space.s16)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(T3LibraryPress())
                        Menu {
                            Button("Remove from iPad", systemImage: "trash", role: .destructive) { removing = entry }
                        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                        .accessibilityLabel("Review options")
                    }
                    Divider()
                }
            }
            .foregroundStyle(WaveInk.text)
            .sheet(item: $receipt) { review in
                if let recovery = review.recovery {
                    NavigationStack {
                        ScrollView {
                            VStack(alignment: .leading, spacing: Space.s16) {
                                Text(recovery.entry.destination ?? review.item.title).font(WaveInk.font(21, .bold))
                                Image(uiImage: review.image).resizable().scaledToFit()
                                    .overlay {
                                        let size = CanvasLayout.imageSize(pixels: review.image.size)
                                        Image(uiImage: recovery.drawing.image(from: CGRect(origin: .zero, size: size), scale: 1))
                                            .resizable().scaledToFit()
                                    }
                                Text(recovery.entry.words.joined(separator: "\n")).font(WaveInk.font(18))
                            }.padding()
                        }
                        .navigationTitle("Sent review")
                        .toolbar { Button("Done") { receipt = nil } }
                    }
                }
            }
            .confirmationDialog("Remove this saved review from this iPad?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { entry in
                Button("Remove", role: .destructive) {
                    do { try app.library.remove(entry) }
                    catch { app.library.error = "Couldn’t remove this review." }
                }
            }
        }
    }
}
