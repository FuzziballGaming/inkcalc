import UIKit
import MathEngine
import NotebookCore

protocol AnswerViewDelegate: AnyObject {
    func answerTapped(_ view: AnswerView)
    func answerMoved(_ view: AnswerView, by delta: CGPoint, ended: Bool)
    func answerCopied(_ view: AnswerView)
}

enum AnswerFont {
    static func font(size: CGFloat) -> UIFont {
        UIFont(name: "PatrickHand-Regular", size: size) ?? UIFont(name: "Noteworthy-Light", size: size) ?? .systemFont(ofSize: size)
    }
}

/// A generated answer drawn in a handwriting-style font, separate from the
/// user's PencilKit strokes. Lives in the page overlay, in page coordinates.
final class AnswerView: UIView {
    weak var delegate: AnswerViewDelegate?
    let expressionID: UUID
    private(set) var display: AnswerDisplay
    var fontSize: CGFloat { didSet { invalidate() } }
    var color: UIColor { didSet { setNeedsDisplay() } }
    var showApproximateSign = false { didSet { invalidate() } }

    init(expressionID: UUID, display: AnswerDisplay, fontSize: CGFloat, color: UIColor) {
        self.expressionID = expressionID
        self.display = display
        self.fontSize = fontSize
        self.color = color
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isAccessibilityElement = true
        accessibilityTraits = [.button]
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        long.minimumPressDuration = 0.5
        addGestureRecognizer(long)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.require(toFail: long)
        addGestureRecognizer(pan)
        updateAccessibility()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update(_ d: AnswerDisplay) {
        guard d != display else { return }
        display = d
        invalidate()
        updateAccessibility()
    }

    private func invalidate() {
        invalidateIntrinsicContentSize()
        bounds.size = intrinsicContentSize
        setNeedsDisplay()
    }

    private func updateAccessibility() {
        switch display.kind {
        case .needsConfirmation: accessibilityLabel = "Answer needs checking. Double tap to review."
        case .equation: accessibilityLabel = "Equation. Double tap to solve."
        case .undefined: accessibilityLabel = "Undefined. \(display.detail)"
        default: accessibilityLabel = "Answer \(display.text)"
        }
    }

    // MARK: Layout and drawing

    private var mainFont: UIFont { AnswerFont.font(size: fontSize) }
    private var smallFont: UIFont { AnswerFont.font(size: fontSize * 0.68) }

    private var textColor: UIColor {
        switch display.kind {
        case .undefined, .error, .unsupported: return color.withAlphaComponent(0.55)
        default: return color
        }
    }

    private func attr(_ s: String, _ f: UIFont) -> NSAttributedString {
        NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: textColor])
    }

    private var prefix: String {
        (showApproximateSign && display.kind == .approximate) ? "≈ " : ""
    }

    override var intrinsicContentSize: CGSize {
        let pad: CGFloat = 4
        switch display.kind {
        case .needsConfirmation, .error, .unsupported:
            return CGSize(width: fontSize * 0.9 + pad * 2, height: fontSize * 1.1)
        case .equation:
            let s = attr("Solve", smallFont).size()
            return CGSize(width: s.width + 16, height: s.height + 8)
        default:
            break
        }
        switch display.value {
        case .fraction(let neg, let n, let d)?:
            let ns = attr(n, smallFont).size(), ds = attr(d, smallFont).size()
            let lead = attr(prefix + (neg ? "−" : ""), mainFont).size().width
            return CGSize(width: lead + max(ns.width, ds.width) + pad * 2 + 4, height: ns.height + ds.height + 6)
        case .scientific(let m, let e)?:
            let ms = attr(prefix + m + "×10", mainFont).size(), es = attr(String(e), smallFont).size()
            return CGSize(width: ms.width + es.width + pad * 2, height: ms.height + es.height * 0.4)
        default:
            let s = attr(prefix + display.text, mainFont).size()
            return CGSize(width: s.width + pad * 2, height: s.height)
        }
    }

    override func draw(_ rect: CGRect) {
        let pad: CGFloat = 4
        switch display.kind {
        case .needsConfirmation, .error, .unsupported:
            let r = bounds.insetBy(dx: pad, dy: fontSize * 0.08)
            let circle = UIBezierPath(ovalIn: CGRect(x: r.midX - fontSize * 0.42, y: r.midY - fontSize * 0.42, width: fontSize * 0.84, height: fontSize * 0.84))
            textColor.withAlphaComponent(0.6).setStroke()
            circle.lineWidth = max(1, fontSize * 0.05)
            circle.stroke()
            let q = attr("?", AnswerFont.font(size: fontSize * 0.75))
            let qs = q.size()
            q.draw(at: CGPoint(x: r.midX - qs.width / 2, y: r.midY - qs.height / 2))
            return
        case .equation:
            let path = UIBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), cornerRadius: 6)
            color.withAlphaComponent(0.12).setFill()
            path.fill()
            let s = attr("Solve", smallFont)
            let sz = s.size()
            s.draw(at: CGPoint(x: (bounds.width - sz.width) / 2, y: (bounds.height - sz.height) / 2))
            return
        default:
            break
        }
        switch display.value {
        case .fraction(let neg, let n, let d)?:
            let lead = attr(prefix + (neg ? "−" : ""), mainFont)
            let leadSize = lead.size()
            lead.draw(at: CGPoint(x: pad, y: (bounds.height - leadSize.height) / 2))
            let ns = attr(n, smallFont), ds = attr(d, smallFont)
            let w = max(ns.size().width, ds.size().width)
            let x0 = pad + leadSize.width + 2
            ns.draw(at: CGPoint(x: x0 + (w - ns.size().width) / 2, y: 0))
            let barY = ns.size().height + 2
            let bar = UIBezierPath()
            bar.move(to: CGPoint(x: x0 - 1, y: barY))
            bar.addLine(to: CGPoint(x: x0 + w + 1, y: barY + 0.6))
            bar.lineWidth = max(1, fontSize * 0.06)
            bar.lineCapStyle = .round
            textColor.setStroke()
            bar.stroke()
            ds.draw(at: CGPoint(x: x0 + (w - ds.size().width) / 2, y: barY + 3))
        case .scientific(let m, let e)?:
            let es = attr(String(e), smallFont)
            let ms = attr(prefix + m + "×10", mainFont)
            let top = es.size().height * 0.4
            ms.draw(at: CGPoint(x: pad, y: top))
            es.draw(at: CGPoint(x: pad + ms.size().width, y: 0))
        default:
            attr(prefix + display.text, mainFont).draw(at: CGPoint(x: pad, y: 0))
        }
    }

    /// Re-render crisply when the page is zoomed (the overlay is scaled by a transform).
    func setRenderScale(_ s: CGFloat) {
        let target = min(UIScreen.main.scale * s, 8)
        if abs(contentScaleFactor - target) > 0.01 {
            contentScaleFactor = target
            setNeedsDisplay()
        }
    }

    func animateIn() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        alpha = 0
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { self.alpha = 1 }
    }

    // MARK: Gestures

    @objc private func tapped() { delegate?.answerTapped(self) }

    @objc private func longPressed(_ g: UILongPressGestureRecognizer) {
        if g.state == .began { delegate?.answerCopied(self) }
    }

    @objc private func panned(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: superview)
        delegate?.answerMoved(self, by: t, ended: g.state == .ended || g.state == .cancelled)
        if g.state == .changed || g.state == .ended { g.setTranslation(.zero, in: superview) }
    }
}
