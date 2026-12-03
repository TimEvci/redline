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

    func zoom(to rect: CGRect) {
        guard let scroll, let content = scroll.delegate?.viewForZooming?(in: scroll)?.bounds else { return }
        let minimum = CGSize(width: content.width * 0.3, height: content.height * 0.3)
        var target = rect.insetBy(dx: -48, dy: -48)
        if target.width < minimum.width { target = target.insetBy(dx: (target.width - minimum.width) / 2, dy: 0) }
        if target.height < minimum.height { target = target.insetBy(dx: 0, dy: (target.height - minimum.height) / 2) }
        scroll.zoom(to: target.intersection(content), animated: true)
    }
}

enum OverlayMode {
    case none
    case highlight
    case replay
}

@MainActor
@Observable
final class CanvasModel {
    let canvas = PKCanvasView()
    let zoom = ZoomModel()
    private(set) var hasDrawing = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var revision = 0
    @ObservationIgnored weak var badgeHost: UIView?
    @ObservationIgnored private var badges: [UIView] = []
    @ObservationIgnored private var badgesHidden = false
    @ObservationIgnored var overlay: OverlayLayer?
    @ObservationIgnored var catcher: PencilCatcher?
    @ObservationIgnored private(set) var overlayMode = OverlayMode.none
    @ObservationIgnored var editable = true
    @ObservationIgnored var onBeginDrawing: (() -> Void)?
    @ObservationIgnored var onReplayTouch: (() -> Void)?
    @ObservationIgnored var speech: [SpokenSegment] = [] {
        didSet { layoutBadges() }
    }

    func refresh() {
        revision += 1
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
            badge.isHidden = badgesHidden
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

    var canUndoDeletion: Bool {
        canvas.undoManager?.canUndo == true && canvas.undoManager?.undoActionName == Self.deleteActionName
    }

    static let deleteActionName = "Delete Step"

    func replaceDrawing(_ drawing: PKDrawing, actionName: String) {
        Self.swap(canvas, to: drawing, actionName: actionName)
    }

    private static func swap(_ canvas: PKCanvasView, to drawing: PKDrawing, actionName: String) {
        let previous = canvas.drawing
        canvas.drawing = drawing
        canvas.undoManager?.registerUndo(withTarget: canvas) { target in
            MainActor.assumeIsolated { swap(target, to: previous, actionName: actionName) }
        }
        canvas.undoManager?.setActionName(actionName)
        canvas.delegate?.canvasViewDrawingDidChange?(canvas)
    }

    func showHighlight(selected: [PKStroke], others: [PKStroke]) {
        guard overlayMode != .replay else { return }
        overlay?.showHighlight(selected: selected, others: others)
        overlayMode = .highlight
    }

    func clearHighlight() {
        guard overlayMode == .highlight else { return }
        overlay?.hide()
        overlayMode = .none
    }

    func beginReplay() {
        overlay?.hide()
        overlayMode = .replay
        canvas.isUserInteractionEnabled = false
        catcher?.isUserInteractionEnabled = true
        setBadgesHidden(true)
    }

    func showReplay(_ frame: ReplayFrame, in timeline: ReplayTimeline) {
        guard overlayMode == .replay else { return }
        overlay?.showReplay(key: frame.completed, done: { timeline.strokes(at: frame.completed) }, partial: frame.partial)
    }

    func endReplay() {
        guard overlayMode == .replay else { return }
        overlay?.hide()
        overlayMode = .none
        canvas.isUserInteractionEnabled = editable
        catcher?.isUserInteractionEnabled = false
        setBadgesHidden(false)
    }

    private func setBadgesHidden(_ hidden: Bool) {
        badgesHidden = hidden
        badges.forEach { $0.isHidden = hidden }
    }
}

@MainActor
final class OverlayLayer: UIView {
    private let page: UIImageView
    private let back = PKCanvasView()
    private let front = PKCanvasView()
    private let trail = UIImageView()
    private var backKey: [Int]?
    var zoom: CGFloat = 1

    init(image: UIImage, size: CGSize) {
        page = UIImageView(image: image)
        super.init(frame: CGRect(origin: .zero, size: size))
        backgroundColor = Theme.paperUI
        isUserInteractionEnabled = false
        isHidden = true
        page.frame = bounds
        addSubview(page)
        for canvas in [back, front] {
            canvas.frame = bounds
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.isScrollEnabled = false
            canvas.isUserInteractionEnabled = false
            addSubview(canvas)
        }
        trail.isUserInteractionEnabled = false
        addSubview(trail)
    }

    required init?(coder: NSCoder) { nil }

    func showHighlight(selected: [PKStroke], others: [PKStroke]) {
        back.drawing = PKDrawing(strokes: others)
        back.alpha = 0.25
        backKey = nil
        front.drawing = PKDrawing(strokes: selected)
        trail.image = nil
        isHidden = false
    }

    func showReplay(key: [Int], done: () -> [PKStroke], partial: [PKStroke]) {
        if isHidden || key != backKey {
            back.alpha = 1
            back.drawing = PKDrawing(strokes: done())
            front.drawing = PKDrawing()
            backKey = key
        }
        if partial.isEmpty {
            trail.image = nil
        } else {
            let drawing = PKDrawing(strokes: partial)
            let rect = drawing.bounds.insetBy(dx: -4, dy: -4)
            let scale = min(8, max(1, traitCollection.displayScale * zoom))
            var rendered = UIImage()
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                rendered = drawing.image(from: rect, scale: scale)
            }
            trail.frame = rect
            trail.image = rendered
        }
        isHidden = false
    }

    func hide() {
        isHidden = true
        trail.image = nil
        back.drawing = PKDrawing()
        front.drawing = PKDrawing()
        backKey = nil
    }
}

final class PencilCatcher: UIView {
    var onPencil: (() -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if touches.contains(where: { $0.type == .pencil }) {
            onPencil?()
        } else {
            super.touchesBegan(touches, with: event)
        }
    }
}

enum CanvasLayout {
    static func scale(forPixelWidth width: CGFloat) -> CGFloat { max(1, width / 1100) }

    static func imageSize(pixels: CGSize) -> CGSize {
        let k = scale(forPixelWidth: pixels.width)
        return CGSize(width: pixels.width / k, height: pixels.height / k)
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
        let content = CanvasLayout.imageSize(pixels: image.size)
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
        imageView.frame = CGRect(origin: .zero, size: content)
        container.addSubview(imageView)

        let canvas = model.canvas
        canvas.frame = container.bounds
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.isUserInteractionEnabled = interactive
        canvas.drawingPolicy = UIDevice.current.userInterfaceIdiom == .pad ? .pencilOnly : .anyInput
        let pen = PKToolPickerInkingItem(type: .pen, color: Theme.light(Theme.accentUI), width: PKInkingTool.InkType.pen.validWidthRange.upperBound)
        canvas.tool = pen.inkingTool
        canvas.delegate = context.coordinator
        container.addSubview(canvas)
        model.badgeHost = container
        model.editable = interactive

        let overlay = OverlayLayer(image: image, size: content)
        container.addSubview(overlay)
        let catcher = PencilCatcher(frame: container.bounds)
        catcher.isUserInteractionEnabled = false
        catcher.onPencil = { [weak model] in model?.onReplayTouch?() }
        container.addSubview(catcher)
        model.overlay = overlay
        model.catcher = catcher

        if interactive {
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

        func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { model.onBeginDrawing?() }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            publishFit()
            model.overlay?.zoom = scrollView.zoomScale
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
