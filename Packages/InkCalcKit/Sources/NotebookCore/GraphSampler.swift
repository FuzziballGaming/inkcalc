import Foundation
import MathEngine

/// A function of x ready to plot.
public struct PlotFunction {
    public let label: String
    public let expr: Expr
    public let variable: String
    let evaluator: Evaluator
    var parameters: [String: Value]

    /// Accepts "y = …", "f(x) = …", or a bare expression in x.
    public init(text: String, environment: EvaluationEnvironment = DictionaryEnvironment(),
                context: ParseContext = .empty, settings: MathSettings = .default,
                parameters: [String: Double] = [:]) throws {
        let line = try Parser.parseLine(text, context: context)
        switch line.statement {
        case .evaluate(let e):
            expr = e; variable = "x"
        case .assignment(_, let e):
            expr = e; variable = "x"
        case .functionDefinition(_, let params, let body):
            guard params.count == 1 else { throw MathError.unsupported("graphing functions of several variables") }
            expr = body; variable = params[0]
        case .equation(.variable("y"), let r):
            expr = r; variable = "x"
        default:
            throw MathError.unsupported("graphing this kind of equation")
        }
        label = text
        evaluator = Evaluator(settings: settings, environment: environment)
        self.parameters = parameters.mapValues { .number(.real($0)) }
    }

    /// Free names other than the variable that have no value: candidates for sliders.
    public func freeParameters(environment: EvaluationEnvironment) -> [String] {
        expr.variables.filter { v in
            v != variable && parameters[v] == nil && ((try? environment.value(of: v)) ?? nil) == nil && v != "pi" && v != "e"
        }.sorted()
    }

    public func value(at x: Double) -> Double {
        evaluator.resetBudget()
        var b = parameters
        b[variable] = .number(.real(x))
        guard let v = try? evaluator.evaluate(expr, binding: b), case .number(let n) = v, let d = n.doubleValue, d.isFinite else {
            return .nan
        }
        return d
    }
}

/// Adaptive sampling into polylines with discontinuity detection, plus
/// numeric features (roots, extrema, intersections).
public enum GraphSampler {
    public struct Viewport: Sendable {
        public var xMin, xMax, yMin, yMax: Double
        public init(xMin: Double, xMax: Double, yMin: Double, yMax: Double) {
            self.xMin = xMin; self.xMax = xMax; self.yMin = yMin; self.yMax = yMax
        }
    }

    /// Polylines in graph coordinates. Points where the function is undefined,
    /// or jumps across a pole, end the current polyline instead of being joined.
    public static func sample(_ f: (Double) -> Double, viewport v: Viewport, pixelWidth: Int = 600) -> [[(Double, Double)]] {
        let n = max(64, min(pixelWidth, 2000))
        let dx = (v.xMax - v.xMin) / Double(n)
        let yRange = v.yMax - v.yMin
        var segments: [[(Double, Double)]] = []
        var current: [(Double, Double)] = []
        var budget = 20_000

        func flush() {
            if current.count > 1 { segments.append(current) }
            current = []
        }

        func refine(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ depth: Int) {
            // Insert points between (x0,y0) and (x1,y1) where curvature is high.
            budget -= 1
            guard depth < 8, budget > 0 else { current.append((x1, y1)); return }
            let xm = (x0 + x1) / 2, ym = f(xm)
            if !ym.isFinite {
                flush()
                current.append((x1, y1))
                return
            }
            let linear = (y0 + y1) / 2
            let jump = abs(y1 - y0) > 0.5 * yRange
            // Pole: midpoint is not between the ends and values are large.
            if jump && (ym - y0) * (y1 - ym) < 0 && (abs(ym) > abs(y0) || abs(ym) > abs(y1)) {
                if depth >= 6 {
                    flush()
                    current.append((x1, y1))
                    return
                }
                refine(x0, y0, xm, ym, depth + 1)
                refine(xm, ym, x1, y1, depth + 1)
                return
            }
            if abs(ym - linear) > 0.002 * yRange || jump {
                refine(x0, y0, xm, ym, depth + 1)
                refine(xm, ym, x1, y1, depth + 1)
            } else {
                current.append((x1, y1))
            }
        }

        var px = v.xMin, py = f(px)
        if py.isFinite { current.append((px, py)) }
        for i in 1...n {
            let x = v.xMin + Double(i) * dx
            let y = f(x)
            if y.isFinite && py.isFinite {
                refine(px, py, x, y, 0)
            } else if y.isFinite {
                flush()
                current.append((x, y))
            } else {
                flush()
            }
            px = x; py = y
        }
        flush()
        return segments
    }

    public static func roots(_ f: (Double) -> Double, in v: Viewport, samples: Int = 1000) -> [Double] {
        var out: [Double] = []
        let dx = (v.xMax - v.xMin) / Double(samples)
        var x0 = v.xMin, y0 = f(x0)
        for i in 1...samples {
            let x1 = v.xMin + Double(i) * dx, y1 = f(x1)
            defer { x0 = x1; y0 = y1 }
            guard y0.isFinite, y1.isFinite else { continue }
            if y0 == 0 { out.append(x0); continue }
            if (y0 < 0) != (y1 < 0) {
                var lo = x0, hi = x1, flo = y0
                for _ in 0..<80 {
                    let m = (lo + hi) / 2, fm = f(m)
                    guard fm.isFinite else { break }
                    if (fm < 0) == (flo < 0) { lo = m; flo = fm } else { hi = m }
                }
                let r = (lo + hi) / 2
                // Reject sign changes across poles.
                let fr = f(r)
                if fr.isFinite && abs(fr) < 1e-6 * max(1, abs(y0), abs(y1)) { out.append(r) }
            }
        }
        var unique: [Double] = []
        for r in out.sorted() where unique.last.map({ abs($0 - r) > 1e-9 * max(1, abs(r)) }) ?? true { unique.append(r) }
        return unique
    }

    public enum ExtremumKind: Sendable { case minimum, maximum }

    public static func extrema(_ f: (Double) -> Double, in v: Viewport, samples: Int = 800) -> [(Double, Double, ExtremumKind)] {
        var out: [(Double, Double, ExtremumKind)] = []
        let dx = (v.xMax - v.xMin) / Double(samples)
        var ys: [Double] = []
        for i in 0...samples { ys.append(f(v.xMin + Double(i) * dx)) }
        for i in 1..<samples {
            let a = ys[i - 1], b = ys[i], c = ys[i + 1]
            guard a.isFinite, b.isFinite, c.isFinite else { continue }
            let kind: ExtremumKind
            if b <= a && b <= c && (b < a || b < c) { kind = .minimum } else if b >= a && b >= c && (b > a || b > c) { kind = .maximum } else { continue }
            // Golden-section refinement.
            var lo = v.xMin + Double(i - 1) * dx, hi = v.xMin + Double(i + 1) * dx
            let g = (5.0.squareRoot() - 1) / 2
            for _ in 0..<60 {
                let x1 = hi - g * (hi - lo), x2 = lo + g * (hi - lo)
                let better = kind == .minimum ? f(x1) < f(x2) : f(x1) > f(x2)
                if better { hi = x2 } else { lo = x1 }
            }
            let x = (lo + hi) / 2
            let y = f(x)
            // Skip spikes at poles.
            if y.isFinite && abs(y) < 1e12 { out.append((x, y, kind)) }
        }
        return out
    }

    public static func intersections(_ f: @escaping (Double) -> Double, _ g: @escaping (Double) -> Double, in v: Viewport) -> [(Double, Double)] {
        roots({ f($0) - g($0) }, in: v).map { ($0, f($0)) }
    }
}
