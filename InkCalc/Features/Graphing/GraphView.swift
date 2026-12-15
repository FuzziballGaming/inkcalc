import UIKit
import NotebookCore
import MathEngine

protocol GraphViewDelegate: AnyObject {
    func graphViewportChanged(_ view: GraphView, viewport: GraphViewport, ended: Bool)
    func graphEditRequested(_ view: GraphView)
}

/// An interactive Cartesian graph drawn with Core Graphics.
/// Pan with one finger, pinch to zoom, double-tap to reset, tap to trace.
final class GraphView: UIView {
    weak var delegate: GraphViewDelegate?
    private(set) var item: GraphItem
    private var functions: [(PlotFunction, UIColor, Bool)] = []
    private var trace: (x: Double, y: Double, color: UIColor)?
    private var interacting = false
    var showFeatures = true { didSet { setNeedsDisplay() } }
    private var errors: [String] = []

    init(item: GraphItem) {
        self.item = item
        super.init(frame: CGRect(x: item.frame.x, y: item.frame.y, width: item.frame.width, height: item.frame.height))
        isOpaque = false
        contentMode = .redraw
        layer.cornerRadius = 4
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.cgColor
        let pan = UIPanGestureRecognizer(target: self, action: #selector(pan(_:)))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
        let dbl = UITapGestureRecognizer(target: self, action: #selector(reset))
        dbl.numberOfTapsRequired = 2
        addGestureRecognizer(dbl)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        tap.require(toFail: dbl)
        addGestureRecognizer(tap)
        let long = UILongPressGestureRecognizer(target: self, action: #selector(edit(_:)))
        addGestureRecognizer(long)
        isAccessibilityElement = true
        accessibilityTraits = .image
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Rebuilds plot functions using the page's variables and functions.
    func update(item: GraphItem, environment: EvaluationEnvironment, context: ParseContext, settings: MathSettings) {
        self.item = item
        frame = CGRect(x: item.frame.x, y: item.frame.y, width: item.frame.width, height: item.frame.height)
        functions = []
        errors = []
        for f in item.functions {
            do {
                let pf = try PlotFunction(text: f.text, environment: environment, context: context, settings: settings, parameters: item.parameters)
                functions.append((pf, UIColor(hex: f.colorHex) ?? .systemBlue, f.isVisible))
            } catch {
                errors.append("\(f.text): \((error as? MathError)?.description ?? "\(error)")")
            }
        }
        accessibilityLabel = "Graph of " + item.functions.map(\.text).joined(separator: ", ")
        setNeedsDisplay()
    }

    func setRenderScale(_ s: CGFloat) {
        let target = min(UIScreen.main.scale * s, 6)
        if abs(contentScaleFactor - target) > 0.01 { contentScaleFactor = target; setNeedsDisplay() }
    }

    // MARK: Coordinates

    private var plotRect: CGRect { bounds.insetBy(dx: 1, dy: 1) }

    private func toView(_ x: Double, _ y: Double) -> CGPoint {
        let v = item.viewport, r = plotRect
        return CGPoint(x: r.minX + CGFloat((x - v.xMin) / (v.xMax - v.xMin)) * r.width,
                       y: r.maxY - CGFloat((y - v.yMin) / (v.yMax - v.yMin)) * r.height)
    }

    private func toGraph(_ p: CGPoint) -> (Double, Double) {
        let v = item.viewport, r = plotRect
        return (v.xMin + Double((p.x - r.minX) / r.width) * (v.xMax - v.xMin),
                v.yMin + Double((r.maxY - p.y) / r.height) * (v.yMax - v.yMin))
    }

    static func niceStep(_ range: Double, targetLines: Double = 8) -> Double {
        let raw = range / targetLines
        let mag = pow(10, floor(log10(raw)))
        let n = raw / mag
        let step: Double = n < 1.5 ? 1 : (n < 3.5 ? 2 : (n < 7.5 ? 5 : 10))
        return step * mag
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        draw(in: ctx)
    }

    /// Also used by PDF export.
    func draw(in ctx: CGContext) {
        let v = item.viewport
        let r = plotRect
        ctx.saveGState()
        ctx.setFillColor(UIColor.systemBackground.withAlphaComponent(0.96).cgColor)
        ctx.fill(bounds)
        ctx.clip(to: r)

        let labelFont = UIFont.monospacedDigitSystemFont(ofSize: 9, weight: .regular)
        let labelAttrs: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: UIColor.secondaryLabel]
        if item.showGrid {
            let sx = Self.niceStep(v.xMax - v.xMin), sy = Self.niceStep(v.yMax - v.yMin)
            ctx.setStrokeColor(UIColor.separator.withAlphaComponent(0.5).cgColor)
            ctx.setLineWidth(0.5)
            var x = ceil(v.xMin / sx) * sx
            while x <= v.xMax {
                let p = toView(x, 0)
                ctx.move(to: CGPoint(x: p.x, y: r.minY)); ctx.addLine(to: CGPoint(x: p.x, y: r.maxY))
                x += sx
            }
            var y = ceil(v.yMin / sy) * sy
            while y <= v.yMax {
                let p = toView(0, y)
                ctx.move(to: CGPoint(x: r.minX, y: p.y)); ctx.addLine(to: CGPoint(x: r.maxX, y: p.y))
                y += sy
            }
            ctx.strokePath()
            // Axis labels along the axes (or the edges when an axis is off screen).
            let axisY = min(max(toView(0, 0).y, r.minY + 2), r.maxY - 12)
            let axisX = min(max(toView(0, 0).x, r.minX + 2), r.maxX - 28)
            x = ceil(v.xMin / sx) * sx
            while x <= v.xMax {
                if abs(x) > sx / 2 {
                    let p = toView(x, 0)
                    NSAttributedString(string: Self.label(x), attributes: labelAttrs).draw(at: CGPoint(x: p.x + 2, y: axisY + 1))
                }
                x += sx
            }
            y = ceil(v.yMin / sy) * sy
            while y <= v.yMax {
                if abs(y) > sy / 2 {
                    let p = toView(0, y)
                    NSAttributedString(string: Self.label(y), attributes: labelAttrs).draw(at: CGPoint(x: axisX + 3, y: p.y - 11))
                }
                y += sy
            }
        }
        // Axes.
        ctx.setStrokeColor(UIColor.label.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(1)
        let o = toView(0, 0)
        if v.yMin <= 0 && v.yMax >= 0 { ctx.move(to: CGPoint(x: r.minX, y: o.y)); ctx.addLine(to: CGPoint(x: r.maxX, y: o.y)) }
        if v.xMin <= 0 && v.xMax >= 0 { ctx.move(to: CGPoint(x: o.x, y: r.minY)); ctx.addLine(to: CGPoint(x: o.x, y: r.maxY)) }
        ctx.strokePath()

        // Curves.
        let gv = GraphSampler.Viewport(xMin: v.xMin, xMax: v.xMax, yMin: v.yMin, yMax: v.yMax)
        let pixels = Int(r.width / (interacting ? 2 : 1))
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        for (f, color, visible) in functions where visible {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(2)
            for seg in GraphSampler.sample(f.value, viewport: gv, pixelWidth: pixels) {
                guard let first = seg.first else { continue }
                ctx.move(to: toView(first.0, clampY(first.1)))
                for p in seg.dropFirst() { ctx.addLine(to: toView(p.0, clampY(p.1))) }
            }
            ctx.strokePath()
        }

        // Features: roots, extrema, intersections.
        if showFeatures && !interacting {
            var marks: [(Double, Double)] = []
            let visible = functions.filter(\.2)
            for (f, _, _) in visible {
                marks += GraphSampler.roots(f.value, in: gv).map { ($0, 0.0) }
                marks += GraphSampler.extrema(f.value, in: gv).map { ($0.0, $0.1) }
            }
            if visible.count >= 2 {
                for i in 0..<visible.count {
                    for j in (i + 1)..<visible.count {
                        let a = visible[i].0, b = visible[j].0
                        marks += GraphSampler.intersections(a.value, b.value, in: gv)
                    }
                }
            }
            ctx.setFillColor(UIColor.label.withAlphaComponent(0.7).cgColor)
            for m in marks.prefix(40) {
                let p = toView(m.0, m.1)
                ctx.fillEllipse(in: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5))
            }
        }

        if let t = trace {
            let p = toView(t.x, t.y)
            ctx.setFillColor(t.color.cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8))
            let text = "(\(Self.label(t.x, precise: true)), \(Self.label(t.y, precise: true)))"
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: UIColor.label,
                                                        .backgroundColor: UIColor.systemBackground.withAlphaComponent(0.85)]
            let s = NSAttributedString(string: text, attributes: attrs)
            let size = s.size()
            var at = CGPoint(x: p.x + 6, y: p.y - size.height - 4)
            at.x = min(at.x, r.maxX - size.width - 2)
            at.y = max(at.y, r.minY + 2)
            s.draw(at: at)
        }
        if !errors.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10), .foregroundColor: UIColor.systemRed]
            NSAttributedString(string: errors.joined(separator: "\n"), attributes: attrs).draw(at: CGPoint(x: r.minX + 4, y: r.minY + 4))
        }
        // Legend.
        var ly = r.maxY - 6
        for (i, f) in item.functions.enumerated().reversed() where f.isVisible {
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10, weight: .medium),
                                                        .foregroundColor: UIColor(hex: f.colorHex) ?? .systemBlue]
            let s = NSAttributedString(string: f.text, attributes: attrs)
            ly -= s.size().height
            s.draw(at: CGPoint(x: r.maxX - s.size().width - 6, y: ly))
            _ = i
        }
        ctx.restoreGState()
    }

    private func clampY(_ y: Double) -> Double {
        let v = item.viewport
        let span = v.yMax - v.yMin
        return min(max(y, v.yMin - 10 * span), v.yMax + 10 * span)
    }

    static func label(_ v: Double, precise: Bool = false) -> String {
        ResultFormatter.formatDouble(v, FormatSettings(significantDigits: precise ? 5 : 4)).text
    }

    // MARK: Gestures

    @objc private func pan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        var v = item.viewport
        let dx = Double(t.x / plotRect.width) * (v.xMax - v.xMin)
        let dy = Double(t.y / plotRect.height) * (v.yMax - v.yMin)
        v.xMin -= dx; v.xMax -= dx; v.yMin += dy; v.yMax += dy
        interacting = !(g.state == .ended || g.state == .cancelled)
        item.viewport = v
        trace = nil
        setNeedsDisplay()
        delegate?.graphViewportChanged(self, viewport: v, ended: !interacting)
    }

    @objc private func pinch(_ g: UIPinchGestureRecognizer) {
        let s = Double(max(0.2, min(5, g.scale)))
        g.scale = 1
        let (cx, cy) = toGraph(g.location(in: self))
        var v = item.viewport
        let w = (v.xMax - v.xMin) / s, h = (v.yMax - v.yMin) / s
        guard w > 1e-9, w < 1e9, h > 1e-9, h < 1e9 else { return }
        let fx = (cx - v.xMin) / (v.xMax - v.xMin), fy = (cy - v.yMin) / (v.yMax - v.yMin)
        v.xMin = cx - fx * w; v.xMax = v.xMin + w
        v.yMin = cy - fy * h; v.yMax = v.yMin + h
        interacting = !(g.state == .ended || g.state == .cancelled)
        item.viewport = v
        setNeedsDisplay()
        delegate?.graphViewportChanged(self, viewport: v, ended: !interacting)
    }

    @objc private func reset() {
        item.viewport = GraphViewport()
        trace = nil
        setNeedsDisplay()
        delegate?.graphViewportChanged(self, viewport: item.viewport, ended: true)
    }

    @objc private func tap(_ g: UITapGestureRecognizer) {
        let p = g.location(in: self)
        let (x, _) = toGraph(p)
        // Trace the curve closest to the tap.
        var best: (Double, Double, UIColor)?
        var bestDist = CGFloat.infinity
        for (f, color, visible) in functions where visible {
            let y = f.value(at: x)
            guard y.isFinite else { continue }
            let d = abs(toView(x, y).y - p.y)
            if d < bestDist { bestDist = d; best = (x, y, color) }
        }
        trace = best.map { (x: $0.0, y: $0.1, color: $0.2) }
        if let t = trace {
            UIAccessibility.post(notification: .announcement, argument: "x \(Self.label(t.x, precise: true)), y \(Self.label(t.y, precise: true))")
        }
        setNeedsDisplay()
    }

    @objc private func edit(_ g: UILongPressGestureRecognizer) {
        if g.state == .began { delegate?.graphEditRequested(self) }
    }
}

extension UIColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(max(0, min(1, r)) * 255), Int(max(0, min(1, g)) * 255), Int(max(0, min(1, b)) * 255))
    }
}
