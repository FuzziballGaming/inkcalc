import Foundation

/// Descriptive statistics over a data list. Uses exact rational arithmetic
/// where the inputs are exact (means, medians, variances); square roots are
/// approximate.
///
/// Quartiles use the "median of halves" method (exclude the median when n is
/// odd), the same method as TI-83/84 calculators commonly used in AP Statistics.
public enum Statistics {
    static func call(_ name: String, _ xs: [Number]) throws -> Number {
        guard !xs.isEmpty else { throw MathError.domain("\(name) of an empty list") }
        switch name {
        case "count": return Number(xs.count)
        case "sum": return try sum(xs)
        case "mean": return try mean(xs)
        case "median": return try median(xs)
        case "mode": return try mode(xs)
        case "var": return try variance(xs, sample: true)
        case "varp": return try variance(xs, sample: false)
        case "stdev": return try sqrtNumber(try variance(xs, sample: true))
        case "stdevp": return try sqrtNumber(try variance(xs, sample: false))
        case "Q_1": return try quartiles(xs).q1
        case "Q_3": return try quartiles(xs).q3
        case "range":
            let s = try sorted(xs)
            return try Number.subtract(s.last!, s.first!)
        default: throw MathError.undefinedFunction(name)
        }
    }

    public static func sum(_ xs: [Number]) throws -> Number {
        try xs.reduce(Number.zero) { try Number.add($0, $1) }
    }

    public static func mean(_ xs: [Number]) throws -> Number {
        try Number.divide(try sum(xs), Number(xs.count))
    }

    static func sorted(_ xs: [Number]) throws -> [Number] {
        for x in xs { if case .complex = x { throw MathError.domain("cannot sort complex numbers") } }
        return xs.sorted { Number.compare($0, $1)! < 0 }
    }

    static func medianOfSorted(_ s: [Number]) throws -> Number {
        let n = s.count
        if n % 2 == 1 { return s[n / 2] }
        return try Number.divide(try Number.add(s[n / 2 - 1], s[n / 2]), Number(2))
    }

    public static func median(_ xs: [Number]) throws -> Number { try medianOfSorted(try sorted(xs)) }

    public static func mode(_ xs: [Number]) throws -> Number {
        var counts: [Number: Int] = [:]
        for x in xs { counts[x, default: 0] += 1 }
        let best = counts.values.max()!
        guard best > 1 else { throw MathError.domain("no value repeats, so there is no mode") }
        let modes = try sorted(counts.filter { $0.value == best }.map(\.key))
        guard modes.count == 1 else { throw MathError.domain("more than one mode") }
        return modes[0]
    }

    public static func variance(_ xs: [Number], sample: Bool) throws -> Number {
        let n = xs.count
        if sample && n < 2 { throw MathError.domain("sample variance needs at least 2 values") }
        let m = try mean(xs)
        var ss = Number.zero
        for x in xs {
            let d = try Number.subtract(x, m)
            ss = try Number.add(ss, try Number.multiply(d, d))
        }
        return try Number.divide(ss, Number(sample ? n - 1 : n))
    }

    static func sqrtNumber(_ v: Number) throws -> Number {
        if case .exact(let r) = v, let root = r.exactSquareRoot() { return .exact(root) }
        guard let d = v.doubleValue else { throw MathError.unsupported("complex statistics") }
        return .real(Foundation.sqrt(d))
    }

    public static func quartiles(_ xs: [Number]) throws -> (q1: Number, q3: Number) {
        let s = try sorted(xs)
        let n = s.count
        guard n >= 2 else { return (s[0], s[0]) }
        let lower = Array(s[0..<(n / 2)])
        let upper = Array(s[((n + 1) / 2)...])
        return (try medianOfSorted(lower), try medianOfSorted(upper))
    }

    // MARK: Inference helpers (doubles)

    public struct Summary: Sendable {
        public var n: Int
        public var mean: Double
        public var sd: Double
    }

    public static func summary(_ xs: [Double]) throws -> Summary {
        guard xs.count >= 2 else { throw MathError.domain("need at least 2 values") }
        let n = Double(xs.count)
        let m = xs.reduce(0, +) / n
        let ss = xs.reduce(0) { $0 + ($1 - m) * ($1 - m) }
        return Summary(n: xs.count, mean: m, sd: Foundation.sqrt(ss / (n - 1)))
    }

    /// Linear regression y = a + b x with correlation r (least squares).
    public static func linearRegression(x: [Double], y: [Double]) throws -> (a: Double, b: Double, r: Double) {
        guard x.count == y.count, x.count >= 2 else { throw MathError.domain("need matching lists of 2+ values") }
        let n = Double(x.count)
        let mx = x.reduce(0, +) / n, my = y.reduce(0, +) / n
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for (a, b) in zip(x, y) {
            sxx += (a - mx) * (a - mx)
            syy += (b - my) * (b - my)
            sxy += (a - mx) * (b - my)
        }
        guard sxx > 0 else { throw MathError.domain("x values are all equal") }
        let slope = sxy / sxx
        let r = syy > 0 ? sxy / Foundation.sqrt(sxx * syy) : 1
        return (my - slope * mx, slope, r)
    }
}
