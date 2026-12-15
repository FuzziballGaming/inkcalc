import UIKit
import PencilKit
import NotebookCore

/// A view that ignores touches outside its interactive subviews.
class PassthroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

enum ShapeKind: String, CaseIterable { case line, rectangle, ellipse, arrow }

enum InteractionMode: Equatable {
    case draw
    /// Lasso strokes to calculate them (no "=" needed).
    case mathSelect
    case shape(ShapeKind)
    case text
    /// Move and resize images, graphs and text boxes.
    case arrange
}

protocol PageCanvasViewDelegate: AnyObject {
    func canvasDrawingChanged(_ view: PageCanvasView)
    func canvasZoomChanged(_ view: PageCanvasView)
    func canvas(_ view: PageCanvasView, selectedPath path: UIBezierPath)
    func canvas(_ view: PageCanvasView, tappedForTextAt point: CGPoint)
    func canvas(_ view: PageCanvasView, finishedShape points: [CGPoint], closed: Bool)
    func canvas(_ view: PageCanvasView, arrangeBeganAt point: CGPoint) -> Bool
    func canvas(_ view: PageCanvasView, arrangeMovedBy delta: CGPoint, scale: CGFloat, ended: Bool)
    func canvas(_ view: PageCanvasView, arrangeLongPressAt point: CGPoint)
}

/// One page: paper and images under the ink, PencilKit ink, and an overlay
/// with answers, text boxes and graphs above it. Underlay and overlay use
/// page coordinates and follow the canvas's scroll and zoom through a
/// transform, so answers stay attached during zooming, scrolling and rotation.
final class PageCanvasView: UIView, PKCanvasViewDelegate {
    weak var delegate: PageCanvasViewDelegate?

    let canvas = PKCanvasView()
    let underlay = UIView()
    let paperView = PaperView()
    let imageLayer = UIView()
    let overlay = PassthroughView()
    let answersLayer = PassthroughView()
    let itemsLayer = PassthroughView()
    private let capture = CaptureView()

    private(set) var pageSize = CGSize(width: 816, height: 1056)
    private var relativeZoom: CGFloat = 1
    private var lastBoundsWidth: CGFloat = 0

    var mode: InteractionMode = .draw { didSet { applyMode() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemGroupedBackground

        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = self
        canvas.drawingPolicy = .pencilOnly
        canvas.alwaysBounceVertical = true
        canvas.showsHorizontalScrollIndicator = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.bouncesZoom = true
        addSubview(canvas)

        for v in [underlay, overlay] {
            v.layer.anchorPoint = .zero
            v.backgroundColor = .clear
        }
        underlay.isUserInteractionEnabled = false
        underlay.addSubview(paperView)
        underlay.addSubview(imageLayer)
        imageLayer.isUserInteractionEnabled = false
        overlay.addSubview(itemsLayer)
        overlay.addSubview(answersLayer)
        overlay.addSubview(capture)
        capture.isUserInteractionEnabled = false
        capture.owner = self

        canvas.insertSubview(underlay, at: 0)
        canvas.addSubview(overlay)

        // Paper shadow so the page reads as a sheet.
        underlay.layer.shadowColor = UIColor.black.cgColor
        underlay.layer.shadowOpacity = 0.12
        underlay.layer.shadowRadius = 6
        underlay.layer.shadowOffset = CGSize(width: 0, height: 2)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func configure(pageSize: CGSize, paper: PaperStyle, drawing: PKDrawing) {
        self.pageSize = pageSize
        let rect = CGRect(origin: .zero, size: pageSize)
        for v in [underlay, overlay, paperView, imageLayer, answersLayer, itemsLayer, capture] {
            v.bounds = rect
            v.center = CGPoint(x: rect.midX, y: rect.midY)
        }
        underlay.layer.position = .zero
        overlay.layer.position = .zero
        underlay.layer.shadowPath = UIBezierPath(rect: rect).cgPath
        paperView.pageSize = pageSize
        paperView.paper = paper
        // Keep ink true to its color on light paper even in Dark Mode.
        canvas.overrideUserInterfaceStyle = paper.dark ? .dark : .light
        canvas.drawing = drawing
        lastBoundsWidth = 0
        setNeedsLayout()
    }

    func setPaper(_ paper: PaperStyle) {
        paperView.paper = paper
        canvas.overrideUserInterfaceStyle = paper.dark ? .dark : .light
    }

    // MARK: Layout and zoom

    var fitZoom: CGFloat { max(0.1, (bounds.width - 32) / pageSize.width) }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        guard bounds.width > 0 else { return }
        if abs(bounds.width - lastBoundsWidth) > 0.5 {
            // Size changed (rotation, Split View): keep the same relative zoom.
            lastBoundsWidth = bounds.width
            let fit = fitZoom
            canvas.minimumZoomScale = fit * 0.5
            canvas.maximumZoomScale = fit * 5
            canvas.zoomScale = fit * relativeZoom
        }
        updateContentSize()
        syncLayers()
        canvas.sendSubviewToBack(underlay)
        canvas.bringSubviewToFront(overlay)
    }

    private func updateContentSize() {
        let z = canvas.zoomScale
        canvas.contentSize = CGSize(width: pageSize.width * z, height: pageSize.height * z)
        let horizontal = max(16, (bounds.width - canvas.contentSize.width) / 2)
        let vertical = max(16, (bounds.height - canvas.contentSize.height) / 2)
        canvas.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical + 80, right: horizontal)
    }

    private func syncLayers() {
        let z = canvas.zoomScale
        let t = CGAffineTransform(scaleX: z, y: z)
        underlay.transform = t
        overlay.transform = t
        underlay.layer.position = .zero
        overlay.layer.position = .zero
    }

    /// Converts a point in this view into page coordinates.
    func pagePoint(_ p: CGPoint, from view: UIView) -> CGPoint {
        overlay.convert(p, from: view)
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        relativeZoom = canvas.zoomScale / fitZoom
        updateContentSize()
        syncLayers()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        updateContentSize()
        syncLayers()
        delegate?.canvasZoomChanged(self)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        syncLayers()
    }

    func resetZoom() {
        relativeZoom = 1
        canvas.setZoomScale(fitZoom, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: PencilKit

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        delegate?.canvasDrawingChanged(self)
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        canvas.bringSubviewToFront(overlay)
    }

    /// Replaces the drawing as one undoable step (used by shapes and deletions).
    func applyDrawing(_ new: PKDrawing, actionName: String) {
        let old = canvas.drawing
        canvas.drawing = new
        canvas.undoManager?.registerUndo(withTarget: self) { target in
            target.applyDrawing(old, actionName: actionName)
        }
        canvas.undoManager?.setActionName(actionName)
    }

    // MARK: Modes

    private func applyMode() {
        let capturing: Bool
        switch mode {
        case .draw: capturing = false
        default: capturing = true
        }
        canvas.drawingGestureRecognizer.isEnabled = !capturing
        capture.isUserInteractionEnabled = capturing
        capture.mode = mode
        overlay.bringSubviewToFront(capture)
        if !capturing { capture.clear() }
    }

    fileprivate func captureFinished(points: [CGPoint]) {
        switch mode {
        case .mathSelect:
            guard points.count > 2 else { return }
            let path = UIBezierPath()
            path.move(to: points[0])
            for p in points.dropFirst() { path.addLine(to: p) }
            path.close()
            delegate?.canvas(self, selectedPath: path)
        case .shape(let kind):
            guard let a = points.first, let b = points.last, hypot(b.x - a.x, b.y - a.y) > 4 else { return }
            delegate?.canvas(self, finishedShape: ShapeGeometry.points(kind, from: a, to: b), closed: kind == .rectangle || kind == .ellipse)
        default: break
        }
    }

    fileprivate func captureTapped(_ p: CGPoint) {
        if mode == .text { delegate?.canvas(self, tappedForTextAt: p) }
    }

    fileprivate func arrangeBegan(_ p: CGPoint) -> Bool { delegate?.canvas(self, arrangeBeganAt: p) ?? false }
    fileprivate func arrangeMoved(_ d: CGPoint, _ s: CGFloat, _ ended: Bool) { delegate?.canvas(self, arrangeMovedBy: d, scale: s, ended: ended) }
    fileprivate func arrangeLongPress(_ p: CGPoint) { delegate?.canvas(self, arrangeLongPressAt: p) }

    // MARK: Rendering helpers

    /// Updates answer views' render scale after zooming so text stays crisp.
    func refreshRenderScale() {
        let z = canvas.zoomScale
        for case let a as AnswerView in answersLayer.subviews { a.setRenderScale(z) }
        for case let g as GraphView in itemsLayer.subviews { g.setRenderScale(z) }
    }
}

enum ShapeGeometry {
    static func points(_ kind: ShapeKind, from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        switch kind {
        case .line:
            return interpolate([a, b])
        case .arrow:
            let angle = atan2(b.y - a.y, b.x - a.x)
            let len = min(18, hypot(b.x - a.x, b.y - a.y) * 0.3)
            let l = CGPoint(x: b.x - len * cos(angle - 0.45), y: b.y - len * sin(angle - 0.45))
            let r = CGPoint(x: b.x - len * cos(angle + 0.45), y: b.y - len * sin(angle + 0.45))
            return interpolate([a, b, l]) + interpolate([b, r])
        case .rectangle:
            return interpolate([a, CGPoint(x: b.x, y: a.y), b, CGPoint(x: a.x, y: b.y), a])
        case .ellipse:
            let c = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            let rx = abs(b.x - a.x) / 2, ry = abs(b.y - a.y) / 2
            return (0...72).map { i in
                let t = CGFloat(i) / 72 * 2 * .pi
                return CGPoint(x: c.x + rx * cos(t), y: c.y + ry * sin(t))
            }
        }
    }

    /// Adds points along straight segments so PencilKit's spline follows them.
    static func interpolate(_ corners: [CGPoint]) -> [CGPoint] {
        var out: [CGPoint] = []
        for i in 1..<corners.count {
            let a = corners[i - 1], b = corners[i]
            let n = max(2, Int(hypot(b.x - a.x, b.y - a.y) / 6))
            for k in 0..<n {
                let t = CGFloat(k) / CGFloat(n)
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        out.append(corners.last!)
        return out
    }
}

/// Captures touches for non-drawing modes and shows a preview path.
private final class CaptureView: UIView {
    weak var owner: PageCanvasView?
    var mode: InteractionMode = .draw { didSet { clear() } }
    private let preview = CAShapeLayer()
    private var points: [CGPoint] = []
    private var arranging = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        preview.fillColor = UIColor.tintColor.withAlphaComponent(0.06).cgColor
        preview.strokeColor = UIColor.tintColor.cgColor
        preview.lineWidth = 1.5
        preview.lineDashPattern = [6, 4]
        layer.addSublayer(preview)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:)))
        addGestureRecognizer(pinch)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))
        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:)))
        addGestureRecognizer(long)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // In arrange and text modes, let finger scrolling through when nothing is hit.
        guard isUserInteractionEnabled, self.point(inside: point, with: event) else { return nil }
        return self
    }

    func clear() {
        points = []
        preview.path = nil
    }

    @objc private func tap(_ g: UITapGestureRecognizer) {
        owner?.captureTapped(g.location(in: self))
    }

    @objc private func longPress(_ g: UILongPressGestureRecognizer) {
        if g.state == .began, mode == .arrange { owner?.arrangeLongPress(g.location(in: self)) }
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        guard mode == .arrange else { return }
        switch g.state {
        case .began: arranging = owner?.arrangeBegan(g.location(in: self)) ?? false
        case .changed: if arranging { owner?.arrangeMoved(.zero, g.scale, false); g.scale = 1 }
        default: if arranging { owner?.arrangeMoved(.zero, 1, true) }; arranging = false
        }
    }

    @objc private func pan(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        if mode == .arrange {
            switch g.state {
            case .began: arranging = owner?.arrangeBegan(p) ?? false
            case .changed:
                if arranging { owner?.arrangeMoved(g.translation(in: self), 1, false); g.setTranslation(.zero, in: self) }
            default:
                if arranging { owner?.arrangeMoved(.zero, 1, true) }
                arranging = false
            }
            return
        }
        switch g.state {
        case .began:
            points = [p]
        case .changed:
            points.append(p)
            updatePreview()
        case .ended:
            points.append(p)
            owner?.captureFinished(points: points)
            clear()
        default:
            clear()
        }
    }

    private func updatePreview() {
        let path = UIBezierPath()
        switch mode {
        case .shape(let kind):
            guard let a = points.first, let b = points.last else { return }
            let pts = ShapeGeometry.points(kind, from: a, to: b)
            path.move(to: pts[0])
            for q in pts.dropFirst() { path.addLine(to: q) }
            preview.fillColor = UIColor.clear.cgColor
        default:
            guard let first = points.first else { return }
            path.move(to: first)
            for q in points.dropFirst() { path.addLine(to: q) }
            path.close()
            preview.fillColor = UIColor.tintColor.withAlphaComponent(0.06).cgColor
        }
        preview.path = path.cgPath
    }
}
