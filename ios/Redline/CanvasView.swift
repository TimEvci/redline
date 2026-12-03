import PencilKit
import SwiftUI
import UIKit

@MainActor
@Observable
final class ZoomModel {
    var isOffFit = false
    @ObservationIgnored weak var scroll: UIScrollView?

    func fit() {
        guard let scroll else { return }
        scroll.setZoomScale(scroll.minimumZoomScale, animated: true)
    }
}

@MainActor
@Observable
final class CanvasModel {
    let canvas = PKCanvasView()
    let zoom = ZoomModel()
    private(set) var hasDrawing = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    @ObservationIgnored weak var badgeHost: UIView?
    @ObservationIgnored private var badges: [UIView] = []
    @ObservationIgnored var speech: [SpokenSegment] = [] {
        didSet { layoutBadges() }
    }

    func refresh() {
        hasDrawing = !canvas.drawing.strokes.isEmpty
        canUndo = canvas.undoManager?.canUndo ?? false
        canRedo = canvas.undoManager?.canRedo ?? false
        layoutBadges()
    }

    private func layoutBadges() {
        badges.forEach { $0.removeFromSuperview() }
        badges = []
        guard let host = badgeHost, !speech.isEmpty else { return }
        let strokes = canvas.drawing.strokes
        var perAnchor: [Int: Int] = [:]
        for segment in speech {
            let anchor = strokes.enumerated()
                .filter { $0.element.path.creationDate <= segment.end }
                .max { $0.element.path.creationDate < $1.element.path.creationDate }
            guard let anchor else { continue }
            let n = perAnchor[anchor.offset, default: 0]
            perAnchor[anchor.offset] = n + 1
            let size: CGFloat = 24
            let bounds = anchor.element.renderBounds
            let x = min(max(4, bounds.maxX + 4 + CGFloat(n) * (size + 4)), host.bounds.width - size - 4)
            let y = min(max(4, bounds.minY - size - 4), host.bounds.height - size - 4)
            let badge = UIView(frame: CGRect(x: x, y: y, width: size, height: size))
            badge.backgroundColor = Theme.surfaceUI
            badge.layer.cornerRadius = size / 2
            badge.layer.borderWidth = 1
            badge.layer.borderColor = Theme.separatorUI.resolvedColor(with: host.traitCollection).cgColor
            badge.isUserInteractionEnabled = false
            badge.isAccessibilityElement = false
            let icon = UIImageView(image: UIImage(
                systemName: "bubble.left.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            ))
            icon.tintColor = Theme.textSecondaryUI
            icon.contentMode = .center
            icon.frame = badge.bounds
            badge.addSubview(icon)
            host.addSubview(badge)
            badges.append(badge)
        }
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
    let interactive: Bool
    @Environment(\.colorScheme) private var colorScheme

    private static let fitPadding: CGFloat = 24

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> ZoomScrollView {
        let imageSize = CanvasLayout.imageSize(pixels: image.size)
        let content = interactive ? CanvasLayout.contentSize(pixels: image.size) : imageSize
        let scroll = ZoomScrollView()
        scroll.backgroundColor = Theme.surfaceSunkenUI
        scroll.delegate = context.coordinator
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.bouncesZoom = true
        scroll.contentInsetAdjustmentBehavior = .never

        let container = UIView(frame: CGRect(origin: .zero, size: content))
        container.backgroundColor = Theme.paperUI
        container.overrideUserInterfaceStyle = .light
        container.layer.shadowColor = UIColor.black.cgColor
        container.layer.shadowRadius = 24
        container.layer.shadowOffset = CGSize(width: 0, height: 8)
        container.layer.shadowPath = UIBezierPath(rect: container.bounds).cgPath

        let imageView = UIImageView(image: image)
        imageView.frame = CGRect(origin: .zero, size: imageSize)
        container.addSubview(imageView)

        if interactive {
            let margin = content.width - imageSize.width
            let hairline = UIView(frame: CGRect(x: imageSize.width, y: 0, width: 1, height: content.height))
            hairline.backgroundColor = Theme.light(Theme.separatorUI)
            container.addSubview(hairline)
            let label = UILabel()
            label.text = "Notes"
            label.font = .systemFont(ofSize: 15, weight: .medium)
            label.textColor = Theme.light(Theme.textTertiaryUI).withAlphaComponent(0.7)
            label.frame = CGRect(x: imageSize.width + 20, y: 16, width: margin - 40, height: 22)
            container.addSubview(label)

            let canvas = model.canvas
            canvas.frame = container.bounds
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.isScrollEnabled = false
            canvas.drawingPolicy = UIDevice.current.userInterfaceIdiom == .pad ? .pencilOnly : .anyInput
            let pen = PKToolPickerInkingItem(type: .pen, color: Theme.light(Theme.accentUI), width: PKInkingTool.InkType.pen.validWidthRange.upperBound)
            canvas.tool = pen.inkingTool
            canvas.delegate = context.coordinator
            container.addSubview(canvas)
            model.badgeHost = container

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
        }

        scroll.addSubview(container)
        scroll.contentSize = content
        context.coordinator.container = container
        context.coordinator.scroll = scroll
        model.zoom.scroll = scroll
        scroll.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.updateFit(padding: Self.fitPadding)
        }

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delegate = context.coordinator
        doubleTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        if UIDevice.current.userInterfaceIdiom == .pad { scroll.addGestureRecognizer(doubleTap) }
        return scroll
    }

    func updateUIView(_ uiView: ZoomScrollView, context: Context) {
        context.coordinator.container?.layer.shadowOpacity = Theme.shadowOpacity(dark: colorScheme == .dark)
    }

    static func dismantleUIView(_ uiView: ZoomScrollView, coordinator: Coordinator) {
        coordinator.picker?.setVisible(false, forFirstResponder: coordinator.model.canvas)
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate, PKCanvasViewDelegate {
        let model: CanvasModel
        var container: UIView?
        var scroll: UIScrollView?
        var picker: PKToolPicker?
        private var lastBounds: CGSize = .zero
        private var fitted = false

        init(model: CanvasModel) { self.model = model }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { container }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { model.refresh() }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            publishFit()
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll, let container else { return }
            let fit = scroll.minimumZoomScale
            if scroll.zoomScale > fit * 1.05 {
                scroll.setZoomScale(fit, animated: true)
                return
            }
            let target = min(fit * 2, scroll.maximumZoomScale)
            let p = gesture.location(in: container)
            let size = CGSize(width: scroll.bounds.width / target, height: scroll.bounds.height / target)
            scroll.zoom(
                to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height),
                animated: true
            )
        }

        func updateFit(padding: CGFloat) {
            guard let scroll, let container else { return }
            let bounds = scroll.bounds.size
            guard bounds.width > 0, bounds.height > 0, bounds != lastBounds else { return }
            let wasAtFit = !fitted || abs(scroll.zoomScale - scroll.minimumZoomScale) < 0.001
            lastBounds = bounds
            let content = container.bounds.size
            let fit = min((bounds.width - padding * 2) / content.width, (bounds.height - padding * 2) / content.height)
            scroll.minimumZoomScale = fit
            scroll.maximumZoomScale = fit * 4
            if wasAtFit { scroll.zoomScale = fit }
            fitted = true
            center()
            publishFit()
        }

        private func publishFit() {
            guard let scroll else { return }
            let off = scroll.zoomScale > scroll.minimumZoomScale * 1.02
            if off != model.zoom.isOffFit {
                DispatchQueue.main.async { [model] in model.zoom.isOffFit = off }
            }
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
