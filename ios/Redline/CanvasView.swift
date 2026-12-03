import PencilKit
import SwiftUI
import UIKit

@MainActor
@Observable
final class CanvasModel {
    let canvas = PKCanvasView()
    private(set) var hasDrawing = false
    private(set) var canUndo = false
    private(set) var canRedo = false

    func refresh() {
        hasDrawing = !canvas.drawing.strokes.isEmpty
        canUndo = canvas.undoManager?.canUndo ?? false
        canRedo = canvas.undoManager?.canRedo ?? false
    }

    func undo() { canvas.undoManager?.undo(); refresh() }
    func redo() { canvas.undoManager?.redo(); refresh() }
}

enum CanvasLayout {
    static func scale(forPixelWidth width: CGFloat) -> CGFloat { max(1, width / 1100) }

    static func imageSize(pixels: CGSize) -> CGSize {
        let k = scale(forPixelWidth: pixels.width)
        return CGSize(width: pixels.width / k, height: pixels.height / k)
    }

    static func contentSize(pixels: CGSize) -> CGSize {
        let size = imageSize(pixels: pixels)
        return CGSize(width: size.width * 1.4, height: size.height)
    }
}

final class ZoomScrollView: UIScrollView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

struct CanvasView: UIViewRepresentable {
    let image: UIImage
    let model: CanvasModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> ZoomScrollView {
        let content = CanvasLayout.contentSize(pixels: image.size)
        let scroll = ZoomScrollView()
        scroll.backgroundColor = .systemGray5
        scroll.delegate = context.coordinator
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.bouncesZoom = true

        let container = UIView(frame: CGRect(origin: .zero, size: content))
        container.backgroundColor = .white
        let imageView = UIImageView(image: image)
        imageView.frame = CGRect(origin: .zero, size: CanvasLayout.imageSize(pixels: image.size))
        container.addSubview(imageView)

        let canvas = model.canvas
        canvas.frame = container.bounds
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.drawingPolicy = UIDevice.current.userInterfaceIdiom == .pad ? .pencilOnly : .anyInput
        container.overrideUserInterfaceStyle = .light
        let pen = PKToolPickerInkingItem(type: .pen, color: .systemRed, width: 4)
        canvas.tool = pen.inkingTool
        canvas.delegate = context.coordinator
        container.addSubview(canvas)

        scroll.addSubview(container)
        scroll.contentSize = content
        context.coordinator.container = container
        context.coordinator.scroll = scroll
        scroll.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.updateFit()
        }

        let picker = PKToolPicker(toolItems: [
            pen,
            PKToolPickerInkingItem(type: .marker, color: .systemYellow),
            PKToolPickerEraserItem(type: .vector),
            PKToolPickerLassoItem(),
            PKToolPickerRulerItem(),
        ])
        picker.selectedToolItem = pen
        picker.colorUserInterfaceStyle = .light
        picker.addObserver(canvas)
        context.coordinator.picker = picker
        DispatchQueue.main.async {
            canvas.becomeFirstResponder()
            picker.setVisible(true, forFirstResponder: canvas)
        }
        return scroll
    }

    func updateUIView(_ uiView: ZoomScrollView, context: Context) {}

    static func dismantleUIView(_ uiView: ZoomScrollView, coordinator: Coordinator) {
        coordinator.picker?.setVisible(false, forFirstResponder: coordinator.model.canvas)
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, PKCanvasViewDelegate {
        let model: CanvasModel
        var container: UIView?
        var scroll: UIScrollView?
        var picker: PKToolPicker?
        private var lastBounds: CGSize = .zero
        private var fitted = false

        init(model: CanvasModel) { self.model = model }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { container }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { model.refresh() }

        func scrollViewDidZoom(_ scrollView: UIScrollView) { center() }

        func updateFit() {
            guard let scroll, let container else { return }
            let bounds = scroll.bounds.size
            guard bounds.width > 0, bounds.height > 0, bounds != lastBounds else { return }
            let wasAtFit = !fitted || abs(scroll.zoomScale - scroll.minimumZoomScale) < 0.001
            lastBounds = bounds
            let content = container.bounds.size
            let fit = min(bounds.width / content.width, bounds.height / content.height)
            scroll.minimumZoomScale = fit
            scroll.maximumZoomScale = fit * 4
            if wasAtFit { scroll.zoomScale = fit }
            fitted = true
            center()
        }

        private func center() {
            guard let scroll, let container else { return }
            let frame = container.frame
            let dx = max(0, (scroll.bounds.width - frame.width) / 2)
            let dy = max(0, (scroll.bounds.height - frame.height) / 2)
            scroll.contentInset = UIEdgeInsets(top: dy, left: dx, bottom: dy, right: dx)
        }
    }
}
