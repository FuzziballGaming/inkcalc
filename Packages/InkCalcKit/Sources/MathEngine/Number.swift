import Foundation

/// Settings that change how expressions are evaluated.
public struct MathSettings: Hashable, Codable, Sendable {
    public enum AngleUnit: String, Codable, Sendable, CaseIterable { case radians, degrees }

    public var angleUnit: AngleUnit
    /// When false, operations that leave the reals (√-1, ln(-2)) are domain errors.
    public var allowComplex: Bool

    public init(angleUnit: AngleUnit = .radians, allowComplex: Bool = false) {
        self.angleUnit = angleUnit
        self.allowComplex = allowComplex
    }

    public static let `default` = MathSettings()
}

/// Errors produced while parsing or evaluating. Each case maps onto a
/// result category the UI can show distinctly (undefined vs unsupported vs error).
public enum MathError: Error, Hashable, CustomStringConvertible, Sendable {
    case syntax(String)
    case undefinedVariable(String)
    case undefinedFunction(String)
    case divisionByZero
    case domain(String)
    case indeterminate(String)
    case overflow
    case unsupported(String)
    case tooComplex
    case recursionLimit
    case circularReference([String])
    case wrongArgumentCount(String, expected: String)
    case notSolvable(String)

    public var description: String {
        switch self {
        case .syntax(let m): return "Syntax: \(m)"
        case .undefinedVariable(let n): return "\(n) is not defined"
        case .undefinedFunction(let n): return "Unknown function \(n)"
        case .divisionByZero: return "Division by zero"
        case .domain(let m): return "Undefined: \(m)"
        case .indeterminate(let m): return "Indeterminate: \(m)"
        case .overflow: return "Result is too large"
        case .unsupported(let m): return "Not supported yet: \(m)"
        case .tooComplex: return "Expression is too large to evaluate"
        case .recursionLimit: return "Too much nesting or recursion"
        case .circularReference(let names): return "Circular reference: \(names.joined(separator: " → "))"
        case .wrongArgumentCount(let f, let e): return "\(f) takes \(e) argument(s)"
        case .notSolvable(let m): return "Cannot solve: \(m)"
        }
    }

    /// True for mathematically undefined results (as opposed to input or support problems).
    public var isUndefined: Bool {
        switch self {
        case .divisionByZero, .domain, .indeterminate: return true
        default: return false
        }
    }
}

/// A complex number with floating-point parts.
public struct Complex: Hashable, Sendable {
    public var re: Double
    public var im: Double
    public init(_ re: Double, _ im: Double) { self.re = re; self.im = im }

    public var magnitude: Double { hypot(re, im) }
    public var argument: Double { atan2(im, re) }

    public static func + (a: Complex, b: Complex) -> Complex { Complex(a.re + b.re, a.im + b.im) }
    public static func - (a: Complex, b: Complex) -> Complex { Complex(a.re - b.re, a.im - b.im) }
    public static func * (a: Complex, b: Complex) -> Complex {
        Complex(a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re)
    }
    public static func / (a: Complex, b: Complex) -> Complex {
        let d = b.re * b.re + b.im * b.im
        return Complex((a.re * b.re + a.im * b.im) / d, (a.im * b.re - a.re * b.im) / d)
    }
    public static func exp(_ z: Complex) -> Complex {
        let m = Foundation.exp(z.re)
        return Complex(m * cos(z.im), m * sin(z.im))
    }
    public static func log(_ z: Complex) -> Complex { Complex(Foundation.log(z.magnitude), z.argument) }
    public static func pow(_ a: Complex, _ b: Complex) -> Complex {
        if a.re == 0 && a.im == 0 { return Complex(0, 0) }
        return exp(b * log(a))
    }
    public static func sqrt(_ z: Complex) -> Complex {
        let m = z.magnitude
        let re = Foundation.sqrt((m + z.re) / 2)
        let im = Foundation.sqrt((m - z.re) / 2)
        return Complex(re, z.im < 0 ? -im : im)
    }
}

/// A scalar value. `exact` values are rationals computed without rounding;
/// `real` values are IEEE doubles; `complex` values have a non-zero imaginary part.
public enum Number: Hashable, Sendable, CustomStringConvertible {
    case exact(Rational)
    case real(Double)
    case complex(Complex)

    public static let zero = Number.exact(.zero)
    public static let one = Number.exact(.one)

    public init(_ i: Int) { self = .exact(Rational(i)) }

    public var isExact: Bool { if case .exact = self { return true }; return false }

    public var rational: Rational? { if case .exact(let r) = self { return r }; return nil }

    public var doubleValue: Double? {
        switch self {
        case .exact(let r): return r.doubleValue
        case .real(let d): return d
        case .complex: return nil
        }
    }

    public var complexValue: Complex {
        switch self {
        case .exact(let r): return Complex(r.doubleValue, 0)
        case .real(let d): return Complex(d, 0)
        case .complex(let c): return c
        }
    }

    public var isZero: Bool {
        switch self {
        case .exact(let r): return r.isZero
        case .real(let d): return d == 0
        case .complex(let c): return c.re == 0 && c.im == 0
        }
    }

    /// Integer value if this number is an exact integer that fits in Int.
    public var exactInt: Int? {
        if case .exact(let r) = self, r.isInteger { return r.numerator.intValue }
        return nil
    }

    /// Integer value for exact integers or doubles within rounding of an integer.
    public var nearInt: Int? {
        if let i = exactInt { return i }
        if case .real(let d) = self, d.isFinite, abs(d) < 1e15, abs(d - d.rounded()) < 1e-9 * max(1, abs(d)) {
            return Int(d.rounded())
        }
        return nil
    }

    public var description: String {
        switch self {
        case .exact(let r): return r.description
        case .real(let d): return String(d)
        case .complex(let c): return "\(c.re)+\(c.im)i"
        }
    }

    /// Collapses complex values whose imaginary part is negligible.
    static func fromComplex(_ c: Complex) -> Number {
        let scale = max(1, abs(c.re))
        if abs(c.im) <= 1e-14 * scale { return .real(c.re) }
        return .complex(c)
    }

    static func checked(_ d: Double) throws -> Number {
        if d.isNaN { throw MathError.domain("not a real number") }
        if d.isInfinite { throw MathError.overflow }
        return .real(d)
    }

    static func checked(_ c: Complex) throws -> Number {
        if c.re.isNaN || c.im.isNaN { throw MathError.domain("not a number") }
        if c.re.isInfinite || c.im.isInfinite { throw MathError.overflow }
        return fromComplex(c)
    }

    // MARK: Arithmetic

    public static func add(_ a: Number, _ b: Number) throws -> Number {
        switch (a, b) {
        case (.exact(let x), .exact(let y)):
            if let r = x.adding(y) { return .exact(r) }
            return try checked(x.doubleValue + y.doubleValue)
        case (.complex, _), (_, .complex):
            return try checked(a.complexValue + b.complexValue)
        default:
            return try checked(a.doubleValue! + b.doubleValue!)
        }
    }

    public static func negate(_ a: Number) -> Number {
        switch a {
        case .exact(let r): return .exact(-r)
        case .real(let d): return .real(-d)
        case .complex(let c): return .complex(Complex(-c.re, -c.im))
        }
    }

    public static func subtract(_ a: Number, _ b: Number) throws -> Number { try add(a, negate(b)) }

    public static func multiply(_ a: Number, _ b: Number) throws -> Number {
        switch (a, b) {
        case (.exact(let x), .exact(let y)):
            if let r = x.multiplying(y) { return .exact(r) }
            return try checked(x.doubleValue * y.doubleValue)
        case (.complex, _), (_, .complex):
            return try checked(a.complexValue * b.complexValue)
        default:
            return try checked(a.doubleValue! * b.doubleValue!)
        }
    }

    public static func divide(_ a: Number, _ b: Number) throws -> Number {
        if b.isZero {
            if a.isZero { throw MathError.indeterminate("0 ÷ 0") }
            throw MathError.divisionByZero
        }
        switch (a, b) {
        case (.exact(let x), .exact(let y)):
            if let r = x.dividing(y) { return .exact(r) }
            return try checked(x.doubleValue / y.doubleValue)
        case (.complex, _), (_, .complex):
            return try checked(a.complexValue / b.complexValue)
        default:
            return try checked(a.doubleValue! / b.doubleValue!)
        }
    }

    public static func power(_ a: Number, _ b: Number, settings: MathSettings) throws -> Number {
        if a.isZero && b.isZero { throw MathError.indeterminate("0⁰") }
        if a.isZero, let bd = b.doubleValue, bd < 0 { throw MathError.divisionByZero }
        if case .exact(let x) = a, case .exact(let y) = b {
            if y.isInteger, let e = y.numerator.intValue {
                if let r = x.power(e) { return .exact(r) }
                return try checked(Foundation.pow(x.doubleValue, y.doubleValue))
            }
            // Rational exponent p/q: try an exact q-th root.
            if let q = y.denominator.intValue, q <= 64, let p = y.numerator.intValue,
               let root = x.exactRoot(q), let r = root.power(p) {
                return .exact(r)
            }
            if x.isNegative {
                // Odd roots of negative numbers are real: (-8)^(1/3) = -2.
                if let q = y.denominator.intValue, q % 2 == 1 {
                    let mag = Foundation.pow(-x.doubleValue, y.doubleValue)
                    let odd = (y.numerator.intValue ?? 0) % 2 != 0
                    return try checked(odd ? -mag : mag)
                }
                return try complexPower(a, b, settings: settings)
            }
            return try checked(Foundation.pow(x.doubleValue, y.doubleValue))
        }
        if case .complex = a { return try complexPower(a, b, settings: settings) }
        if case .complex = b { return try complexPower(a, b, settings: settings) }
        let x = a.doubleValue!, y = b.doubleValue!
        if x < 0 && y != y.rounded() { return try complexPower(a, b, settings: settings) }
        return try checked(Foundation.pow(x, y))
    }

    private static func complexPower(_ a: Number, _ b: Number, settings: MathSettings) throws -> Number {
        guard settings.allowComplex else {
            throw MathError.domain("negative number to a non-integer power")
        }
        return try checked(Complex.pow(a.complexValue, b.complexValue))
    }

    public static func compare(_ a: Number, _ b: Number) -> Int? {
        switch (a, b) {
        case (.exact(let x), .exact(let y)): return x == y ? 0 : (x < y ? -1 : 1)
        case (.complex, _), (_, .complex): return nil
        default:
            let x = a.doubleValue!, y = b.doubleValue!
            return x == y ? 0 : (x < y ? -1 : 1)
        }
    }
}
