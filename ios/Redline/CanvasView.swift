import PencilKit
import SwiftUI
import UIKit

@MainActor
private final class CameraLinkTarget: NSObject {
    var onTick: ((CADisplayLink) -> Void)?

    @objc func tick(_ link: CADisplayLink) { onTick?(link) }
}

@MainActor
@Observable
final class ZoomModel {
    private struct CameraMotion {
        let startTime: CFTimeInterval
        let duration: CFTimeInterval
        let startScale: CGFloat
        let endScale: CGFloat
        let startCenter: CGPoint
        let endCenter: CGPoint
        let respectPause: Bool
    }

    var isOffFit = false
    @ObservationIgnored weak var scroll: UIScrollView?
    @ObservationIgnored var recenter: (() -> Void)?
    var leadingReserve: CGFloat = 0
    @ObservationIgnored var followPaused = false {
        didSet { if followPaused { stopCamera() } }
    }
    @ObservationIgnored private var cameraLink: CADisplayLink?
    @ObservationIgnored private let cameraTarget = CameraLinkTarget()
    @ObservationIgnored private var cameraMotion: CameraMotion?

    static var animates: Bool { !UIAccessibility.isReduceMotionEnabled }

    var isAnimatingCamera: Bool { cameraLink != nil }

    func stopCamera() {
        cameraLink?.invalidate()
        cameraLink = nil
        cameraMotion = nil
    }

    func fit() {
        stopCamera()
        guard let scroll else { return }
        scroll.setZoomScale(scroll.minimumZoomScale, animated: Self.animates)
    }

    func fit(animated: Bool) {
        stopCamera()
        guard let scroll, scroll.zoomScale != scroll.minimumZoomScale else { return }
        let targetScale = scroll.minimumZoomScale
        guard animated && Self.animates else {
            scroll.setZoomScale(targetScale, animated: false)
            return
        }
        let center = currentContentCenter(in: scroll)
        animateCamera(toScale: targetScale, center: center, respectPause: false)
    }

    static func targetRect(for rect: CGRect, content: CGRect, leadingObstruction: CGFloat, viewportWidth: CGFloat) -> CGRect {
        let minimum = CGSize(width: content.width * 0.3, height: min(content.width, content.height) * 0.3)
        var target = rect.insetBy(dx: -48, dy: -48)
        if target.width < minimum.width { target = target.insetBy(dx: (target.width - minimum.width) / 2, dy: 0) }
        if target.height < minimum.height { target = target.insetBy(dx: 0, dy: (target.height - minimum.height) / 2) }
        var reserve: CGFloat = 0
        let visible = viewportWidth - leadingObstruction
        if leadingObstruction > 0, visible > viewportWidth * 0.3 {
            reserve = target.width * leadingObstruction / visible
            target.origin.x -= reserve
            target.size.width += reserve
        }
        let allowed = CGRect(x: content.minX - reserve, y: content.minY, width: content.width + reserve, height: content.height)
        return target.intersection(allowed)
    }

    func zoom(to rect: CGRect, leadingObstruction: CGFloat = 0) {
        stopCamera()
        guard let scroll, let content = scroll.delegate?.viewForZooming?(in: scroll)?.bounds else { return }
        leadingReserve = leadingObstruction
        recenter?()
        scroll.zoom(to: Self.targetRect(for: rect, content: content, leadingObstruction: leadingObstruction, viewportWidth: scroll.bounds.width), animated: Self.animates)
    }

    func releaseReserve(animated: Bool) {
        guard leadingReserve > 0, let scroll else { return }
        leadingReserve = 0
        recenter?()
        let minX = -scroll.contentInset.left
        let maxX = max(minX, scroll.contentSize.width + scroll.contentInset.right - scroll.bounds.width)
        let x = min(max(scroll.contentOffset.x, minX), maxX)
        guard x != scroll.contentOffset.x else { return }
        scroll.setContentOffset(CGPoint(x: x, y: scroll.contentOffset.y), animated: animated)
    }

    func spread(_ rect: CGRect, factor: CGFloat, animated: Bool) -> Bool {
        stopCamera()
        guard let scroll, scroll.bounds.width > 0 else { return false }
        let scale = min(scroll.maximumZoomScale, scroll.zoomScale * max(1, factor))
        guard scale > scroll.zoomScale * 1.05 else { return false }
        let size = CGSize(width: scroll.bounds.width / scale, height: scroll.bounds.height / scale)
        let target = CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        scroll.zoom(to: target, animated: animated && Self.animates)
        return true
    }

    func follow(_ rect: CGRect, maxFactor: CGFloat, animated: Bool) {
        guard let scroll, scroll.bounds.width > 0, !followPaused,
              !(scroll.isTracking || scroll.isDragging || scroll.isZooming || scroll.isDecelerating) else { return }
        let padded = rect.insetBy(dx: -48, dy: -48)
        let fit = scroll.minimumZoomScale
        let scale = min(fit * maxFactor, scroll.maximumZoomScale, scroll.bounds.width / padded.width, scroll.bounds.height / padded.height)
        let target = max(fit, scale)
        let endCenter = CGPoint(x: rect.midX, y: rect.midY)
        guard animated && Self.animates else {
            stopCamera()
            applyCamera(in: scroll, scale: target, center: endCenter)
            return
        }
        animateCamera(toScale: target, center: endCenter, respectPause: true)
    }

    private func currentContentCenter(in scroll: UIScrollView) -> CGPoint {
        let scale = max(0.001, scroll.zoomScale)
        return CGPoint(
            x: (scroll.contentOffset.x + scroll.bounds.width / 2) / scale,
            y: (scroll.contentOffset.y + scroll.bounds.height / 2) / scale
        )
    }

    private func applyCamera(in scroll: UIScrollView, scale: CGFloat, center: CGPoint) {
        scroll.setZoomScale(scale, animated: false)
        let minX = -scroll.contentInset.left
        let maxX = max(minX, scroll.contentSize.width + scroll.contentInset.right - scroll.bounds.width)
        let minY = -scroll.contentInset.top
        let maxY = max(minY, scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height)
        let x = min(max(center.x * scale - scroll.bounds.width / 2, minX), maxX)
        let y = min(max(center.y * scale - scroll.bounds.height / 2, minY), maxY)
        scroll.setContentOffset(CGPoint(x: x, y: y), animated: false)
    }

    private func animateCamera(toScale endScale: CGFloat, center endCenter: CGPoint, respectPause: Bool) {
        stopCamera()
        guard let scroll else { return }
        cameraMotion = CameraMotion(
            startTime: CACurrentMediaTime(),
            duration: 0.35,
            startScale: scroll.zoomScale,
            endScale: endScale,
            startCenter: currentContentCenter(in: scroll),
            endCenter: endCenter,
            respectPause: respectPause
        )
        cameraTarget.onTick = { [weak self] link in self?.stepCamera(at: link.timestamp) }
        let link = CADisplayLink(target: cameraTarget, selector: #selector(CameraLinkTarget.tick(_:)))
        link.add(to: .main, forMode: .common)
        cameraLink = link
    }

    private func stepCamera(at now: CFTimeInterval) {
        guard let scroll, let motion = cameraMotion else {
            stopCamera()
            return
        }
        if (motion.respectPause && followPaused) || scroll.isTracking || scroll.isDragging || scroll.isZooming {
            stopCamera()
            return
        }
        let raw = min(1, max(0, (now - motion.startTime) / motion.duration))
        let eased = raw < 0.5 ? 4 * raw * raw * raw : 1 - pow(-2 * raw + 2, 3) / 2
        let t = CGFloat(eased)
        let scale = motion.startScale + (motion.endScale - motion.startScale) * t
        let center = CGPoint(
            x: motion.startCenter.x + (motion.endCenter.x - motion.startCenter.x) * t,
            y: motion.startCenter.y + (motion.endCenter.y - motion.startCenter.y) * t
        )
        applyCamera(in: scroll, scale: scale, center: center)
        if raw >= 1 { stopCamera() }
    }

    #if DEBUG
    private final class ZoomHost: NSObject, UIScrollViewDelegate {
        let content: UIView
        init(content: UIView) { self.content = content }
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { content }
    }

    static func verifyFollow() {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 400)
        let content = UIView(frame: frame)
        let host = ZoomHost(content: content)
        let scroll = UIScrollView(frame: frame)
        scroll.contentSize = frame.size
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 4
        scroll.delegate = host
        scroll.addSubview(content)
        let model = ZoomModel()
        model.scroll = scroll
        let target = CGRect(x: 100, y: 100, width: 50, height: 50)
        model.followPaused = true
        model.follow(target, maxFactor: 2.5, animated: false)
        assert(scroll.zoomScale == 1, "Follow must not move the camera while paused")
        model.followPaused = false
        model.follow(target, maxFactor: 2.5, animated: false)
        assert(scroll.zoomScale > 1, "Follow must zoom in once resumed")
        model.follow(target, maxFactor: 2.5, animated: true)
        if Self.animates {
            assert(model.isAnimatingCamera, "Animated follow drives the camera per frame")
            model.followPaused = true
            assert(!model.isAnimatingCamera, "Pausing follow stops the camera animation")
        }
        model.stopCamera()
        withExtendedLifetime(host) {}
    }
    #endif
}

@MainActor
@Observable
final class CanvasModel {
    let canvas = MarkCanvas()
    let zoom = ZoomModel()
    private(set) var hasDrawing = false
    private(set) var canUndo = false
    private(set) var canRedo = false
    private(set) var revision = 0
    private(set) var toolsVisible = false
    private(set) var isDrawing = false
    private(set) var markEdges: [UUID: CGPoint] = [:]
    private(set) var activeTool = ToolKind.pen
    private(set) var inputMode = InputMode.draw
    @ObservationIgnored var basePanTouchTypes: [NSNumber] = []
    @ObservationIgnored weak var pageView: UIView?
    @ObservationIgnored private var latestMarks: [(id: UUID, rect: CGRect)] = []
    @ObservationIgnored private var settledRects: [UUID: CGRect] = [:]
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored var overlay: OverlayLayer?
    @ObservationIgnored var editable = true
    @ObservationIgnored private(set) var hasSelection = false
    @ObservationIgnored var onBeginDrawing: (() -> Void)?
    @ObservationIgnored var onTapPage: ((UUID?) -> Void)?
    @ObservationIgnored var onPencilTap: (() -> Void)?
    @ObservationIgnored var onPencilSqueeze: (() -> Void)?
    @ObservationIgnored var picker: PKToolPicker?
    @ObservationIgnored var pen: PKToolPickerItem?
    @ObservationIgnored var eraser: PKToolPickerItem?
    @ObservationIgnored var highlighter: PKToolPickerItem?
    @ObservationIgnored var pencilInteraction: UIPencilInteraction?
    @ObservationIgnored private var lastItem: PKToolPickerItem?
    @ObservationIgnored private var currentItem: PKToolPickerItem?
    @ObservationIgnored private var beforeEraser: PKToolPickerItem?
    @ObservationIgnored var zoomScale: CGFloat = 1
    @ObservationIgnored var viewportTop: CGFloat = 0
    private(set) var visiblePage: Int?
    @ObservationIgnored private var pageShownAt = Date.distantPast
    @ObservationIgnored private var pageHideTask: Task<Void, Never>?

    func showPage(_ page: Int) {
        if visiblePage != page { visiblePage = page }
        pageShownAt = .now
        guard pageHideTask == nil else { return }
        pageHideTask = Task { [weak self] in
            while true {
                guard let self, !Task.isCancelled else { return }
                let wait = 1.5 - Date.now.timeIntervalSince(pageShownAt)
                if wait <= 0 {
                    visiblePage = nil
                    pageHideTask = nil
                    return
                }
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    func refresh() {
        #if DEBUG
        Trace.begin("stroke")
        #endif
        revision += 1
        hasDrawing = !canvas.drawing.strokes.isEmpty
        canUndo = canvas.undoManager?.canUndo ?? false
        canRedo = canvas.undoManager?.canRedo ?? false
    }

    func setTools(_ visible: Bool) {
        guard let picker else { return }
        if visible { canvas.becomeFirstResponder() }
        picker.setVisible(visible, forFirstResponder: canvas)
        toolsDidChange(visible)
    }

    func setInputMode(_ mode: InputMode) {
        guard inputMode != mode else { return }
        if mode == .scroll, toolsVisible { setTools(false) }
        inputMode = mode
        syncInputGestures()
    }

    func setHasSelection(_ selected: Bool) {
        guard hasSelection != selected else { return }
        hasSelection = selected
        syncInputGestures()
    }

    func syncInputGestures() {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let config = InputMode.config(mode: inputMode, pad: pad, base: basePanTouchTypes)
        canvas.drawingGestureRecognizer.isEnabled = InputMode.drawingEnabled(mode: inputMode, pad: pad, hasSelection: hasSelection, editable: editable)
        zoom.scroll?.panGestureRecognizer.allowedTouchTypes = config.panTouchTypes
    }

    func toolsDidChange(_ visible: Bool) {
        if !visible, let pen { picker?.selectedToolItem = pen }
        if toolsVisible != visible { toolsVisible = visible }
        syncForeignPencil()
    }

    @ObservationIgnored var ownsPencilTap = false {
        didSet { syncForeignPencil() }
    }

    func syncForeignPencil() {
        let own = ownsPencilTap && toolsVisible
        for interaction in PencilRouting.foreignInteractions(ours: pencilInteraction) { interaction.isEnabled = !own }
    }

    func releaseForeignPencil() {
        for interaction in PencilRouting.foreignInteractions(ours: pencilInteraction) { interaction.isEnabled = true }
    }

    @ObservationIgnored private var feedback: UICanvasFeedbackGenerator?

    private var feedbackGenerator: UICanvasFeedbackGenerator? {
        guard editable else { return nil }
        if feedback == nil { feedback = UICanvasFeedbackGenerator(view: canvas) }
        return feedback
    }

    func setDrawing(_ drawing: Bool) {
        if isDrawing != drawing { isDrawing = drawing }
        if drawing {
            feedbackGenerator?.prepare()
            settleTask?.cancel()
            settleTask = nil
        } else if hasUnsettled {
            scheduleSettle()
        }
    }

    func toolDidChange() {
        guard let item = picker?.selectedToolItem else { return }
        let kind: ToolKind = item === pen ? .pen : item === highlighter ? .highlighter : item === eraser ? .eraser : .other
        if activeTool != kind { activeTool = kind }
        guard item !== currentItem else { return }
        lastItem = currentItem
        currentItem = item
    }

    func select(_ kind: ToolKind) {
        guard let picker else { return }
        switch kind {
        case .pen: if let pen { picker.selectedToolItem = pen }
        case .highlighter: if let highlighter { picker.selectedToolItem = highlighter }
        case .eraser:
            if picker.selectedToolItem !== eraser { switchEraser() }
        case .other: break
        }
    }

    func switchEraser() {
        guard let picker, let eraser else { return }
        if picker.selectedToolItem === eraser {
            picker.selectedToolItem = beforeEraser ?? pen ?? eraser
        } else {
            beforeEraser = picker.selectedToolItem
            picker.selectedToolItem = eraser
        }
    }

    func switchPrevious() {
        guard let picker, let lastItem else { return }
        picker.selectedToolItem = lastItem
    }

    func runPreferredTapAction() { runPreferred(UIPencilInteraction.preferredTapAction) }

    func runPreferredSqueezeAction() { runPreferred(UIPencilInteraction.preferredSqueezeAction) }

    private func runPreferred(_ action: UIPencilPreferredAction) {
        switch action {
        case .switchEraser: switchEraser()
        case .switchPrevious: switchPrevious()
        case .showColorPalette, .showInkAttributes, .showContextualPalette: setTools(!toolsVisible)
        default: break
        }
    }

    private var hasUnsettled: Bool { latestMarks.contains { settledRects[$0.id] == nil } }

    func setMarks(_ marks: [(id: UUID, rect: CGRect)], immediate: Bool) {
        let rectsChanged = marks.map(\.rect) != latestMarks.map(\.rect) || marks.map(\.id) != latestMarks.map(\.id)
        latestMarks = marks
        let current = Dictionary(uniqueKeysWithValues: marks.map { ($0.id, $0.rect) })
        settledRects = settledRects.filter { current[$0.key] == $0.value }
        if immediate {
            settleTask?.cancel()
            settleTask = nil
            settledRects = current
        } else if hasUnsettled, !isDrawing, rectsChanged || settleTask == nil {
            scheduleSettle()
        }
        publishMarkEdges()
    }

    private func scheduleSettle() {
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let self, !isDrawing else { return }
            settleTask = nil
            let fresh = Self.newlySettled(old: settledRects, new: latestMarks)
            settledRects = Dictionary(uniqueKeysWithValues: latestMarks.map { ($0.id, $0.rect) })
            publishMarkEdges()
            if let last = fresh.last, let rect = settledRects[last], let page = pageView {
                feedbackGenerator?.pathCompleted(at: canvas.convert(CGPoint(x: rect.midX, y: rect.midY), from: page))
            }
        }
    }

    static func newlySettled(old: [UUID: CGRect], new: [(id: UUID, rect: CGRect)]) -> [UUID] {
        new.filter { old[$0.id] == nil }.map(\.id)
    }

    #if DEBUG
    static func verifyTarget() {
        let large = UUID(), small = UUID()
        let marks = [large: CGRect(x: 0, y: 0, width: 200, height: 140), small: CGRect(x: 20, y: 30, width: 30, height: 20)]
        assert(MarkTarget.hit(CGPoint(x: 30, y: 40), in: marks, scale: 2) == small)
        assert(MarkTarget.hit(CGPoint(x: 60, y: 40), in: marks, scale: 1) == large)
        assert(MarkTarget.hit(CGPoint(x: 210, y: 40), in: marks, scale: 2) == nil)
        assert(MarkTarget.hit(CGPoint(x: 210, y: 40), in: marks, scale: 1) == large)
        let content = CGRect(x: 0, y: 0, width: 1000, height: 3000)
        let edge = CGRect(x: 0, y: 1000, width: 300, height: 200)
        let plain = ZoomModel.targetRect(for: edge, content: content, leadingObstruction: 0, viewportWidth: 1000)
        assert(plain.origin.x == 0, "Without a card the target stays inside the page")
        let carded = ZoomModel.targetRect(for: edge, content: content, leadingObstruction: 300, viewportWidth: 1000)
        let reserve = (edge.width + 96) * 300 / 700
        assert(carded.origin.x < 0 && carded.origin.x >= -reserve - 0.001, "A left-edge mark with a card reaches left of the page by at most the reserve")
        assert(abs(carded.maxX - plain.maxX) < 0.001, "The right side stays clamped")
    }

    static func verifySettle() {
        let a = UUID(), b = UUID(), c = UUID()
        let rect = CGRect(x: 0, y: 0, width: 10, height: 10)
        let marks = [(id: a, rect: rect), (id: b, rect: rect), (id: c, rect: rect)]
        assert(newlySettled(old: [:], new: marks) == [a, b, c], "Every mark is new when nothing has settled")
        assert(newlySettled(old: [a: rect, c: rect], new: marks) == [b], "Only unsettled marks are new")
        assert(newlySettled(old: [a: rect, b: rect, c: rect], new: marks).isEmpty, "Settled marks are not new")
        assert(newlySettled(old: [a: rect], new: []).isEmpty, "No marks means nothing new")
    }
    #endif

    func mark(at point: CGPoint, scale: CGFloat) -> UUID? {
        MarkTarget.hit(point, in: settledRects, scale: scale)
    }

    func publishMarkEdges() {
        guard let scroll = zoom.scroll, let page = pageView else { return }
        var next: [UUID: CGPoint] = [:]
        for (id, rect) in settledRects {
            let edge = scroll.convert(CGPoint(x: rect.maxX, y: rect.midY), from: page)
            next[id] = CGPoint(x: edge.x - scroll.contentOffset.x, y: edge.y - scroll.contentOffset.y + viewportTop)
        }
        if next != markEdges { markEdges = next }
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
        overlay?.showHighlight(selected: selected, others: others)
    }

    func clearHighlight() {
        overlay?.hide()
    }


}

enum ToolKind {
    case pen, highlighter, eraser, other
}

enum InputMode {
    case draw
    case scroll

    enum Control {
        case hand
        case tool
        case penHold
    }

    static func config(mode: InputMode, pad: Bool, base: [NSNumber]) -> (drawingEnabled: Bool, panTouchTypes: [NSNumber]) {
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        guard pad, mode == .scroll else { return (true, base) }
        return (false, base.contains(pencil) ? base : base + [pencil])
    }

    static func drawingEnabled(mode: InputMode, pad: Bool, hasSelection: Bool, editable: Bool) -> Bool {
        guard editable else { return false }
        if !pad && hasSelection { return false }
        return config(mode: mode, pad: pad, base: []).drawingEnabled
    }

    static func allowDoubleTap(pad: Bool, interactive: Bool) -> Bool {
        pad || !interactive
    }

    static func tap(mode: InputMode, control: Control) -> (mode: InputMode, opensPalette: Bool) {
        switch (mode, control) {
        case (.draw, .hand), (.draw, .penHold): (.scroll, false)
        case (.scroll, .hand), (.scroll, .penHold): (.draw, false)
        case (.draw, .tool): (.draw, true)
        case (.scroll, .tool): (.draw, false)
        }
    }

    #if DEBUG
    static func verify() {
        let direct = NSNumber(value: UITouch.TouchType.direct.rawValue)
        let pencil = NSNumber(value: UITouch.TouchType.pencil.rawValue)
        let scroll = config(mode: .scroll, pad: true, base: [direct])
        assert(!scroll.drawingEnabled && scroll.panTouchTypes.contains(pencil) && scroll.panTouchTypes.contains(direct), "Scroll mode: Pencil pans, drawing is off")
        let draw = config(mode: .draw, pad: true, base: [direct])
        assert(draw.drawingEnabled && !draw.panTouchTypes.contains(pencil) && draw.panTouchTypes == [direct], "Draw mode: drawing is on, Pencil does not pan")
        let phone = config(mode: .scroll, pad: false, base: [direct])
        assert(phone.drawingEnabled && !phone.panTouchTypes.contains(pencil), "Scroll mode does nothing off iPad")
        let pen = tap(mode: .scroll, control: .tool)
        assert(pen.mode == .draw && !pen.opensPalette, "A tool tap in scroll mode only returns to draw")
        assert(tap(mode: .draw, control: .tool) == (.draw, true), "A tool tap in draw mode keeps its palette behaviour")
        assert(tap(mode: .draw, control: .hand).mode == .scroll, "The hand enters scroll mode")
        assert(tap(mode: .scroll, control: .hand).mode == .draw, "A second hand tap returns to draw")
        assert(tap(mode: .draw, control: .penHold) == (.scroll, false), "A long press on the pen enters scroll mode without the palette")
        assert(tap(mode: .scroll, control: .penHold) == (.draw, false), "A long press on the pen returns to draw without the palette")
        assert(UIImage(systemName: "hand.draw") != nil, "The hand.draw symbol exists")
        assert(!drawingEnabled(mode: .draw, pad: false, hasSelection: true, editable: true), "Phone pauses drawing while a step card is open")
        assert(drawingEnabled(mode: .draw, pad: true, hasSelection: true, editable: true), "iPad keeps Pencil drawing enabled while a step card is open")
        assert(allowDoubleTap(pad: false, interactive: false), "Read-only reviews allow double-tap zoom on phone")
        assert(!allowDoubleTap(pad: false, interactive: true), "Interactive phone reviews avoid double-tap conflict with finger ink")
        assert(allowDoubleTap(pad: true, interactive: true), "iPad allows double-tap zoom during interactive reviews")
    }
    #endif
}

final class TiledPageLayer: CATiledLayer {
    nonisolated(unsafe) var image: CGImage?

    override class func fadeDuration() -> CFTimeInterval { 0 }

    override func draw(in ctx: CGContext) {
        guard let image, bounds.width > 0, bounds.height > 0 else { return }
        let clip = ctx.boundingBoxOfClipPath
        let sx = CGFloat(image.width) / bounds.width
        let sy = CGFloat(image.height) / bounds.height
        let source = CGRect(x: clip.minX * sx, y: clip.minY * sy, width: clip.width * sx, height: clip.height * sy)
            .integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !source.isEmpty, let tile = image.cropping(to: source) else { return }
        let target = CGRect(x: source.minX / sx, y: source.minY / sy, width: source.width / sx, height: source.height / sy)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: target.minY + target.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(tile, in: target)
        ctx.restoreGState()
    }
}

final class TiledPageView: UIView {
    override class var layerClass: AnyClass { TiledPageLayer.self }

    init(image: CGImage, size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        guard let layer = layer as? TiledPageLayer else { return }
        layer.image = image
        layer.tileSize = CGSize(width: 512, height: 512)
        layer.levelsOfDetail = 4
        layer.levelsOfDetailBias = 2
    }

    required init?(coder: NSCoder) { nil }
}

enum PageView {
    static let tileThreshold = 8000

    @MainActor
    static func make(_ image: UIImage, size: CGSize) -> UIView {
        if let cg = image.cgImage, cg.height > tileThreshold {
            return TiledPageView(image: cg, size: size)
        }
        let view = UIImageView(image: image)
        view.frame = CGRect(origin: .zero, size: size)
        return view
    }
}

@MainActor
final class OverlayLayer: UIView {
    private let page: UIView
    private let back = PKCanvasView()
    private let front = PKCanvasView()
    private let content: CGSize

    var canvases: [PKCanvasView] { [back, front] }

    init(image: UIImage, size: CGSize) {
        page = PageView.make(image, size: size)
        page.layer.anchorPoint = .zero
        content = size
        super.init(frame: .zero)
        overrideUserInterfaceStyle = .light
        isUserInteractionEnabled = false
        isHidden = true
        page.backgroundColor = Theme.paperUI
        addSubview(page)
        for canvas in [back, front] {
            canvas.backgroundColor = .clear
            canvas.isOpaque = false
            canvas.isScrollEnabled = false
            canvas.isUserInteractionEnabled = false
            addSubview(canvas)
        }
    }

    required init?(coder: NSCoder) { nil }

    func follow(scale: CGFloat, offset: CGPoint) {
        page.transform = CGAffineTransform(scaleX: scale, y: scale)
        page.layer.position = CGPoint(x: -offset.x, y: -offset.y)
        for canvas in [back, front] { canvas.follow(frame: bounds, scale: scale, offset: offset, content: content) }
    }

    func showHighlight(selected: [PKStroke], others: [PKStroke]) {
        back.drawing = PKDrawing(strokes: others)
        back.alpha = 0.25
        front.drawing = PKDrawing(strokes: selected)
        isHidden = false
    }

    func hide() {
        guard !isHidden else { return }
        isHidden = true
        back.drawing = PKDrawing()
        front.drawing = PKDrawing()
    }
}

extension PKCanvasView {
    func follow(frame: CGRect, scale: CGFloat, offset: CGPoint, content: CGSize) {
        let lead = max(0, -offset.x)
        let placed = CGRect(x: frame.minX + lead, y: frame.minY, width: frame.width - lead, height: frame.height)
        let offset = CGPoint(x: max(0, offset.x), y: offset.y)
        if self.frame != placed { self.frame = placed }
        if zoomScale != scale {
            minimumZoomScale = min(minimumZoomScale, scale)
            maximumZoomScale = max(maximumZoomScale, scale)
            zoomScale = scale
        }
        if minimumZoomScale != scale { minimumZoomScale = scale }
        if maximumZoomScale != scale { maximumZoomScale = scale }
        let size = CGSize(width: content.width * scale, height: content.height * scale)
        if contentSize != size { contentSize = size }
        if contentOffset != offset { contentOffset = offset }
    }
}

@MainActor
final class InkDelegate: NSObject, PKCanvasViewDelegate {
    let model: CanvasModel

    init(model: CanvasModel) { self.model = model }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { model.refresh() }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        model.setDrawing(true)
        model.onBeginDrawing?()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) { model.setDrawing(false) }
}

enum CanvasLayout {
    static func scale(forPixelWidth width: CGFloat) -> CGFloat { max(1, width / 1100) }

    static func imageSize(pixels: CGSize) -> CGSize {
        let k = scale(forPixelWidth: pixels.width)
        return CGSize(width: pixels.width / k, height: pixels.height / k)
    }
}

enum DocumentSheet {
    static let captureWidth: CGFloat = 880
    static let width: CGFloat = 816
    static let height: CGFloat = 1056
    static let gap: CGFloat = 32

    static func firstSheet(width imageWidth: CGFloat) -> CGRect {
        let unit = imageWidth / captureWidth
        return CGRect(x: (captureWidth - width) / 2 * unit, y: gap * unit, width: width * unit, height: height * unit)
    }

    static func page(at y: CGFloat, width imageWidth: CGFloat, pages: Int) -> Int {
        let unit = imageWidth / captureWidth
        let index = Int(((y - gap * unit) / ((height + gap) * unit)).rounded(.down)) + 1
        return min(max(index, 1), pages)
    }
}

final class MarkCanvas: PKCanvasView {
    override func layoutSubviews() {
        super.layoutSubviews()
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        restrictFingerTaps(in: self)
    }

    private func restrictFingerTaps(in view: UIView) {
        for case let tap as UITapGestureRecognizer in view.gestureRecognizers ?? [] where tap.numberOfTapsRequired == 1 {
            let pencil = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
            if tap.allowedTouchTypes != pencil { tap.allowedTouchTypes = pencil }
        }
        for child in view.subviews { restrictFingerTaps(in: child) }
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
    var previewing = false
    var original = false
    let fit: UIEdgeInsets
    var top: CGFloat = 0
    var document = false
    var pages: Int?
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> ZoomScrollView {
        let content = CanvasLayout.imageSize(pixels: image.size)
        let scroll = ZoomScrollView()
        scroll.backgroundColor = .clear
        scroll.delegate = context.coordinator
        scroll.showsHorizontalScrollIndicator = false
        scroll.showsVerticalScrollIndicator = false
        scroll.bouncesZoom = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.isAccessibilityElement = true
        scroll.accessibilityLabel = "Page, drawing canvas"
        scroll.accessibilityHint = "Draw with Apple Pencil to mark the page"
        scroll.accessibilityTraits = .allowsDirectInteraction

        let container = UIView(frame: CGRect(origin: .zero, size: content))
        container.backgroundColor = Theme.paperUI
        container.overrideUserInterfaceStyle = .light
        container.layer.shadowRadius = 22
        container.layer.shadowOffset = CGSize(width: 0, height: 18)
        container.layer.shadowPath = UIBezierPath(rect: container.bounds).cgPath
        let contact = CALayer()
        contact.frame = container.bounds
        contact.backgroundColor = Theme.paperUI.cgColor
        contact.shadowRadius = 1
        contact.shadowOffset = CGSize(width: 0, height: 1)
        contact.shadowPath = UIBezierPath(rect: container.bounds).cgPath
        container.layer.insertSublayer(contact, at: 0)
        context.coordinator.contactShadow = contact

        container.addSubview(PageView.make(image, size: content))

        let canvas = model.canvas
        canvas.overrideUserInterfaceStyle = .light
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.isUserInteractionEnabled = interactive
        canvas.drawingPolicy = UIDevice.current.userInterfaceIdiom == .pad ? .pencilOnly : .anyInput
        let pen = PKToolPickerInkingItem(type: .pen, color: Theme.light(Theme.accentUI), width: PKInkingTool.InkType.pen.validWidthRange.upperBound)
        canvas.tool = pen.inkingTool
        canvas.delegate = context.coordinator.ink
        model.pageView = container
        model.editable = interactive

        let overlay = OverlayLayer(image: image, size: content)
        model.overlay = overlay

        if interactive {
            let eraser = PKToolPickerEraserItem(type: .vector)
            let highlighter = PKToolPickerInkingItem(type: .marker, color: Theme.light(Theme.accentUI), width: 18)
            let picker = PKToolPicker(toolItems: [
                pen,
                highlighter,
                eraser,
                PKToolPickerLassoItem(),
                PKToolPickerRulerItem(),
            ])
            picker.selectedToolItem = pen
            picker.colorUserInterfaceStyle = .light
            picker.addObserver(canvas)
            picker.addObserver(context.coordinator)
            model.picker = picker
            model.pen = pen
            model.eraser = eraser
            model.highlighter = highlighter
            model.toolDidChange()

            let pencil = UIPencilInteraction(delegate: context.coordinator)
            scroll.addInteraction(pencil)
            model.pencilInteraction = pencil
        }

        scroll.addSubview(container)
        scroll.addSubview(canvas)
        scroll.addSubview(overlay)
        scroll.contentSize = content
        context.coordinator.container = container
        context.coordinator.scroll = scroll
        model.basePanTouchTypes = scroll.panGestureRecognizer.allowedTouchTypes
        context.coordinator.document = document
        context.coordinator.pages = pages
        model.zoom.scroll = scroll
        model.zoom.recenter = { [weak coordinator = context.coordinator] in coordinator?.center() }
        scroll.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.updateFit()
            coordinator?.followInk()
        }

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView = true
        tap.delegate = context.coordinator
        tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        scroll.addGestureRecognizer(tap)
        context.coordinator.tapGesture = tap

        if InputMode.allowDoubleTap(pad: UIDevice.current.userInterfaceIdiom == .pad, interactive: interactive) {
            let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.cancelsTouchesInView = false
            doubleTap.delegate = context.coordinator
            doubleTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            scroll.addGestureRecognizer(doubleTap)
            tap.require(toFail: doubleTap)
            context.coordinator.doubleTapGesture = doubleTap
        }
        return scroll
    }

    func updateUIView(_ uiView: ZoomScrollView, context: Context) {
        let dark = colorScheme == .dark
        let coordinator = context.coordinator
        model.canvas.isUserInteractionEnabled = interactive && !previewing
        model.canvas.alpha = original ? 0 : 1
        model.overlay?.alpha = previewing ? 0 : 1
        if model.viewportTop != top {
            model.viewportTop = top
            model.publishMarkEdges()
        }
        if coordinator.dark != dark {
            coordinator.dark = dark
            coordinator.container?.layer.shadowColor = Theme.shadowUI.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).cgColor
            coordinator.container?.layer.shadowOpacity = document ? 0 : Theme.pageLiftOpacity(dark: dark)
            coordinator.contactShadow?.shadowColor = coordinator.container?.layer.shadowColor
            coordinator.contactShadow?.shadowOpacity = document ? 0 : Theme.pageContactOpacity(dark: dark)
        }
        if coordinator.fit != fit {
            coordinator.fit = fit
            coordinator.scroll?.setNeedsLayout()
        }
    }

    static func dismantleUIView(_ uiView: ZoomScrollView, coordinator: Coordinator) {
        coordinator.model.zoom.stopCamera()
        coordinator.model.picker?.setVisible(false, forFirstResponder: coordinator.model.canvas)
        coordinator.model.releaseForeignPencil()
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate, PKToolPickerObserver, UIPencilInteractionDelegate {
        let model: CanvasModel
        let ink: InkDelegate
        var contactShadow: CALayer?
        var dark: Bool?
        var fit = UIEdgeInsets.zero
        var container: UIView?
        var scroll: UIScrollView?
        var tapGesture: UITapGestureRecognizer?
        var doubleTapGesture: UITapGestureRecognizer?
        var document = false
        var pages: Int?
        private var lastBounds: CGSize = .zero
        private var fitted = false

        init(model: CanvasModel) {
            self.model = model
            ink = InkDelegate(model: model)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { container }

        func followInk() {
            guard let scroll, let container else { return }
            let scale = scroll.zoomScale
            let bounds = scroll.bounds
            let offset = CGPoint(x: bounds.minX - container.frame.minX, y: bounds.minY - container.frame.minY)
            model.canvas.follow(frame: bounds, scale: scale, offset: offset, content: container.bounds.size)
            if let overlay = model.overlay {
                if overlay.frame != bounds { overlay.frame = bounds }
                overlay.follow(scale: scale, offset: offset)
            }
        }

        func toolPickerVisibilityDidChange(_ toolPicker: PKToolPicker) { model.toolsDidChange(toolPicker.isVisible) }

        func toolPickerFramesObscuredDidChange(_ toolPicker: PKToolPicker) {
            model.syncForeignPencil()
        }

        func toolPickerSelectedToolItemDidChange(_ toolPicker: PKToolPicker) { model.toolDidChange() }

        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            model.onPencilTap?()
        }

        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
            guard squeeze.phase == .ended else { return }
            model.onPencilSqueeze?()
        }

        @objc func tap(_ gesture: UITapGestureRecognizer) {
            guard let container, let scroll else { return }
            let point = gesture.location(in: container)
            model.onTapPage?(model.mark(at: point, scale: scroll.zoomScale))
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            model.zoom.followPaused = true
        }

        func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
            guard let state = scrollView.pinchGestureRecognizer?.state, state == .began || state == .changed else { return }
            model.zoom.followPaused = true
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            followInk()
            model.publishMarkEdges()
            publishPage()
        }

        private func publishPage() {
            guard document, let pages, let scroll, let container, scroll.isTracking || scroll.isDecelerating else { return }
            let y = scroll.convert(CGPoint(x: 0, y: scroll.bounds.midY), to: container).y
            model.showPage(DocumentSheet.page(at: y, width: container.bounds.width, pages: pages))
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center()
            publishFit()
            followInk()
            model.publishMarkEdges()
            model.zoomScale = scrollView.zoomScale
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === tapGesture { return model.hasSelection || model.hasDrawing || !model.editable }
            return true
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            if (g === tapGesture && other === doubleTapGesture) || (g === doubleTapGesture && other === tapGesture) { return false }
            if g === tapGesture || other === tapGesture { return false }
            return true
        }

        @objc func doubleTap(_ gesture: UITapGestureRecognizer) {
            guard let scroll, let container else { return }
            model.zoom.followPaused = true
            let fit = scroll.minimumZoomScale
            if scroll.zoomScale > fit * 1.05 {
                scroll.setZoomScale(fit, animated: ZoomModel.animates)
                return
            }
            let target = min(fit * 2, scroll.maximumZoomScale)
            let p = gesture.location(in: container)
            let size = CGSize(width: scroll.bounds.width / target, height: scroll.bounds.height / target)
            scroll.zoom(
                to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height),
                animated: ZoomModel.animates
            )
        }

        private var lastFit = UIEdgeInsets.zero

        func updateFit() {
            guard let scroll, let container else { return }
            let bounds = scroll.bounds.size
            guard bounds.width > 0, bounds.height > 0, bounds != lastBounds || fit != lastFit else { return }
            let wasAtFit = !fitted || abs(scroll.zoomScale - scroll.minimumZoomScale) < 0.001
            let anchor = document && fitted ? scroll.convert(CGPoint(x: 0, y: scroll.bounds.minY + lastFit.top), to: container).y : nil
            lastBounds = bounds
            lastFit = fit
            let content = container.bounds.size
            let area = CGSize(width: bounds.width - fit.left - fit.right, height: bounds.height - fit.top - fit.bottom)
            let scale = document ? area.width / content.width : min(area.width / content.width, area.height / content.height)
            scroll.minimumZoomScale = scale
            scroll.maximumZoomScale = scale * 4
            if wasAtFit { scroll.zoomScale = scale }
            model.zoomScale = scroll.zoomScale
            #if DEBUG
            if !fitted { Trace.end("open canvas", "\(Int(container.bounds.width))x\(Int(container.bounds.height))") }
            #endif
            fitted = true
            center()
            if let anchor {
                let maxY = scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height
                let y = min(max(anchor * scroll.zoomScale - fit.top, -scroll.contentInset.top), max(-scroll.contentInset.top, maxY))
                scroll.contentOffset = CGPoint(x: wasAtFit ? -scroll.contentInset.left : scroll.contentOffset.x, y: y)
            } else if wasAtFit {
                scroll.contentOffset = CGPoint(x: -scroll.contentInset.left, y: -scroll.contentInset.top)
            }
            publishFit()
            model.publishMarkEdges()
        }

        private func publishFit() {
            guard let scroll else { return }
            let off = scroll.zoomScale > scroll.minimumZoomScale * 1.02
            if off != model.zoom.isOffFit {
                DispatchQueue.main.async { [model] in model.zoom.isOffFit = off }
            }
        }

        func center() {
            guard let scroll, let container else { return }
            let frame = container.frame
            func inset(_ length: CGFloat, _ available: CGFloat, _ lead: CGFloat, _ trail: CGFloat, keep: Bool = false) -> (CGFloat, CGFloat) {
                guard length < available - (keep ? lead + trail : 0) else { return keep ? (lead, trail) : (0, 0) }
                let area = available - lead - trail
                let start = min(max(lead + (area - length) / 2, 0), available - length)
                return (start, available - length - start)
            }
            var h = inset(frame.width, scroll.bounds.width, fit.left, fit.right)
            if frame.width > scroll.bounds.width - fit.left - fit.right + 1 { h.0 += model.zoom.leadingReserve }
            let v = inset(frame.height, scroll.bounds.height, fit.top, fit.bottom, keep: document)
            scroll.contentInset = UIEdgeInsets(top: v.0, left: h.0, bottom: v.1, right: h.1)
            followInk()
        }
    }
}
