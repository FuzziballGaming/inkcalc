import Foundation

/// Deterministic pseudo-random generator (SplitMix64) for reproducible synthetic ink.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func uniform(_ a: Double, _ b: Double) -> Double {
        a + (b - a) * Double(next() >> 11) / Double(1 << 53)
    }
    public mutating func gaussian(_ sigma: Double) -> Double {
        let u1 = max(1e-12, uniform(0, 1)), u2 = uniform(0, 1)
        return sigma * (-2 * log(u1)).squareRoot() * cos(2 * Double.pi * u2)
    }
}

/// Generates SYNTHETIC handwriting from the built-in prototypes with random
/// distortion (rotation, shear, scale, jitter, stroke order/direction).
///
/// Used for pipeline tests and the evaluation harness. Because it starts
/// from the same prototypes the recognizer matches against, accuracy on
/// synthetic ink overstates accuracy on real handwriting. It must never be
/// reported as a real-handwriting result.
public struct SyntheticInk {
    public var rng: SeededRandom
    public var height: Double
    public var distortion: Double
    public private(set) var strokes: [InkStroke] = []
    public private(set) var cursorX: Double
    public var baseline: Double
    private var order = 0
    private var t = 0.0

    public init(seed: UInt64, height: Double = 40, distortion: Double = 1, origin: (Double, Double) = (100, 200)) {
        rng = SeededRandom(seed: seed)
        self.height = height
        self.distortion = distortion
        cursorX = origin.0
        baseline = origin.1
    }

    static func relativeHeight(_ l: SymbolLabel) -> (height: Double, raise: Double) {
        switch l {
        case .plus, .times, .x, .z, .a, .c: return (0.55, 0.12)
        case .minus: return (0.5, 0.25)   // template is a line; placed mid-height
        case .equals: return (0.32, 0.3)
        case .y: return (0.8, -0.3)
        case .pi: return (0.6, 0.0)
        case .lparen, .rparen: return (1.15, -0.08)
        case .sqrt: return (1.2, -0.05)
        case .caret: return (0.5, 0.6)
        case .dot, .comma: return (0.1, 0)
        default: return (1, 0)
        }
    }

    /// Writes a symbol. `scale` shrinks it (exponents), `raise` lifts its baseline in units of height.
    public mutating func write(_ label: SymbolLabel, scale: Double = 1, raise: Double = 0, width: Double? = nil) {
        let h = height * scale
        if label == .dot {
            let cx = cursorX + 0.1 * h, cy = baseline - raise * height - 0.05 * h
            addStroke([(cx, cy), (cx + 1.5, cy + 1), (cx + 2, cy + 2)])
            cursorX += 0.35 * h
            return
        }
        let candidates = BuiltinTemplates.all.filter { $0.label == label }
        guard !candidates.isEmpty else { return }
        let tpl = candidates[Int(rng.next() % UInt64(candidates.count))]
        let (relH, relRaise) = Self.relativeHeight(label)
        var strokes = tpl.rawStrokes
        // Template extent.
        let allPts = strokes.flatMap { $0 }
        let minX = allPts.map(\.x).min()!, maxX = allPts.map(\.x).max()!
        let minY = allPts.map(\.y).min()!, maxY = allPts.map(\.y).max()!
        let th = max(maxY - minY, 0.05)
        let flat = (maxY - minY) < 0.1
        var sy = flat ? h : h * relH / th
        var sx = sy * rng.uniform(1 - 0.12 * distortion, 1 + 0.12 * distortion)
        if let w = width { sx = w / max(maxX - minX, 0.05) }
        if flat && width == nil { sx = h * 0.6 / max(maxX - minX, 0.05) * rng.uniform(0.85, 1.15); sy = h }
        let rot = rng.uniform(-6, 6) * distortion * Double.pi / 180
        let shear = rng.uniform(-0.12, 0.12) * distortion
        let originY = baseline - raise * height - (flat ? h * relRaise + 0 : h * relRaise) - (flat ? 0 : (maxY - minY) * sy)
        if rng.uniform(0, 1) < 0.3 * distortion && strokes.count > 1 { strokes.reverse() }
        for var s in strokes {
            if rng.uniform(0, 1) < 0.15 * distortion { s.reverse() }
            var pts: [(Double, Double)] = []
            for p in s {
                var x = (p.x - minX) * sx, y = (p.y - minY) * sy
                x += shear * (y - (maxY - minY) * sy)
                let rx = x * cos(rot) - y * sin(rot), ry = x * sin(rot) + y * cos(rot)
                pts.append((cursorX + rx + rng.gaussian(0.012 * h * distortion),
                            originY + ry + rng.gaussian(0.012 * h * distortion)))
            }
            addStroke(pts)
        }
        let w = (maxX - minX) * sx
        cursorX += max(w, 0.15 * h) + height * rng.uniform(0.18, 0.32)
    }

    public mutating func write(_ text: String, scale: Double = 1, raise: Double = 0) {
        for ch in text {
            if ch == " " { cursorX += height * 0.5; continue }
            guard let l = SymbolLabel(rawValue: String(ch == "*" ? "×" : ch)) else { continue }
            write(l, scale: scale, raise: raise)
        }
    }

    /// Writes a stacked fraction at the cursor.
    public mutating func fraction(_ num: String, _ den: String) {
        let startX = cursorX
        let saveBase = baseline
        var top = SyntheticInk(seed: rng.next(), height: height * 0.8, distortion: distortion, origin: (startX + 0.1 * height, baseline - 0.75 * height))
        top.order = order; top.t = t
        top.write(num)
        var bottom = SyntheticInk(seed: rng.next(), height: height * 0.8, distortion: distortion, origin: (startX + 0.1 * height, baseline + 0.55 * height))
        bottom.order = top.order; bottom.t = top.t
        bottom.write(den)
        let width = max(top.cursorX, bottom.cursorX) - startX
        strokes += top.strokes
        order = top.order
        // bar written between numerator and denominator in time
        let barY = baseline - 0.62 * height
        addStroke([(startX, barY), (startX + width * 0.5, barY + 0.5), (startX + width, barY)])
        for s in bottom.strokes { var s2 = s; s2.order = order; order += 1; strokes.append(s2) }
        cursorX = startX + width + 0.3 * height
        baseline = saveBase
    }

    mutating func addStroke(_ pts: [(Double, Double)]) {
        var ink: [InkPoint] = []
        for p in pts {
            ink.append(InkPoint(x: p.0, y: p.1, t: t, force: 1))
            t += 0.008
        }
        // Densify straight segments the way a 240 Hz pencil samples them.
        var dense: [InkPoint] = []
        for i in 0..<ink.count {
            if i > 0 {
                let a = ink[i - 1], b = ink[i]
                let d = hypot(b.x - a.x, b.y - a.y)
                let n = Int(d / 2)
                if n > 1 { for k in 1..<n { let f = Double(k) / Double(n); dense.append(InkPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, t: a.t, force: 1)) } }
            }
            dense.append(ink[i])
        }
        strokes.append(InkStroke(key: "s\(order)-\(rng.next() % 100000)", points: dense, order: order))
        order += 1
        t += 0.15
    }
}
