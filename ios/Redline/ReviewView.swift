import PencilKit
import SwiftUI
import UIKit

struct ReviewView: View {
    let item: Item

    @Environment(AppModel.self) private var app
    @State private var canvas = CanvasModel()
    @State private var image: UIImage?
    @State private var loadError: String?
    @State private var sending = false
    @State private var sendError: String?

    var body: some View {
        VStack(spacing: 0) {
            if !item.note.isEmpty {
                Text(item.note)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
            ZStack {
                Color(.systemGray5)
                content
            }
        }
        .navigationTitle(item.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !item.isDone { reviewToolbar } }
        .alert("Send failed", isPresented: Binding(get: { sendError != nil }, set: { if !$0 { sendError = nil } })) {
            Button("Retry") { Task { await send() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(sendError ?? "")
        }
        .task {
            await loadImage()
            #if DEBUG
            await autoSend()
            #endif
        }
    }

    @ViewBuilder
    private var content: some View {
        if let image {
            if item.isDone {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else {
                CanvasView(image: image, model: canvas)
            }
        } else if let loadError {
            ContentUnavailableView {
                Label("Could not load image", systemImage: "photo")
            } description: {
                Text(loadError)
            } actions: {
                Button("Retry") { Task { await loadImage() } }
            }
        } else {
            ProgressView()
        }
    }

    @ToolbarContentBuilder
    private var reviewToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { canvas.undo() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                .disabled(!canvas.canUndo || sending)
            Button { canvas.redo() } label: { Label("Redo", systemImage: "arrow.uturn.forward") }
                .disabled(!canvas.canRedo || sending)
            if sending {
                ProgressView()
            } else {
                Button("Send") { Task { await send() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canvas.hasDrawing || image == nil)
            }
        }
    }

    private func loadImage() async {
        loadError = nil
        do {
            let data = item.isDone ? try await app.api.annotated(item) : try await app.api.image(item)
            guard let decoded = UIImage(data: data) else { throw ApiError(message: "The image is unreadable.") }
            image = Composer.normalized(decoded)
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func send() async {
        guard let image, !sending else { return }
        sending = true
        defer { sending = false }
        do {
            let body = try Composer.body(image: image, drawing: canvas.canvas.drawing)
            try await app.api.send(item.id, body: body)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            app.selection = nil
            await app.refresh()
        } catch {
            sendError = error.localizedDescription
        }
    }

    #if DEBUG
    private func autoSend() async {
        guard app.debugAutoSend, !item.isDone, let image else { return }
        let size = CanvasLayout.imageSize(pixels: image.size)
        func line(_ a: CGPoint, _ b: CGPoint) -> PKStroke {
            let points = (0...20).map { i -> PKStrokePoint in
                let t = CGFloat(i) / 20
                return PKStrokePoint(
                    location: CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t),
                    timeOffset: Double(i) * 0.01,
                    size: CGSize(width: 4, height: 4),
                    opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2
                )
            }
            let path = PKStrokePath(controlPoints: points, creationDate: Date())
            return PKStroke(ink: PKInk(.pen, color: .systemRed), path: path)
        }
        try? await Task.sleep(for: .seconds(1))
        canvas.canvas.drawing = PKDrawing(strokes: [
            line(CGPoint(x: 0, y: 0), CGPoint(x: size.width, y: size.height)),
            line(CGPoint(x: size.width + 20, y: 40), CGPoint(x: size.width + 200, y: 120)),
        ])
        canvas.refresh()
        try? await Task.sleep(for: .seconds(2))
        await send()
    }
    #endif
}
