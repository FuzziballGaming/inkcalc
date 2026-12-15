import Foundation

/// A polynomial in one variable with Number coefficients (index = power).
public struct Polynomial: Hashable, Sendable {
    public var coefficients: [Number]
    public static let maxDegree = 60

    public init(_ c: [Number]) {
        coefficients = c
        trim()
    }

    public var degree: Int { coefficients.count - 1 }

    mutating func trim() {
        while coefficients.count > 1, coefficients.last!.isZero { coefficients.removeLast() }
        if coefficients.isEmpty { coefficients = [.zero] }
    }

    static func constant(_ n: Number) -> Polynomial { Polynomial([n]) }

    static func + (a: Polynomial, b: Polynomial) throws -> Polynomial {
        var c = [Number](repeating: .zero, count: max(a.coefficients.count, b.coefficients.count))
        for (i, x) in a.coefficients.enumerated() { c[i] = try Number.add(c[i], x) }
        for (i, x) in b.coefficients.enumerated() { c[i] = try Number.add(c[i], x) }
        return Polynomial(c)
    }

    static func * (a: Polynomial, b: Polynomial) throws -> Polynomial {
        guard a.degree + b.degree <= maxDegree else { throw MathError.tooComplex }
        var c = [Number](repeating: .zero, count: a.coefficients.count + b.coefficients.count - 1)
        for (i, x) in a.coefficients.enumerated() where !x.isZero {
            for (j, y) in b.coefficients.enumerated() where !y.isZero {
                c[i + j] = try Number.add(c[i + j], try Number.multiply(x, y))
            }
        }
        return Polynomial(c)
    }

    func scaled(_ k: Number) throws -> Polynomial { Polynomial(try coefficients.map { try Number.multiply($0, k) }) }

    public func evaluate(_ x: Double) -> Double {
        var r = 0.0
        for c in coefficients.reversed() { r = r * x + (c.doubleValue ?? .nan) }
        return r
    }

    var isExact: Bool { coefficients.allSatisfy(\.isExact) }
}

/// One solution of an equation.
public struct Root: Hashable, Sendable {
    /// Numeric value (exact when known exactly).
    public var value: Number
    /// Exact symbolic form when it is not rational, e.g. "(5 + √13)/2".
    public var exactText: String?
}

public enum SolveOutcome: Hashable, Sendable {
    case roots(variable: String, [Root])
    case noSolution(variable: String, reason: String)
    case allValues(variable: String)
    /// Equation without unknowns: reports whether it holds.
    case check(Bool)
    case system([(String, Root)])

    public static func == (a: SolveOutcome, b: SolveOutcome) -> Bool { a.description == b.description }
    public func hash(into h: inout Hasher) { h.combine(description) }
}

extension SolveOutcome: CustomStringConvertible {
    public var description: String {
        func show(_ r: Root) -> String { r.exactText ?? ResultFormatter.format(r.value).text }
        switch self {
        case .roots(let v, let rs): return "\(v) = " + rs.map(show).joined(separator: ", ")
        case .noSolution(let v, let reason): return "no solution for \(v) (\(reason))"
        case .allValues(let v): return "true for every \(v)"
        case .check(let b): return b ? "true" : "false"
        case .system(let pairs): return pairs.map { "\($0.0) = \(show($0.1))" }.joined(separator: ", ")
        }
    }
}

/// Equation solving: exact for linear, quadratic and polynomials with
/// rational roots; numeric (bracketing + bisection) otherwise.
public final class Solver {
    let evaluator: Evaluator
    let environment: EvaluationEnvironment
    let settings: MathSettings

    public init(settings: MathSettings = .default, environment: EvaluationEnvironment = DictionaryEnvironment()) {
        self.settings = settings
        self.environment = environment
        self.evaluator = Evaluator(settings: settings, environment: environment)
    }

    /// Variables in the expressions that have no value in the environment.
    public func unknowns(in exprs: [Expr]) -> [String] {
        var s = Set<String>()
        for e in exprs { s.formUnion(e.variables) }
        return s.filter { name in
            if (try? environment.value(of: name)) ?? nil != nil { return false }
            if Builtins.constant(name, settings: settings) != nil { return false }
            return true
        }.sorted()
    }

    public func solve(_ lhs: Expr, _ rhs: Expr, for variable: String? = nil) throws -> SolveOutcome {
        let unknown: String
        if let v = variable {
            unknown = v
        } else {
            let us = unknowns(in: [lhs, rhs])
            if us.isEmpty {
                let l = try evaluator.evaluateNumber(lhs), r = try evaluator.evaluateNumber(rhs)
                let diff = try Number.subtract(l, r)
                if diff.isExact { return .check(diff.isZero) }
                let scale = max(1, abs(l.doubleValue ?? 0), abs(r.doubleValue ?? 0))
                return .check(abs(diff.doubleValue ?? 1) <= 1e-10 * scale)
            }
            guard us.count == 1 else {
                throw MathError.notSolvable("more than one unknown (\(us.joined(separator: ", "))); write a system or choose a variable")
            }
            unknown = us[0]
        }
        if let p = try? polynomial(.subtract(lhs, rhs), in: unknown) {
            return try solvePolynomial(p, variable: unknown)
        }
        return try solveNumerically(.subtract(lhs, rhs), variable: unknown)
    }

    // MARK: Polynomial extraction

    public func polynomial(_ e: Expr, in v: String) throws -> Polynomial {
        if !e.variables.contains(v) { return .constant(try evaluator.evaluateNumber(e)) }
        switch e {
        case .variable(let n) where n == v:
            return Polynomial([.zero, .one])
        case .negate(let a):
            return try polynomial(a, in: v).scaled(Number(-1))
        case .add(let a, let b):
            return try polynomial(a, in: v) + polynomial(b, in: v)
        case .subtract(let a, let b):
            return try polynomial(a, in: v) + polynomial(b, in: v).scaled(Number(-1))
        case .multiply(let a, let b):
            return try polynomial(a, in: v) * polynomial(b, in: v)
        case .divide(let a, let b):
            let d = try polynomial(b, in: v)
            guard d.degree == 0 else { throw MathError.notSolvable("not a polynomial") }
            return try polynomial(a, in: v).scaled(try Number.divide(.one, d.coefficients[0]))
        case .power(let a, let b):
            guard !b.variables.contains(v), let k = try evaluator.evaluateNumber(b).exactInt,
                  k >= 0, k <= Polynomial.maxDegree else {
                throw MathError.notSolvable("not a polynomial")
            }
            let base = try polynomial(a, in: v)
            var r = Polynomial([.one])
            for _ in 0..<k { r = try r * base }
            return r
        default:
            throw MathError.notSolvable("not a polynomial")
        }
    }

    // MARK: Polynomial roots

    func solvePolynomial(_ p: Polynomial, variable v: String) throws -> SolveOutcome {
        switch p.degree {
        case 0:
            return p.coefficients[0].isZero ? .allValues(variable: v) : .noSolution(variable: v, reason: "the sides are never equal")
        case 1:
            let x = try Number.divide(Number.negate(p.coefficients[0]), p.coefficients[1])
            return .roots(variable: v, [Root(value: x, exactText: nil)])
        case 2:
            return try quadratic(p, variable: v)
        default:
            var roots: [Root] = []
            var rest = p
            if p.isExact {
                let (found, remaining) = try rationalRoots(p)
                roots = found.map { Root(value: .exact($0), exactText: nil) }
                rest = remaining
            }
            if rest.degree == 2 {
                if case .roots(_, let rs) = try quadratic(rest, variable: v) { roots += rs }
            } else if rest.degree == 1 {
                roots.append(Root(value: try Number.divide(Number.negate(rest.coefficients[0]), rest.coefficients[1]), exactText: nil))
            } else if rest.degree > 2 {
                let numeric = numericRoots { rest.evaluate($0) }
                roots += numeric.map { Root(value: .real($0), exactText: nil) }
            }
            roots = dedupe(roots)
            if roots.isEmpty { return .noSolution(variable: v, reason: "no real roots") }
            return .roots(variable: v, roots)
        }
    }

    private func dedupe(_ roots: [Root]) -> [Root] {
        let sorted = roots.sorted { ($0.value.doubleValue ?? 0) < ($1.value.doubleValue ?? 0) }
        var out: [Root] = []
        for r in sorted {
            if let last = out.last, let a = last.value.doubleValue, let b = r.value.doubleValue,
               abs(a - b) <= 1e-9 * max(1, abs(a)) { continue }
            out.append(r)
        }
        return out
    }

    func quadratic(_ p: Polynomial, variable v: String) throws -> SolveOutcome {
        let c = p.coefficients[0], b = p.coefficients[1], a = p.coefficients[2]
        let disc = try Number.subtract(try Number.multiply(b, b), try Number.multiply(Number(4), try Number.multiply(a, c)))
        let twoA = try Number.multiply(Number(2), a)
        if case .exact(let d) = disc, case .exact(let ra) = a, case .exact(let rb) = b {
            if d.isZero {
                return .roots(variable: v, [Root(value: try Number.divide(Number.negate(b), twoA), exactText: nil)])
            }
            if d.isNegative {
                if settings.allowComplex {
                    let re = -rb.doubleValue / (2 * ra.doubleValue)
                    let im = sqrt(-d.doubleValue) / abs(2 * ra.doubleValue)
                    return .roots(variable: v, [Root(value: .complex(Complex(re, -im)), exactText: nil),
                                                Root(value: .complex(Complex(re, im)), exactText: nil)])
                }
                return .noSolution(variable: v, reason: "no real roots, discriminant is negative")
            }
            if let s = d.exactSquareRoot() {
                let r1 = try Number.divide(.exact((-rb).subtracting(s)!), twoA)
                let r2 = try Number.divide(.exact((-rb).adding(s)!), twoA)
                return .roots(variable: v, dedupe([Root(value: r1, exactText: nil), Root(value: r2, exactText: nil)]))
            }
            // Irrational: A ± B√m with m square-free.
            let (k, m, q) = simplifySqrt(d)        // √d = (k/q)√m
            let A = (-rb).dividing(ra.multiplying(Rational(2))!)!
            let B = Rational(k, q).dividing(ra.multiplying(Rational(2))!)!
            let absB = B.isNegative ? -B : B
            let text = surdText(A, absB, m)
            let sq = sqrt(Double(m.description) ?? .nan)
            let r1 = A.doubleValue - absB.doubleValue * sq, r2 = A.doubleValue + absB.doubleValue * sq
            return .roots(variable: v, [Root(value: .real(r1), exactText: text.minus),
                                        Root(value: .real(r2), exactText: text.plus)])
        }
        guard let dd = disc.doubleValue, let ad = a.doubleValue, let bd = b.doubleValue else {
            throw MathError.unsupported("complex coefficients")
        }
        if dd < 0 { return .noSolution(variable: v, reason: "no real roots, discriminant is negative") }
        // Numerically stable form.
        let qv = -0.5 * (bd + (bd >= 0 ? 1 : -1) * sqrt(dd))
        var roots = [Root(value: .real(qv / ad), exactText: nil)]
        if qv != 0, let cd = c.doubleValue { roots.append(Root(value: .real(cd / qv), exactText: nil)) }
        return .roots(variable: v, dedupe(roots))
    }

    /// √(p/q) = (k/q)·√m with m square-free (trial division on p·q).
    private func simplifySqrt(_ r: Rational) -> (BigInt, BigInt, BigInt) {
        var n = r.numerator * r.denominator
        var k = BigInt.one
        var f = 2
        while f <= 10_000 {
            let ff = BigInt(f * f)
            if ff > n { break }
            while (n % ff).isZero { n = n / ff; k = k * BigInt(f) }
            f += 1
        }
        return (k, n, r.denominator)
    }

    private func surdText(_ A: Rational, _ B: Rational, _ m: BigInt) -> (plus: String, minus: String) {
        let L = (A.denominator * B.denominator) / BigInt.gcd(A.denominator, B.denominator)
        let a = A.multiplying(Rational(L))!.numerator
        let b = B.multiplying(Rational(L))!.numerator
        let root = (b == .one ? "" : b.description) + "√" + m.description
        func build(_ sign: String) -> String {
            let inner = a.isZero ? (sign == "-" ? "-" : "") + root : "\(a) \(sign) \(root)"
            return L == .one ? inner : "(\(inner))/\(L)"
        }
        return (build("+"), build("-"))
    }

    /// Rational root theorem; returns the rational roots and the deflated remainder.
    private func rationalRoots(_ p: Polynomial) throws -> ([Rational], Polynomial) {
        // Scale to integer coefficients.
        var lcm = BigInt.one
        for c in p.coefficients {
            let d = c.rational!.denominator
            lcm = lcm * d / BigInt.gcd(lcm, d)
        }
        var ints = p.coefficients.map { $0.rational!.multiplying(Rational(lcm))!.numerator }
        var roots: [Rational] = []
        // Zero roots.
        while ints.count > 1, ints[0].isZero { roots.append(.zero); ints.removeFirst() }
        guard ints.count > 1, let a0 = ints.first?.magnitude.intValue, let an = ints.last?.magnitude.intValue,
              a0 <= 1_000_000, an <= 1_000_000 else {
            return (roots, Polynomial(ints.map { .exact(Rational($0)) }))
        }
        func divisors(_ n: Int) -> [Int] {
            var d: [Int] = []
            var i = 1
            while i * i <= n {
                if n % i == 0 { d.append(i); if i != n / i { d.append(n / i) } }
                i += 1
            }
            return d
        }
        var changed = true
        while changed && ints.count > 3 {
            changed = false
            guard let c0 = ints.first?.magnitude.intValue, let cn = ints.last?.magnitude.intValue else { break }
            search: for pp in divisors(c0) {
                for qq in divisors(cn) {
                    for sign in [1, -1] {
                        let cand = Rational(sign * pp, qq)
                        if evalExact(ints, cand).isZero {
                            roots.append(cand)
                            ints = deflate(ints, cand)
                            changed = true
                            break search
                        }
                    }
                }
            }
        }
        return (roots, Polynomial(ints.map { .exact(Rational($0)) }))
    }

    private func evalExact(_ c: [BigInt], _ x: Rational) -> Rational {
        var r = Rational.zero
        for k in c.reversed() { r = r.multiplying(x)!.adding(Rational(k))! }
        return r
    }

    /// Synthetic division by (q·x - p); keeps integer coefficients.
    private func deflate(_ c: [BigInt], _ root: Rational) -> [BigInt] {
        let rs = c.map { Rational($0) }
        var out = [Rational](repeating: .zero, count: rs.count - 1)
        var carry = Rational.zero
        for i in stride(from: rs.count - 1, through: 1, by: -1) {
            carry = rs[i].adding(carry.multiplying(root)!)!
            out[i - 1] = carry
        }
        var lcm = BigInt.one
        for r in out { lcm = lcm * r.denominator / BigInt.gcd(lcm, r.denominator) }
        return out.map { $0.multiplying(Rational(lcm))!.numerator }
    }

    // MARK: Numeric

    func solveNumerically(_ f: Expr, variable v: String) throws -> SolveOutcome {
        let ev = evaluator
        var firstError: Error?
        let g: (Double) -> Double = { x in
            ev.resetBudget()
            do {
                guard let d = try ev.evaluate(f, binding: [v: .number(.real(x))]).number?.doubleValue else { return .nan }
                return d
            } catch {
                if firstError == nil { firstError = error }
                return .nan
            }
        }
        let roots = numericRoots(g)
        if roots.isEmpty {
            if let e = firstError as? MathError, case .undefinedVariable = e { throw e }
            return .noSolution(variable: v, reason: "no real root found between -10000 and 10000")
        }
        return .roots(variable: v, roots.map { Root(value: .real($0), exactText: nil) })
    }

    /// Finds real roots in [-1e4, 1e4] by sampling on a grid that is dense near
    /// zero, bracketing sign changes, and bisecting. Discontinuities (poles)
    /// are rejected by checking |f| at the bracketed point.
    func numericRoots(_ f: (Double) -> Double) -> [Double] {
        var xs: [Double] = []
        let n = 4000
        for i in 0...n {
            let t = Double(i) / Double(n) * 2 - 1           // -1...1
            xs.append(sinh(t * 9.9) / sinh(9.9) * 1e4)      // dense near 0
        }
        var roots: [Double] = []
        var prevX = xs[0], prevY = f(xs[0])
        for x in xs.dropFirst() {
            let y = f(x)
            defer { prevX = x; prevY = y }
            guard y.isFinite, prevY.isFinite else { continue }
            if y == 0 { roots.append(x); continue }
            if prevY == 0 { continue }
            if (prevY < 0) != (y < 0) {
                var lo = prevX, hi = x, flo = prevY
                for _ in 0..<200 {
                    let mid = (lo + hi) / 2
                    let fm = f(mid)
                    if !fm.isFinite { break }
                    if (fm < 0) == (flo < 0) { lo = mid; flo = fm } else { hi = mid }
                    if hi - lo <= 1e-15 * max(1, abs(mid)) { break }
                }
                let r = (lo + hi) / 2
                let fr = f(r)
                // Reject sign changes across poles such as 1/x at 0.
                if fr.isFinite && abs(fr) < 1e-6 * max(1, abs(prevY), abs(y)) {
                    roots.append(abs(r - r.rounded()) < 1e-12 ? r.rounded() : r)
                }
            }
        }
        var out: [Double] = []
        for r in roots.sorted() where out.last.map({ abs($0 - r) > 1e-9 * max(1, abs(r)) }) ?? true {
            out.append(r)
        }
        return out
    }

    // MARK: Linear systems

    /// Solves a system of linear equations exactly where possible.
    public func solveLinearSystem(_ equations: [(Expr, Expr)]) throws -> SolveOutcome {
        let vars = unknowns(in: equations.flatMap { [$0.0, $0.1] })
        guard !vars.isEmpty else { throw MathError.notSolvable("no unknowns") }
        guard vars.count <= 12 else { throw MathError.tooComplex }
        var rows: [[Number]] = []
        for (l, r) in equations {
            let diff = Expr.subtract(l, r)
            var row: [Number] = []
            // Constant term: diff with all unknowns = 0.
            let zeros = Dictionary(uniqueKeysWithValues: vars.map { ($0, Value.number(.zero)) })
            let c0 = try evaluator.evaluate(diff, binding: zeros).number ?? .zero
            for v in vars {
                // Coefficient = diff(v=1, others 0) - c0; verify linearity with v=2.
                var b1 = zeros; b1[v] = .number(.one)
                var b2 = zeros; b2[v] = .number(Number(2))
                let f1 = try evaluator.evaluate(diff, binding: b1).number!
                let f2 = try evaluator.evaluate(diff, binding: b2).number!
                let a = try Number.subtract(f1, c0)
                let a2 = try Number.subtract(f2, c0)
                let expect = try Number.multiply(a, Number(2))
                let residual = try Number.subtract(a2, expect)
                let residualSize = abs(residual.doubleValue ?? 1)
                guard residual.isZero || residualSize < 1e-9 else {
                    throw MathError.notSolvable("the system is not linear in \(v)")
                }
                row.append(a)
            }
            row.append(Number.negate(c0))
            rows.append(row)
        }
        // Gaussian elimination with partial pivoting.
        let n = vars.count
        var r = 0
        var pivotCols: [Int] = []
        for col in 0..<n where r < rows.count {
            var best = -1
            var bestMag = 0.0
            for i in r..<rows.count {
                let m = abs(rows[i][col].doubleValue ?? 0)
                if !rows[i][col].isZero && (best < 0 || (!rows[i][col].isExact && m > bestMag)) { best = i; bestMag = m }
            }
            guard best >= 0 else { continue }
            rows.swapAt(r, best)
            let p = rows[r][col]
            rows[r] = try rows[r].map { try Number.divide($0, p) }
            for i in 0..<rows.count where i != r && !rows[i][col].isZero {
                let factor = rows[i][col]
                for j in 0...n {
                    rows[i][j] = try Number.subtract(rows[i][j], try Number.multiply(factor, rows[r][j]))
                    if case .real(let d) = rows[i][j], abs(d) < 1e-12 { rows[i][j] = .zero }
                }
            }
            pivotCols.append(col)
            r += 1
        }
        for i in r..<rows.count where !rows[i][n].isZero {
            return .noSolution(variable: vars.joined(separator: ", "), reason: "the equations contradict each other")
        }
        guard pivotCols.count == n else {
            return .noSolution(variable: vars.joined(separator: ", "), reason: "infinitely many solutions")
        }
        return .system(vars.enumerated().map { (i, v) in (v, Root(value: rows[i][n], exactText: nil)) })
    }
}
