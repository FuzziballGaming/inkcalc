import Foundation

/// Built-in constants and functions.
public enum Builtins {
    public static let constantNames: Set<String> = ["pi", "e"]

    static let trigFunctions: Set<String> = ["sin", "cos", "tan", "sec", "csc", "cot"]
    static let inverseTrig: Set<String> = ["asin", "acos", "atan", "arcsin", "arccos", "arctan"]
    static let statsFunctions: Set<String> = ["mean", "median", "mode", "sum", "count", "var", "varp", "stdev", "stdevp", "Q_1", "Q_3", "range"]

    public static let functionNames: Set<String> = trigFunctions.union(inverseTrig).union(statsFunctions).union([
        "sinh", "cosh", "tanh", "ln", "log", "exp", "sqrt", "cbrt", "root", "abs",
        "floor", "ceil", "round", "sign", "min", "max", "gcd", "lcm", "mod", "nCr", "nPr",
        "deg", "rad", "atan2", "dot", "cross", "norm", "derivative", "integral",
    ])

    static let inverseName: [String: String] = ["sin": "asin", "cos": "acos", "tan": "atan"]

    static func constant(_ name: String, settings: MathSettings) -> Number? {
        switch name {
        case "pi": return .real(Double.pi)
        case "e": return .real(M_E)
        case "i": return settings.allowComplex ? .complex(Complex(0, 1)) : nil
        default: return nil
        }
    }

    // MARK: Helpers

    static func real(_ n: Number, _ fname: String) throws -> Double {
        guard let d = n.doubleValue else { throw MathError.unsupported("\(fname) of a complex number") }
        return d
    }

    static func degreesToRadians(_ v: Number) throws -> Number {
        try Number.checked(try real(v, "°") * Double.pi / 180)
    }

    static func factorial(_ n: Number) throws -> Number {
        if let i = n.exactInt {
            guard i >= 0 else { throw MathError.domain("factorial of a negative integer") }
            guard i <= 300 else { throw MathError.overflow }
            var r = BigInt.one
            if i > 1 { for k in 2...i { r = r * BigInt(k) } }
            return .exact(Rational(r))
        }
        let x = try real(n, "!")
        if x < 0 && x == x.rounded() { throw MathError.domain("factorial of a negative integer") }
        return try Number.checked(tgamma(x + 1))
    }

    /// Angle in exact degrees if the argument is a recognizable exact angle.
    private static func exactDegrees(_ arg: Expr, _ value: Number, settings: MathSettings) -> Rational? {
        if case .degrees(let inner) = arg, case .number(let r) = inner { return r }
        if settings.angleUnit == .degrees, case .exact(let r) = value { return r }
        // Radian multiples of π: value/π·180 near a multiple of 15.
        guard let d = value.doubleValue, d.isFinite, abs(d) < 1e6 else { return nil }
        let deg = d / Double.pi * 180
        let snapped = (deg / 15).rounded() * 15
        if abs(deg - snapped) < 1e-9 * max(1, abs(deg)) {
            return Rational(Int(snapped))
        }
        return nil
    }

    /// Exact sine for multiples of 30° and 90°, nil otherwise.
    private static func exactSin(_ deg: Rational) -> Rational? {
        guard deg.isInteger, let d0 = deg.numerator.intValue else { return nil }
        let d = ((d0 % 360) + 360) % 360
        switch d {
        case 0, 180: return .zero
        case 30, 150: return Rational(1, 2)
        case 90: return .one
        case 210, 330: return Rational(-1, 2)
        case 270: return Rational(-1)
        default: return nil
        }
    }

    private static func trig(_ name: String, _ argExpr: Expr, _ v: Number, settings: MathSettings) throws -> Number {
        if case .complex(let c) = v {
            switch name {
            case "sin": return try Number.checked(Complex(sin(c.re) * cosh(c.im), cos(c.re) * sinh(c.im)))
            case "cos": return try Number.checked(Complex(cos(c.re) * cosh(c.im), -sin(c.re) * sinh(c.im)))
            default: throw MathError.unsupported("\(name) of a complex number")
            }
        }
        if let deg = exactDegrees(argExpr, v, settings: settings), let dInt = deg.numerator.intValue, deg.isInteger {
            let d = ((dInt % 360) + 360) % 360
            switch name {
            case "sin": if let s = exactSin(deg) { return .exact(s) }
            case "cos": if let c = exactSin(Rational(d + 90)) { return .exact(c) }
            case "tan":
                if d % 180 == 0 { return .zero }
                if d % 180 == 90 { throw MathError.domain("tan(\(d)°)") }
                if d % 180 == 45 { return Number(1) }
                if d % 180 == 135 { return Number(-1) }
            case "cot":
                if d % 180 == 0 { throw MathError.domain("cot(\(d)°)") }
                if d % 180 == 90 { return .zero }
            case "sec":
                if d % 180 == 90 { throw MathError.domain("sec(\(d)°)") }
                if let c = exactSin(Rational(d + 90)) { return .exact(Rational.one.dividing(c)!) }
            case "csc":
                if d % 180 == 0 { throw MathError.domain("csc(\(d)°)") }
                if let s = exactSin(deg) { return .exact(Rational.one.dividing(s)!) }
            default: break
            }
        }
        var x = try real(v, name)
        let explicitDegrees: Bool = { if case .degrees = argExpr { return true }; return false }()
        if settings.angleUnit == .degrees && !explicitDegrees { x = x * Double.pi / 180 }
        let r: Double
        switch name {
        case "sin": r = sin(x)
        case "cos": r = cos(x)
        case "tan": r = tan(x)
        case "sec": r = 1 / cos(x)
        case "csc": r = 1 / sin(x)
        case "cot": r = 1 / tan(x)
        default: throw MathError.undefinedFunction(name)
        }
        if abs(r) > 1e15 { throw MathError.domain("\(name) is undefined at this angle") }
        return try Number.checked(r)
    }

    private static func inverseTrig(_ name: String, _ v: Number, settings: MathSettings) throws -> Number {
        let x = try real(v, name)
        let r: Double
        switch name {
        case "asin", "arcsin":
            guard abs(x) <= 1 else { throw MathError.domain("arcsin needs -1 ≤ x ≤ 1") }
            r = asin(x)
        case "acos", "arccos":
            guard abs(x) <= 1 else { throw MathError.domain("arccos needs -1 ≤ x ≤ 1") }
            r = acos(x)
        default: r = atan(x)
        }
        if settings.angleUnit == .degrees {
            let deg = r * 180 / Double.pi
            let rounded = deg.rounded()
            if abs(deg - rounded) < 1e-9 { return Number(Int(rounded)) }
            return .real(deg)
        }
        if x == 0 && name != "acos" && name != "arccos" { return .zero }
        return .real(r)
    }

    static func log(_ x: Number, base: Number?) throws -> Number {
        if case .exact(let r) = x, let b = base?.rational, b.isInteger, let bi = b.numerator.intValue, bi > 1 {
            // Exact when x is an integer power of the base: log10(1000) = 3, log2(1/8) = -3.
            if r.signum > 0 {
                for k in -64...64 {
                    if let p = Rational(bi).power(k), p == r { return Number(k) }
                }
            }
        }
        if case .exact(let r) = x, r == .one { return .zero }
        if case .complex = x { throw MathError.unsupported("log of a complex number") }
        let v = try real(x, "log")
        if v == 0 { throw MathError.domain("log(0)") }
        let bv: Double? = try base.map { try real($0, "log") }
        if let b = bv, b <= 0 || b == 1 { throw MathError.domain("invalid log base") }
        if v < 0 {
            throw MathError.domain("log of a negative number")
        }
        let ln = Foundation.log(v)
        let r = bv.map { ln / Foundation.log($0) } ?? ln
        // Correct tiny binary errors: log10(1000) is 2.9999999999999996 in IEEE.
        let rounded = r.rounded()
        if abs(r - rounded) < 1e-13 * max(1, abs(r)), let b = bv, abs(Foundation.pow(b, rounded) - v) <= 1e-12 * v {
            return .real(rounded)
        }
        return .real(r)
    }

    // MARK: Dispatch

    static func call(_ name: String, _ args: [Expr], evaluator ev: Evaluator) throws -> Value {
        let s = ev.settings
        func one() throws -> Number {
            guard args.count == 1 else { throw MathError.wrongArgumentCount(name, expected: "1") }
            return try ev.evaluateNumber(args[0])
        }
        func two() throws -> (Number, Number) {
            guard args.count == 2 else { throw MathError.wrongArgumentCount(name, expected: "2") }
            return (try ev.evaluateNumber(args[0]), try ev.evaluateNumber(args[1]))
        }
        func numbers() throws -> [Number] {
            var out: [Number] = []
            for a in args {
                switch try ev.evaluate(a) {
                case .number(let n): out.append(n)
                case .list(let l): out.append(contentsOf: l)
                }
            }
            return out
        }

        if trigFunctions.contains(name) {
            guard args.count == 1 else { throw MathError.wrongArgumentCount(name, expected: "1") }
            let v = try ev.evaluateNumber(args[0])
            return .number(try trig(name, args[0], v, settings: s))
        }
        if inverseTrig.contains(name) { return .number(try inverseTrig(name, try one(), settings: s)) }
        if statsFunctions.contains(name) { return .number(try Statistics.call(name, try numbers())) }

        switch name {
        case "sinh": return .number(try Number.checked(sinh(try real(try one(), name))))
        case "cosh": return .number(try Number.checked(cosh(try real(try one(), name))))
        case "tanh": return .number(try Number.checked(tanh(try real(try one(), name))))
        case "ln":
            let x = try one()
            if case .variable("e") = args[0] { return .number(.one) }
            if case .power(.variable("e"), let k) = args[0] { return .number(try ev.evaluateNumber(k)) }
            if let d = x.doubleValue, d < 0, s.allowComplex {
                return .number(try Number.checked(Complex.log(x.complexValue)))
            }
            return .number(try log(x, base: nil))
        case "log":
            if args.count == 2 {
                let (x, b) = try two()
                return .number(try log(x, base: b))
            }
            return .number(try log(try one(), base: Number(10)))
        case "exp":
            let x = try one()
            if x.isZero { return .number(.one) }
            if case .complex(let c) = x { return .number(try Number.checked(Complex.exp(c))) }
            return .number(try Number.checked(Foundation.exp(try real(x, name))))
        case "sqrt":
            let x = try one()
            if case .exact(let r) = x {
                if let root = r.exactSquareRoot() { return .number(.exact(root)) }
                if r.isNegative {
                    guard s.allowComplex else { throw MathError.domain("square root of a negative number") }
                    if let root = (-r).exactSquareRoot() { return .number(.complex(Complex(0, root.doubleValue))) }
                    return .number(.complex(Complex(0, Foundation.sqrt(-r.doubleValue))))
                }
                return .number(.real(Foundation.sqrt(r.doubleValue)))
            }
            if case .complex(let c) = x { return .number(try Number.checked(Complex.sqrt(c))) }
            let d = try real(x, name)
            if d < 0 {
                guard s.allowComplex else { throw MathError.domain("square root of a negative number") }
                return .number(.complex(Complex(0, Foundation.sqrt(-d))))
            }
            return .number(.real(Foundation.sqrt(d)))
        case "cbrt":
            return .number(try Number.power(try one(), .exact(Rational(1, 3)), settings: s))
        case "root":
            let (x, n) = try two()
            guard let k = n.nearInt, k != 0 else { throw MathError.domain("root index must be a non-zero integer") }
            return .number(try Number.power(x, .exact(Rational(1, k)), settings: s))
        case "abs":
            switch try ev.evaluate(args.first ?? .number(.zero)) {
            case .number(let x):
                guard args.count == 1 else { throw MathError.wrongArgumentCount(name, expected: "1") }
                switch x {
                case .exact(let r): return .number(.exact(r.isNegative ? -r : r))
                case .real(let d): return .number(.real(Swift.abs(d)))
                case .complex(let c): return .number(.real(c.magnitude))
                }
            case .list(let l):
                return .number(try Vectors.norm(l))
            }
        case "floor", "ceil":
            let x = try one()
            if case .exact(let r) = x {
                let f = r.floor
                if name == "floor" || r.isInteger { return .number(.exact(Rational(f))) }
                return .number(.exact(Rational(f + .one)))
            }
            let d = try real(x, name)
            return .number(.real(name == "floor" ? d.rounded(.down) : d.rounded(.up)))
        case "round":
            if args.count == 2 {
                let (x, p) = try two()
                guard let places = p.nearInt, (0...15).contains(places) else { throw MathError.domain("round places must be 0 to 15") }
                let f = Foundation.pow(10.0, Double(places))
                let d = try real(x, name)
                return .number(.real((d * f).rounded(.toNearestOrAwayFromZero) / f))
            }
            let x = try one()
            if case .exact(let r) = x {
                let shifted = r.adding(Rational(r.isNegative ? -1 : 1, 2))!
                let t = shifted.numerator / shifted.denominator
                return .number(.exact(Rational(t)))
            }
            return .number(.real(try real(x, name).rounded(.toNearestOrAwayFromZero)))
        case "sign":
            let x = try one()
            if case .exact(let r) = x { return .number(Number(r.signum)) }
            let d = try real(x, name)
            return .number(Number(d > 0 ? 1 : (d < 0 ? -1 : 0)))
        case "min", "max":
            let xs = try numbers()
            guard !xs.isEmpty else { throw MathError.wrongArgumentCount(name, expected: "at least 1") }
            var best = xs[0]
            for x in xs.dropFirst() {
                guard let c = Number.compare(x, best) else { throw MathError.domain("cannot compare complex numbers") }
                if (name == "min" && c < 0) || (name == "max" && c > 0) { best = x }
            }
            return .number(best)
        case "gcd", "lcm":
            let xs = try numbers()
            guard xs.count >= 2 else { throw MathError.wrongArgumentCount(name, expected: "2 or more") }
            var ints: [BigInt] = []
            for x in xs {
                guard case .exact(let r) = x, r.isInteger else { throw MathError.domain("\(name) needs integers") }
                ints.append(r.numerator)
            }
            var acc = ints[0].magnitude
            for v in ints.dropFirst() {
                if name == "gcd" { acc = BigInt.gcd(acc, v) } else {
                    let g = BigInt.gcd(acc, v)
                    acc = g.isZero ? .zero : (acc * v.magnitude) / g
                }
            }
            return .number(.exact(Rational(acc)))
        case "mod":
            let (a, b) = try two()
            if case .exact(let x) = a, case .exact(let y) = b {
                guard !y.isZero else { throw MathError.divisionByZero }
                let q = x.dividing(y)!.floor
                return .number(.exact(x.subtracting(y.multiplying(Rational(q))!)!))
            }
            let x = try real(a, name), y = try real(b, name)
            guard y != 0 else { throw MathError.divisionByZero }
            return .number(.real(x - y * (x / y).rounded(.down)))
        case "nCr", "nPr":
            let (a, b) = try two()
            guard let n = a.exactInt, let k = b.exactInt, n >= 0, k >= 0 else {
                throw MathError.domain("\(name) needs non-negative integers")
            }
            guard n <= 10_000 else { throw MathError.overflow }
            if k > n { return .number(.zero) }
            var r = BigInt.one
            let kk = name == "nCr" ? min(k, n - k) : k
            if kk > 0 { for j in 0..<kk { r = r * BigInt(n - j) } }
            if name == "nCr", kk > 1 {
                var f = BigInt.one
                for j in 2...kk { f = f * BigInt(j) }
                r = r / f
            }
            if r.bitWidth > Rational.maxBits { throw MathError.overflow }
            return .number(.exact(Rational(r)))
        case "deg":
            return .number(try Number.multiply(try one(), .real(180 / Double.pi)))
        case "rad":
            return .number(try degreesToRadians(try one()))
        case "atan2":
            let (y, x) = try two()
            let r = Foundation.atan2(try real(y, name), try real(x, name))
            return .number(.real(s.angleUnit == .degrees ? r * 180 / Double.pi : r))
        case "dot", "cross", "norm":
            let vs = try args.map { arg -> [Number] in
                switch try ev.evaluate(arg) {
                case .list(let l): return l
                case .number(let n): return [n]
                }
            }
            switch name {
            case "dot":
                guard vs.count == 2 else { throw MathError.wrongArgumentCount(name, expected: "2") }
                return .number(try Vectors.dot(vs[0], vs[1]))
            case "cross":
                guard vs.count == 2 else { throw MathError.wrongArgumentCount(name, expected: "2") }
                return .list(try Vectors.cross(vs[0], vs[1]))
            default:
                guard vs.count == 1 else { throw MathError.wrongArgumentCount(name, expected: "1") }
                return .number(try Vectors.norm(vs[0]))
            }
        case "derivative", "integral":
            return .number(try Calculus.call(name, args, evaluator: ev))
        default:
            throw MathError.undefinedFunction(name)
        }
    }
}

enum Vectors {
    static func dot(_ a: [Number], _ b: [Number]) throws -> Number {
        guard a.count == b.count else { throw MathError.domain("vectors have different lengths") }
        var acc = Number.zero
        for (x, y) in zip(a, b) { acc = try Number.add(acc, try Number.multiply(x, y)) }
        return acc
    }
    static func cross(_ a: [Number], _ b: [Number]) throws -> [Number] {
        guard a.count == 3, b.count == 3 else { throw MathError.domain("cross product needs 3D vectors") }
        func m(_ x: Number, _ y: Number) throws -> Number { try Number.multiply(x, y) }
        return [
            try Number.subtract(try m(a[1], b[2]), try m(a[2], b[1])),
            try Number.subtract(try m(a[2], b[0]), try m(a[0], b[2])),
            try Number.subtract(try m(a[0], b[1]), try m(a[1], b[0])),
        ]
    }
    static func norm(_ a: [Number]) throws -> Number {
        let sq = try dot(a, a)
        if case .exact(let r) = sq, let root = r.exactSquareRoot() { return .exact(root) }
        guard let d = sq.doubleValue else { throw MathError.unsupported("norm of complex vector") }
        return .real(sqrt(d))
    }
}
