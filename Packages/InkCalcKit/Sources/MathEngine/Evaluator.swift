import Foundation

/// A runtime value: a scalar or a list (vector / data set).
public enum Value: Hashable, Sendable, CustomStringConvertible {
    case number(Number)
    case list([Number])

    public var number: Number? { if case .number(let n) = self { return n }; return nil }

    public var description: String {
        switch self {
        case .number(let n): return n.description
        case .list(let l): return "[" + l.map(\.description).joined(separator: ", ") + "]"
        }
    }
}

/// A user-defined function such as f(x) = 2x + 3.
public struct UserFunction: Hashable, Sendable {
    public var parameters: [String]
    public var body: Expr
    public init(parameters: [String], body: Expr) {
        self.parameters = parameters
        self.body = body
    }
}

/// Where the evaluator looks up names that are not local parameters.
public protocol EvaluationEnvironment {
    /// The value of a variable, nil if not defined. May throw (e.g. a circular reference).
    func value(of name: String) throws -> Value?
    func function(named name: String) -> UserFunction?
}

/// An environment backed by dictionaries; handy for tests and typed input.
public struct DictionaryEnvironment: EvaluationEnvironment {
    public var values: [String: Value]
    public var functions: [String: UserFunction]
    public init(values: [String: Value] = [:], functions: [String: UserFunction] = [:]) {
        self.values = values
        self.functions = functions
    }
    public func value(of name: String) throws -> Value? { values[name] }
    public func function(named name: String) -> UserFunction? { functions[name] }
}

/// Tree-walking evaluator. Deterministic, bounded and side-effect free:
/// user input is never executed as code.
public final class Evaluator {
    public static let maxSteps = 250_000
    public static let maxCallDepth = 64

    public let settings: MathSettings
    private let env: EvaluationEnvironment
    private var locals: [[String: Value]] = []
    private var steps = 0
    private var callDepth = 0

    public init(settings: MathSettings = .default, environment: EvaluationEnvironment = DictionaryEnvironment()) {
        self.settings = settings
        self.env = environment
    }

    /// Evaluates to a scalar; lists are rejected.
    public func evaluateNumber(_ e: Expr) throws -> Number {
        guard case .number(let n) = try evaluate(e) else {
            throw MathError.unsupported("a list where a number was expected")
        }
        return n
    }

    public func evaluate(_ e: Expr) throws -> Value {
        steps += 1
        if steps > Evaluator.maxSteps { throw MathError.tooComplex }
        switch e {
        case .number(let r):
            return .number(.exact(r))
        case .variable(let name):
            return try lookup(name)
        case .negate(let a):
            return try map(try evaluate(a)) { Number.negate($0) }
        case .add(let a, let b):
            return try binary(a, b, Number.add)
        case .subtract(let a, let b):
            return try binary(a, b, Number.subtract)
        case .multiply(let a, let b):
            return try binary(a, b, Number.multiply)
        case .divide(let a, let b):
            return try binary(a, b, Number.divide)
        case .power(let a, let b):
            let s = settings
            return try binary(a, b) { try Number.power($0, $1, settings: s) }
        case .factorial(let a):
            return .number(try Builtins.factorial(try evaluateNumber(a)))
        case .percent(let a):
            return try map(try evaluate(a)) { try Number.divide($0, Number(100)) }
        case .degrees(let a):
            let v = try evaluateNumber(a)
            if settings.angleUnit == .degrees { return .number(v) }
            return .number(try Builtins.degreesToRadians(v))
        case .call(let name, let args):
            return try call(name, args)
        case .list(let items):
            return .list(try items.map { try evaluateNumber($0) })
        }
    }

    private func map(_ v: Value, _ f: (Number) throws -> Number) throws -> Value {
        switch v {
        case .number(let n): return .number(try f(n))
        case .list(let l): return .list(try l.map(f))
        }
    }

    private func binary(_ a: Expr, _ b: Expr, _ f: (Number, Number) throws -> Number) throws -> Value {
        let x = try evaluate(a), y = try evaluate(b)
        switch (x, y) {
        case (.number(let p), .number(let q)): return .number(try f(p, q))
        case (.list(let l), .number(let q)): return .list(try l.map { try f($0, q) })
        case (.number(let p), .list(let l)): return .list(try l.map { try f(p, $0) })
        case (.list(let l), .list(let m)):
            guard l.count == m.count else { throw MathError.domain("lists have different lengths") }
            return .list(try zip(l, m).map { try f($0, $1) })
        }
    }

    private func lookup(_ name: String) throws -> Value {
        for frame in locals.reversed() {
            if let v = frame[name] { return v }
        }
        if let v = try env.value(of: name) { return v }
        if let c = Builtins.constant(name, settings: settings) { return .number(c) }
        throw MathError.undefinedVariable(name)
    }

    private func call(_ name: String, _ args: [Expr]) throws -> Value {
        if let f = env.function(named: name) {
            guard f.parameters.count == args.count else {
                throw MathError.wrongArgumentCount(name, expected: "\(f.parameters.count)")
            }
            callDepth += 1
            defer { callDepth -= 1 }
            if callDepth > Evaluator.maxCallDepth { throw MathError.recursionLimit }
            var frame: [String: Value] = [:]
            for (p, a) in zip(f.parameters, args) { frame[p] = try evaluate(a) }
            locals.append(frame)
            defer { locals.removeLast() }
            return try evaluate(f.body)
        }
        return try Builtins.call(name, args, evaluator: self)
    }

    /// Evaluates with extra local bindings (used by the solver and grapher).
    public func evaluate(_ e: Expr, binding: [String: Value]) throws -> Value {
        locals.append(binding)
        defer { locals.removeLast() }
        return try evaluate(e)
    }

    public func resetBudget() { steps = 0 }
}
