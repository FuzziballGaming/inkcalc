import Foundation

/// Numerical calculus: derivative(f, x, a) and integral(f, x, a, b).
public enum Calculus {
    static func call(_ name: String, _ args: [Expr], evaluator ev: Evaluator) throws -> Number {
        guard args.count >= 3, case .variable(let v) = args[1] else {
            throw MathError.wrongArgumentCount(name, expected: name == "derivative" ? "(f, x, a)" : "(f, x, a, b)")
        }
        let f: (Double) throws -> Double = { x in
            guard let d = try ev.evaluate(args[0], binding: [v: .number(.real(x))]).number?.doubleValue else {
                throw MathError.unsupported("complex values in calculus")
            }
            return d
        }
        func real(_ e: Expr) throws -> Double {
            guard let d = try ev.evaluateNumber(e).doubleValue else { throw MathError.unsupported("complex bound") }
            return d
        }
        if name == "derivative" {
            guard args.count == 3 else { throw MathError.wrongArgumentCount(name, expected: "3") }
            return try Number.checked(try derivative(f, at: try real(args[2])))
        }
        guard args.count == 4 else { throw MathError.wrongArgumentCount(name, expected: "4") }
        return try Number.checked(try integrate(f, from: try real(args[2]), to: try real(args[3])))
    }

    /// Five-point central difference with Richardson-style step choice.
    public static func derivative(_ f: (Double) throws -> Double, at x: Double) throws -> Double {
        let h = max(1e-5, abs(x) * 1e-5)
        let d1 = (try f(x - 2 * h) - 8 * f(x - h) + 8 * f(x + h) - f(x + 2 * h)) / (12 * h)
        let h2 = h / 2
        let d2 = (try f(x - 2 * h2) - 8 * f(x - h2) + 8 * f(x + h2) - f(x + 2 * h2)) / (12 * h2)
        guard d1.isFinite, d2.isFinite else { throw MathError.domain("not differentiable here") }
        // If the two estimates disagree badly, the function is likely not smooth at x.
        if abs(d1 - d2) > 1e-3 * max(1, abs(d2)) { throw MathError.domain("not differentiable here") }
        return d2 + (d2 - d1) / 15
    }

    /// Adaptive Gauss–Kronrod (7/15) quadrature with a bounded number of subdivisions.
    public static func integrate(_ f: (Double) throws -> Double, from a: Double, to b: Double,
                                 tolerance: Double = 1e-10) throws -> Double {
        guard a.isFinite, b.isFinite else { throw MathError.unsupported("infinite bounds") }
        if a == b { return 0 }
        if a > b { return -(try integrate(f, from: b, to: a, tolerance: tolerance)) }
        var budget = 2000
        func gk(_ lo: Double, _ hi: Double) throws -> (Double, Double) {
            let c = (lo + hi) / 2, hl = (hi - lo) / 2
            var k = wk[7] * (try f(c)), g = wg[3] * (try f(c))
            for i in 0..<7 {
                let dx = hl * xk[i]
                let s = try f(c - dx) + f(c + dx)
                k += wk[i] * s
                if i % 2 == 1 { g += wg[i / 2] * s }
            }
            return (k * hl, abs((k - g) * hl))
        }
        func recurse(_ lo: Double, _ hi: Double, _ tol: Double, _ depth: Int) throws -> Double {
            budget -= 1
            if budget < 0 { throw MathError.tooComplex }
            let (val, err) = try gk(lo, hi)
            guard val.isFinite else { throw MathError.domain("integral diverges") }
            if err <= max(tol, 1e-15 * abs(val)) || depth > 40 { return val }
            let mid = (lo + hi) / 2
            return try recurse(lo, mid, tol / 2, depth + 1) + recurse(mid, hi, tol / 2, depth + 1)
        }
        return try recurse(a, b, tolerance, 0)
    }

    // Kronrod 15-point nodes (positive half, descending) and weights.
    private static let xk: [Double] = [0.991455371120812639, 0.949107912342758525, 0.864864423359769073,
                                       0.741531185599394440, 0.586087235467691130, 0.405845151377397167,
                                       0.207784955007898468, 0.0]
    private static let wk: [Double] = [0.022935322010529225, 0.063092092629978553, 0.104790010322250184,
                                       0.140653259715525919, 0.169004726639267903, 0.190350578064785410,
                                       0.204432940075298892, 0.209482141084727828]
    // Gauss 7-point weights matching Kronrod nodes 1, 3, 5 and the centre.
    private static let wg: [Double] = [0.129484966168869693, 0.279705391489276668, 0.381830050505118945,
                                       0.417959183673469388]
}
