import Foundation
import MathEngine

/// One line of math on a page, in reading order.
public struct SheetLine: Hashable, Sendable {
    public var id: UUID
    public var text: String
    public init(id: UUID, text: String) {
        self.id = id
        self.text = text
    }
}

/// What a line evaluates to.
public enum LineOutcome: Hashable, Sendable {
    /// A value to display (for `expr =` or an assignment with trailing `=`).
    case value(Value)
    /// A definition. `value` is nil when it depends on undefined names (e.g. y = x² - 4),
    /// which makes it a function of those names (graphable).
    case definition(name: String, value: Value?, freeVariables: [String])
    case functionDefinition(name: String, parameters: [String])
    /// An equation; shown with a Solve action rather than solved automatically.
    case equation(unknowns: [String])
    case solved(SolveOutcome)
    case error(MathError)
    /// A definition that a later line redefines; it is not used.
    case shadowed(name: String, by: UUID)

    public var isError: Bool { if case .error = self { return true }; return false }
}

public struct LineResult: Hashable, Sendable {
    public var outcome: LineOutcome
    /// Names this line reads (variables and user functions defined on the page).
    public var dependencies: Set<String>
    public var defines: String?
    public var wantsResult: Bool
    /// Canonical text of what was parsed, for the inspector.
    public var interpretedAs: String?
}

/// The page's dependency graph of definitions and the evaluation of every line.
///
/// Semantics (see DECISIONS.md D-007):
/// - Definitions are order-independent: a line may use a name defined below it.
/// - If a name is defined more than once, the last definition in reading
///   order is active and earlier ones are marked `.shadowed`.
/// - Cycles (x = y + 1, y = x) are reported as circular references on every
///   line involved; self-reference x = x + 1 parses as an equation.
/// - `outer` supplies notebook-scoped values when page scope misses.
///
/// Recalculation is incremental: parsing is cached per line text, and
/// `update` re-evaluates only lines whose dependency closure touches a
/// changed definition.
public final class MathSheet {
    public private(set) var lines: [SheetLine] = []
    public private(set) var results: [UUID: LineResult] = [:]
    public var settings: MathSettings
    public var outer: EvaluationEnvironment?

    private var parseCache: [String: Result<ParsedLine, MathError>] = [:]
    private var parseContextKey: Set<String> = []
    private var parsed: [UUID: Result<ParsedLine, MathError>] = [:]
    private var activeDefinition: [String: UUID] = [:]

    public init(settings: MathSettings = .default, outer: EvaluationEnvironment? = nil) {
        self.settings = settings
        self.outer = outer
    }

    /// Replaces the page's lines and returns the ids whose results changed.
    @discardableResult
    public func update(lines newLines: [SheetLine]) -> Set<UUID> {
        let oldResults = results
        let oldText = Dictionary(lines.map { ($0.id, $0.text) }, uniquingKeysWith: { a, _ in a })
        lines = newLines

        // 1. Names defined anywhere on the page decide how letter runs split.
        var varNames = Set<String>(), funcNames = Set<String>()
        for l in newLines {
            if let hint = Parser.definitionHint(l.text) {
                if hint.isFunction { funcNames.insert(hint.name) } else { varNames.insert(hint.name) }
            }
        }
        let ctxKey = varNames.union(funcNames.map { "ƒ" + $0 })
        if ctxKey != parseContextKey {
            parseCache.removeAll()
            parseContextKey = ctxKey
        }
        let ctx = ParseContext(variables: varNames, functions: funcNames)

        // 2. Parse (cached by text).
        parsed.removeAll()
        for l in newLines {
            if let cached = parseCache[l.text] {
                parsed[l.id] = cached
            } else {
                let r: Result<ParsedLine, MathError>
                do { r = .success(try Parser.parseLine(l.text, context: ctx)) } catch let e as MathError {
                    r = .failure(e)
                } catch { r = .failure(.syntax("\(error)")) }
                if parseCache.count > 2000 { parseCache.removeAll() }
                parseCache[l.text] = r
                parsed[l.id] = r
            }
        }

        // 3. Active definitions: last in reading order wins.
        activeDefinition.removeAll()
        for l in newLines {
            if case .success(let p) = parsed[l.id], let name = p.statement.definedName {
                activeDefinition[name] = l.id
            }
        }

        // 4. Determine which lines need re-evaluation: changed text, plus
        // everything depending (transitively) on a name whose definition changed.
        var dirtyNames = Set<String>()
        for l in newLines where oldText[l.id] != l.text {
            if case .success(let p) = parsed[l.id], let n = p.statement.definedName { dirtyNames.insert(n) }
            if let old = oldResults[l.id]?.defines { dirtyNames.insert(old) }
        }
        let newIDs = Set(newLines.map(\.id))
        for (id, r) in oldResults where !newIDs.contains(id) {
            if let n = r.defines { dirtyNames.insert(n) }
        }
        // Names whose active definition moved to another line are dirty too.
        for (name, id) in activeDefinition {
            if oldResults[id]?.defines != name { dirtyNames.insert(name) }
        }
        let parseContextChanged = !oldResults.isEmpty && Set(oldResults.values.compactMap(\.defines)) != Set(activeDefinition.keys)

        var depsOf: [UUID: Set<String>] = [:]
        for l in newLines { depsOf[l.id] = dependencies(of: parsed[l.id]) }
        // Expand dirty names through the graph.
        var changed = true
        while changed {
            changed = false
            for (name, id) in activeDefinition where !dirtyNames.contains(name) {
                if !(depsOf[id] ?? []).isDisjoint(with: dirtyNames) {
                    dirtyNames.insert(name)
                    changed = true
                }
            }
        }

        // 5. Evaluate.
        let env = SheetEnvironment(sheet: self)
        var newResults: [UUID: LineResult] = [:]
        var changedIDs = Set<UUID>()
        for l in newLines {
            let deps = depsOf[l.id] ?? []
            if !parseContextChanged, oldText[l.id] == l.text, let old = oldResults[l.id],
               deps.isDisjoint(with: dirtyNames),
               old.defines.map({ !dirtyNames.contains($0) }) ?? true,
               isShadowStateSame(old, l.id) {
                newResults[l.id] = old
                continue
            }
            let r = evaluateLine(l, env: env, deps: deps)
            newResults[l.id] = r
            if r != oldResults[l.id] { changedIDs.insert(l.id) }
        }
        for id in oldResults.keys where !newIDs.contains(id) { changedIDs.insert(id) }
        results = newResults
        return changedIDs
    }

    private func isShadowStateSame(_ old: LineResult, _ id: UUID) -> Bool {
        let shadowedNow: Bool = {
            if let n = old.defines { return activeDefinition[n] != id }
            return false
        }()
        if case .shadowed = old.outcome { return shadowedNow }
        return !shadowedNow
    }

    private func dependencies(of p: Result<ParsedLine, MathError>?) -> Set<String> {
        guard case .success(let line) = p else { return [] }
        func deps(_ s: Statement) -> Set<String> {
            switch s {
            case .evaluate(let e): return e.variables.union(e.calledFunctions)
            case .assignment(_, let e): return e.variables.union(e.calledFunctions)
            case .functionDefinition(_, let params, let body):
                return body.variables.subtracting(params).union(body.calledFunctions)
            case .equation(let l, let r):
                return l.variables.union(r.variables).union(l.calledFunctions).union(r.calledFunctions)
            case .system(let parts): return parts.reduce(into: Set<String>()) { $0.formUnion(deps($1)) }
            }
        }
        return deps(line.statement).filter { activeDefinition[$0] != nil }
    }

    private func evaluateLine(_ l: SheetLine, env: SheetEnvironment, deps: Set<String>) -> LineResult {
        guard let p = parsed[l.id] else {
            return LineResult(outcome: .error(.syntax("empty")), dependencies: [], defines: nil, wantsResult: false, interpretedAs: nil)
        }
        switch p {
        case .failure(let e):
            return LineResult(outcome: .error(e), dependencies: [], defines: nil, wantsResult: true, interpretedAs: nil)
        case .success(let line):
            let defines = line.statement.definedName
            var r = LineResult(outcome: .error(.syntax("")), dependencies: deps, defines: defines,
                               wantsResult: line.wantsResult, interpretedAs: line.statement.description)
            if let n = defines, let active = activeDefinition[n], active != l.id {
                r.outcome = .shadowed(name: n, by: active)
                return r
            }
            let ev = Evaluator(settings: settings, environment: env)
            switch line.statement {
            case .evaluate(let e):
                do { r.outcome = .value(try ev.evaluate(e)) } catch { r.outcome = .error(Self.mathError(error)) }
            case .assignment(let name, _):
                do {
                    let v = try env.value(of: name)
                    r.outcome = .definition(name: name, value: v, freeVariables: [])
                } catch MathError.undefinedVariable(let free) where defines != nil {
                    let freeVars = Solver(settings: settings, environment: env).unknowns(in: [freeExpr(line.statement)])
                    r.outcome = freeVars.isEmpty ? .error(.undefinedVariable(free))
                        : .definition(name: name, value: nil, freeVariables: freeVars)
                } catch {
                    r.outcome = .error(Self.mathError(error))
                }
            case .functionDefinition(let name, let params, _):
                r.outcome = .functionDefinition(name: name, parameters: params)
            case .equation(let lhs, let rhs):
                let unknowns = Solver(settings: settings, environment: env).unknowns(in: [lhs, rhs])
                r.outcome = .equation(unknowns: unknowns)
            case .system:
                r.outcome = .equation(unknowns: [])
            }
            return r
        }
    }

    private func freeExpr(_ s: Statement) -> Expr {
        if case .assignment(_, let e) = s { return e }
        return .number(.zero)
    }

    static func mathError(_ e: Error) -> MathError { (e as? MathError) ?? .syntax("\(e)") }

    // MARK: Lookups used by the environment

    fileprivate var evaluating: [String] = []
    fileprivate var valueCache: [String: Result<Value, MathError>] = [:]

    fileprivate func statement(definingName name: String) -> Statement? {
        guard let id = activeDefinition[name], case .success(let p) = parsed[id] else { return nil }
        return p.statement
    }

    /// Solves an equation line on request (the explicit Solve action).
    public func solve(lineID: UUID) throws -> SolveOutcome {
        guard let p = parsed[lineID] else { throw MathError.notSolvable("unknown line") }
        let line = try p.get()
        let env = SheetEnvironment(sheet: self)
        let solver = Solver(settings: settings, environment: env)
        switch line.statement {
        case .equation(let l, let r): return try solver.solve(l, r)
        case .system(let parts):
            let eqs: [(Expr, Expr)] = try parts.map {
                switch $0 {
                case .equation(let l, let r): return (l, r)
                case .assignment(let n, let e): return (.variable(n), e)
                default: throw MathError.notSolvable("each part must be an equation")
                }
            }
            return try solver.solveLinearSystem(eqs)
        case .assignment(let n, let e): return try solver.solve(.variable(n), e, for: n)
        default: throw MathError.notSolvable("not an equation")
        }
    }

    /// Environment that sees this page's definitions (for graphing and typed input).
    public var environment: EvaluationEnvironment { SheetEnvironment(sheet: self) }

    /// Parse context for this page's names.
    public var parseContext: ParseContext {
        var v = Set<String>(), f = Set<String>()
        for (name, id) in activeDefinition {
            if case .success(let p) = parsed[id], case .functionDefinition = p.statement { f.insert(name) } else { v.insert(name) }
        }
        return ParseContext(variables: v, functions: f)
    }

    /// Active variable definitions with their current values, for the inspector.
    public func variableTable() -> [(name: String, lineID: UUID, value: Value?)] {
        activeDefinition.sorted { $0.key < $1.key }.compactMap { name, id in
            guard case .definition(_, let v, _) = results[id]?.outcome else { return nil }
            return (name, id, v)
        }
    }

    fileprivate func resetEvaluationCache() {
        valueCache.removeAll()
        evaluating.removeAll()
    }
}

/// Resolves names against a sheet, detecting cycles.
final class SheetEnvironment: EvaluationEnvironment {
    unowned let sheet: MathSheet
    init(sheet: MathSheet) {
        self.sheet = sheet
        sheet.resetEvaluationCache()
    }

    func value(of name: String) throws -> Value? {
        if let cached = sheet.valueCache[name] { return try cached.get() }
        guard let stmt = sheet.statement(definingName: name) else {
            return try sheet.outer?.value(of: name)
        }
        guard case .assignment(_, let expr) = stmt else { return nil }
        if let idx = sheet.evaluating.firstIndex(of: name) {
            throw MathError.circularReference(Array(sheet.evaluating[idx...]) + [name])
        }
        sheet.evaluating.append(name)
        defer { sheet.evaluating.removeLast() }
        let result: Result<Value, MathError>
        do {
            result = .success(try Evaluator(settings: sheet.settings, environment: self).evaluate(expr))
        } catch {
            result = .failure(MathSheet.mathError(error))
        }
        // Do not cache failures that happen inside a cycle probe with partial state.
        if case .failure(.circularReference) = result {} else { sheet.valueCache[name] = result }
        return try result.get()
    }

    func function(named name: String) -> UserFunction? {
        if case .functionDefinition(_, let params, let body)? = sheet.statement(definingName: name) {
            return UserFunction(parameters: params, body: body)
        }
        return sheet.outer?.function(named: name)
    }
}
