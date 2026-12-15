import UIKit
import NotebookCore

/// Draws paper patterns. Shared by the on-screen paper and PDF export.
enum PaperRenderer {
    static func paperColor(_ p: PaperStyle) -> UIColor {
        p.dark ? UIColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1) : UIColor(red: 1, green: 0.995, blue: 0.985, alpha: 1)
    }

    static func lineColor(_ p: PaperStyle, strong: Bool = false) -> UIColor {
        if p.dark { return UIColor(white: 1, alpha: strong ? 0.18 : 0.09) }
        return UIColor(red: 0.35, green: 0.5, blue: 0.7, alpha: strong ? 0.32 : 0.16)
    }

    /// Draws the pattern for `rect` (page coordinates) into `ctx`.
    static func draw(_ p: PaperStyle, pageSize: CGSize, in rect: CGRect, context ctx: CGContext, scale: CGFloat) {
        ctx.setFillColor(paperColor(p).cgColor)
        ctx.fill(rect)
        let s = CGFloat(max(6, p.spacing))
        let hair = max(0.5, 1 / scale)
        switch p.kind {
        case .blank:
            break
        case .ruled:
            ctx.setStrokeColor(lineColor(p, strong: true).cgColor)
            ctx.setLineWidth(hair)
            var y = (floor(rect.minY / s) + 1) * s
            let top = s * 3
            while y <= rect.maxY {
                if y >= top { ctx.move(to: CGPoint(x: rect.minX, y: y)); ctx.addLine(to: CGPoint(x: rect.maxX, y: y)) }
                y += s
            }
            ctx.strokePath()
            // Margin line.
            let mx = s * 3
            if rect.minX <= mx && rect.maxX >= mx {
                ctx.setStrokeColor(UIColor(red: 0.85, green: 0.35, blue: 0.35, alpha: p.dark ? 0.35 : 0.45).cgColor)
                ctx.move(to: CGPoint(x: mx, y: rect.minY)); ctx.addLine(to: CGPoint(x: mx, y: rect.maxY))
                ctx.strokePath()
            }
        case .engineering, .graph:
            let majorEvery = p.kind == .graph ? 5 : 0
            drawGrid(ctx, rect: rect, spacing: s, color: lineColor(p), width: hair, skipEvery: majorEvery)
            if majorEvery > 0 {
                drawGrid(ctx, rect: rect, spacing: s * CGFloat(majorEvery), color: lineColor(p, strong: true), width: hair * 1.5, skipEvery: 0)
            }
        case .dotGrid:
            ctx.setFillColor(lineColor(p, strong: true).cgColor)
            let r = max(0.9, 1.2 / scale)
            var y = (floor(rect.minY / s)) * s
            while y <= rect.maxY + s {
                var x = (floor(rect.minX / s)) * s
                while x <= rect.maxX + s {
                    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
                    x += s
                }
                y += s
            }
        }
    }

    private static func drawGrid(_ ctx: CGContext, rect: CGRect, spacing s: CGFloat, color: UIColor, width: CGFloat, skipEvery: Int) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        var i = Int(floor(rect.minX / s))
        while CGFloat(i) * s <= rect.maxX {
            if skipEvery == 0 || i % skipEvery != 0 {
                let x = CGFloat(i) * s
                ctx.move(to: CGPoint(x: x, y: rect.minY)); ctx.addLine(to: CGPoint(x: x, y: rect.maxY))
            }
            i += 1
        }
        var j = Int(floor(rect.minY / s))
        while CGFloat(j) * s <= rect.maxY {
            if skipEvery == 0 || j % skipEvery != 0 {
                let y = CGFloat(j) * s
                ctx.move(to: CGPoint(x: rect.minX, y: y)); ctx.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
            j += 1
        }
        ctx.strokePath()
    }
}

/// On-screen paper. Uses CATiledLayer so zoomed-in paper is drawn in tiles at
/// the needed resolution instead of one huge bitmap.
final class PaperView: UIView {
    override class var layerClass: AnyClass { CATiledLayer.self }

    /// Read from the tile-drawing threads; only replaced on the main thread.
    private let state = PaperState()

    var paper: PaperStyle {
        get { state.get().0 }
        set { state.set(newValue, pageSize); layer.contents = nil; setNeedsDisplay() }
    }
    var pageSize: CGSize = .zero {
        didSet { state.set(paper, pageSize) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = true
        let tiled = layer as! CATiledLayer
        tiled.tileSize = CGSize(width: 512, height: 512)
        tiled.levelsOfDetail = 4
        tiled.levelsOfDetailBias = 3
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let (p, size) = state.get()
        let scale = ctx.ctm.a / max(1, UIScreen.main.scale)
        PaperRenderer.draw(p, pageSize: size, in: rect, context: ctx, scale: max(0.25, scale))
    }
}

private final class PaperState: @unchecked Sendable {
    private let lock = NSLock()
    private var paper = PaperStyle.default
    private var size = CGSize.zero
    func get() -> (PaperStyle, CGSize) { lock.lock(); defer { lock.unlock() }; return (paper, size) }
    func set(_ p: PaperStyle, _ s: CGSize) { lock.lock(); paper = p; size = s; lock.unlock() }
}
