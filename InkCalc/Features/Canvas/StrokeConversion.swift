import PencilKit
import InkRecognition

/// Converts PencilKit strokes into the recognizer's platform-independent form.
enum StrokeConversion {
    /// A stable identifier for a stroke. PKStroke has no identifier in
    /// iPadOS 16, so the key combines the path's creation date, point count
    /// and rendered bounds. Moving or partially erasing a stroke changes its
    /// key, which correctly triggers re-recognition of that line.
    static func key(_ s: PKStroke) -> String {
        let b = s.renderBounds
        let t = s.path.creationDate.timeIntervalSinceReferenceDate
        return String(format: "%.4f-%d-%.1f-%.1f-%.1f-%.1f", t, s.path.count, b.minX, b.minY, b.width, b.height)
    }

    static func inkStrokes(_ drawing: PKDrawing) -> [InkStroke] {
        var out: [InkStroke] = []
        out.reserveCapacity(drawing.strokes.count)
        for (i, s) in drawing.strokes.enumerated() {
            // Highlighter strokes are annotations, not math.
            if s.ink.inkType == .marker { continue }
            let tf = s.transform
            var pts: [InkPoint] = []
            pts.reserveCapacity(s.path.count)
            for p in s.path {
                let loc = p.location.applying(tf)
                pts.append(InkPoint(x: Double(loc.x), y: Double(loc.y), t: p.timeOffset, force: Double(p.force)))
            }
            guard !pts.isEmpty else { continue }
            out.append(InkStroke(key: key(s), points: pts, order: i))
        }
        return out
    }
}
