import Foundation

// Exact rational numbers in lowest terms with a positive denominator.
//
// Every operation that could grow without bound returns an optional: nil
// means the exact result would exceed `maxBits`, and the evaluator then
// continues with a floating-point approximation and marks the result
// as approximate.

public struct Rational: Hashable, Comparable, CustomStringConvertible, Sendable {
    public let numerator: BigInt
    public let denominator: BigInt

    /// Largest numerator or denominator size (in bits) kept exactly.
    public static let maxBits = 2048

    public static let zero = Rational(0)
    public static let one = Rational(1)

    public init(_ n: Int) {
        numerator = BigInt(n)
        denominator = .one
    }

    public init(_ n: BigInt) {
        numerator = n
        denominator = .one
    }

    /// Builds n/d in lowest terms. `d` must be non-zero.
    public init(_ n: BigInt, _ d: BigInt) {
        precondition(!d.isZero, "Rational with zero denominator")
        var n = n, d = d
        if d.isNegative { n = -n; d = -d }
        let g = BigInt.gcd(n, d)
        if !g.isZero && g != .one {
            n = n / g
            d = d / g
        }
        numerator = n
        denominator = d
    }

    public init(_ n: Int, _ d: Int) { self.init(BigInt(n), BigInt(d)) }

    /// Parses decimal text such as "12", "0.125", "3.5e-4" exactly.
    public init?(decimal text: String) {
        var mantissa = text.lowercased()
        var exponent = 0
        if let eIdx = mantissa.firstIndex(of: "e") {
            guard let e = Int(mantissa[mantissa.index(after: eIdx)...]), abs(e) <= 400 else { return nil }
            exponent = e
            mantissa = String(mantissa[..<eIdx])
        }
        var digits = mantissa
        if let dot = mantissa.firstIndex(of: ".") {
            let frac = mantissa[mantissa.index(after: dot)...]
            exponent -= frac.count
            digits = String(mantissa[..<dot]) + frac
        }
        if digits.isEmpty || digits == "-" { return nil }
        guard let n = BigInt(digits) else { return nil }
        if exponent >= 0 {
            self.init(n * BigInt(10).power(exponent))
        } else {
            self.init(n, BigInt(10).power(-exponent))
        }
    }

    public var isInteger: Bool { denominator == .one }
    public var isZero: Bool { numerator.isZero }
    public var isNegative: Bool { numerator.isNegative }
    public var signum: Int { numerator.signum }
    public var doubleValue: Double {
        if isInteger { return numerator.doubleValue }
        let nb = numerator.bitWidth, db = denominator.bitWidth
        if nb < 1000 && db < 1000 { return numerator.doubleValue / denominator.doubleValue }
        // Scale both down to avoid inf/inf.
        let shift = max(nb, db) - 60
        let n = BigInt.shiftRightMag(numerator.mag, shift)
        let d = BigInt.shiftRightMag(denominator.mag, shift)
        let nv = BigInt.toDouble(n), dv = BigInt.toDouble(d)
        if dv == 0 { return numerator.isNegative ? -.infinity : .infinity }
        return (numerator.isNegative ? -nv : nv) / dv
    }

    var fitsLimits: Bool { numerator.bitWidth <= Rational.maxBits && denominator.bitWidth <= Rational.maxBits }

    public var description: String {
        isInteger ? numerator.description : "\(numerator)/\(denominator)"
    }

    public static func < (a: Rational, b: Rational) -> Bool {
        a.numerator * b.denominator < b.numerator * a.denominator
    }

    public static prefix func - (a: Rational) -> Rational { Rational(-a.numerator, a.denominator) }

    public func adding(_ b: Rational) -> Rational? {
        let r = Rational(numerator * b.denominator + b.numerator * denominator, denominator * b.denominator)
        return r.fitsLimits ? r : nil
    }

    public func subtracting(_ b: Rational) -> Rational? { adding(-b) }

    public func multiplying(_ b: Rational) -> Rational? {
        let r = Rational(numerator * b.numerator, denominator * b.denominator)
        return r.fitsLimits ? r : nil
    }

    /// nil when b is zero or the result is too large.
    public func dividing(_ b: Rational) -> Rational? {
        if b.isZero { return nil }
        let r = Rational(numerator * b.denominator, denominator * b.numerator)
        return r.fitsLimits ? r : nil
    }

    /// Integer power; nil if the result would exceed the size limit or 0^negative.
    public func power(_ e: Int) -> Rational? {
        if e == 0 { return .one }
        if isZero { return e > 0 ? .zero : nil }
        let mag = e.magnitude
        // Estimate size before computing.
        let estBits = max(numerator.bitWidth, denominator.bitWidth) * Int(min(mag, UInt(Int.max / 4096)))
        if estBits > Rational.maxBits + 64 && !(numerator.magnitude == .one && denominator == .one) { return nil }
        let n = numerator.power(Int(mag)), d = denominator.power(Int(mag))
        let r = e > 0 ? Rational(n, d) : Rational(d, n)
        return r.fitsLimits ? r : nil
    }

    /// Exact square root when both parts are perfect squares.
    public func exactSquareRoot() -> Rational? {
        guard !isNegative else { return nil }
        let n = numerator.isqrt(), d = denominator.isqrt()
        guard n * n == numerator, d * d == denominator else { return nil }
        return Rational(n, d)
    }

    /// Exact k-th root for small k when it exists.
    public func exactRoot(_ k: Int) -> Rational? {
        if k == 2 { return exactSquareRoot() }
        guard k > 0, k <= 64 else { return nil }
        let neg = isNegative
        if neg && k % 2 == 0 { return nil }
        let approx = Swift.abs(doubleValue)
        guard approx.isFinite else { return nil }
        func root(_ v: BigInt) -> BigInt? {
            let guess = Foundation.pow(v.doubleValue, 1.0 / Double(k)).rounded()
            guard guess.isFinite, guess < 1e15 else { return nil }
            for c in [guess - 1, guess, guess + 1] where c >= 0 {
                let b = BigInt(Int(c))
                if b.power(k) == v { return b }
            }
            return nil
        }
        guard let n = root(numerator.magnitude), let d = root(denominator) else { return nil }
        return Rational(neg ? -n : n, d)
    }

    /// Floor as BigInt.
    public var floor: BigInt {
        let (q, r) = numerator.quotientAndRemainder(dividingBy: denominator)
        return (r.isZero || !numerator.isNegative) ? q : q - .one
    }
}

extension BigInt {
    static func toDouble(_ m: [UInt32]) -> Double {
        var d = 0.0
        for limb in m.reversed() { d = d * 4294967296.0 + Double(limb) }
        return d
    }
}
