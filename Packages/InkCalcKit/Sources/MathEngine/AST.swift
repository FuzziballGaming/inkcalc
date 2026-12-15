import Foundation

/// Abstract syntax tree for a mathematical expression.
public indirect enum Expr: Hashable, Sendable {
    case number(Rational)
    case variable(String)
    case negate(Expr)
    case add(Expr, Expr)
    case subtract(Expr, Expr)
    case multiply(Expr, Expr)
    case divide(Expr, Expr)
    case power(Expr, Expr)
    case factorial(Expr)
    case percent(Expr)
    case degrees(Expr)
    case call(String, [Expr])
    /// List literal [a, b, c] used for vectors and statistics.
    case list([Expr])

    /// Names of free variables referenced by the expression.
    public var variables: Set<String> {
        var s = Set<String>()
        collectVariables(into: &s)
        return s
    }

    func collectVariables(into s: inout Set<String>) {
        switch self {
        case .number: break
        case .variable(let n): s.insert(n)
        case .negate(let a), .factorial(let a), .percent(let a), .degrees(let a): a.collectVariables(into: &s)
        case .add(let a, let b), .subtract(let a, let b), .multiply(let a, let b),
             .divide(let a, let b), .power(let a, let b):
            a.collectVariables(into: &s); b.collectVariables(into: &s)
        case .call(_, let args), .list(let args):
            for a in args { a.collectVariables(into: &s) }
        }
    }

    /// Names of functions called by the expression (built-in or user-defined).
    public var calledFunctions: Set<String> {
        var s = Set<String>()
        func walk(_ e: Expr) {
            switch e {
            case .number, .variable: break
            case .negate(let a), .factorial(let a), .percent(let a), .degrees(let a): walk(a)
            case .add(let a, let b), .subtract(let a, let b), .multiply(let a, let b),
                 .divide(let a, let b), .power(let a, let b): walk(a); walk(b)
            case .call(let n, let args): s.insert(n); args.forEach(walk)
            case .list(let args): args.forEach(walk)
            }
        }
        walk(self)
        return s
    }

    /// Number of nodes, used to bound work.
    public var nodeCount: Int {
        switch self {
        case .number, .variable: return 1
        case .negate(let a), .factorial(let a), .percent(let a), .degrees(let a): return 1 + a.nodeCount
        case .add(let a, let b), .subtract(let a, let b), .multiply(let a, let b),
             .divide(let a, let b), .power(let a, let b): return 1 + a.nodeCount + b.nodeCount
        case .call(_, let args), .list(let args): return 1 + args.reduce(0) { $0 + $1.nodeCount }
        }
    }

    /// Substitutes variables with expressions.
    public func substituting(_ map: [String: Expr]) -> Expr {
        switch self {
        case .number: return self
        case .variable(let n): return map[n] ?? self
        case .negate(let a): return .negate(a.substituting(map))
        case .factorial(let a): return .factorial(a.substituting(map))
        case .percent(let a): return .percent(a.substituting(map))
        case .degrees(let a): return .degrees(a.substituting(map))
        case .add(let a, let b): return .add(a.substituting(map), b.substituting(map))
        case .subtract(let a, let b): return .subtract(a.substituting(map), b.substituting(map))
        case .multiply(let a, let b): return .multiply(a.substituting(map), b.substituting(map))
        case .divide(let a, let b): return .divide(a.substituting(map), b.substituting(map))
        case .power(let a, let b): return .power(a.substituting(map), b.substituting(map))
        case .call(let n, let args): return .call(n, args.map { $0.substituting(map) })
        case .list(let args): return .list(args.map { $0.substituting(map) })
        }
    }
}

/// One line of math: what the user wrote around (or without) an equals sign.
public enum Statement: Hashable, Sendable {
    /// `expr` or `expr =` : evaluate and show the result.
    case evaluate(Expr)
    /// `name = expr` : define a variable.
    case assignment(name: String, value: Expr)
    /// `f(x, y) = expr` : define a function.
    case functionDefinition(name: String, parameters: [String], body: Expr)
    /// `lhs = rhs` where both sides are expressions: an equation to solve on request.
    case equation(Expr, Expr)
    /// Several equations separated by `;` or `,` (a system to solve).
    case system([Statement])

    /// Names this statement defines, if any.
    public var definedName: String? {
        switch self {
        case .assignment(let n, _): return n
        case .functionDefinition(let n, _, _): return n
        default: return nil
        }
    }
}

// MARK: - Canonical text

extension Expr: CustomStringConvertible {
    /// Unambiguous linear form, used for display in the correction UI
    /// and for round-trip tests. Parenthesizes only where needed.
    public var description: String { render(parentPrecedence: 0) }

    private var precedence: Int {
        switch self {
        case .add, .subtract: return 10
        case .multiply, .divide: return 20
        case .negate: return 25
        case .power: return 30
        case .factorial, .percent, .degrees: return 40
        default: return 50
        }
    }

    private func render(parentPrecedence: Int, rightSide: Bool = false) -> String {
        let p = precedence
        let s: String
        switch self {
        case .number(let r):
            s = r.isInteger ? r.description : "(\(r.numerator)/\(r.denominator))"
        case .variable(let n): s = n == "pi" ? "π" : n
        case .negate(let a): s = "-" + a.render(parentPrecedence: p + 1)
        case .add(let a, let b): s = a.render(parentPrecedence: p) + " + " + b.render(parentPrecedence: p + 1)
        case .subtract(let a, let b): s = a.render(parentPrecedence: p) + " - " + b.render(parentPrecedence: p + 1)
        case .multiply(let a, let b): s = a.render(parentPrecedence: p) + "·" + b.render(parentPrecedence: p + 1)
        case .divide(let a, let b): s = a.render(parentPrecedence: p) + "/" + b.render(parentPrecedence: p + 1)
        case .power(let a, let b): s = a.render(parentPrecedence: p + 1) + "^" + b.render(parentPrecedence: p)
        case .factorial(let a): s = a.render(parentPrecedence: p) + "!"
        case .percent(let a): s = a.render(parentPrecedence: p) + "%"
        case .degrees(let a): s = a.render(parentPrecedence: p) + "°"
        case .call(let n, let args): s = n + "(" + args.map { $0.render(parentPrecedence: 0) }.joined(separator: ", ") + ")"
        case .list(let args): s = "[" + args.map { $0.render(parentPrecedence: 0) }.joined(separator: ", ") + "]"
        }
        return p < parentPrecedence ? "(\(s))" : s
    }
}

extension Statement: CustomStringConvertible {
    public var description: String {
        switch self {
        case .evaluate(let e): return "\(e) ="
        case .assignment(let n, let v): return "\(n) = \(v)"
        case .functionDefinition(let n, let p, let b): return "\(n)(\(p.joined(separator: ", "))) = \(b)"
        case .equation(let l, let r): return "\(l) = \(r)"
        case .system(let s): return s.map(\.description).joined(separator: "; ")
        }
    }
}
