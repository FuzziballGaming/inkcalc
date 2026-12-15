import Foundation

/// Convenience facade for evaluating a single typed line without a page
/// context. Pages use NotebookCore.MathSheet, which adds variables,
/// dependencies and solving across lines.
public enum Calculator {
    public static func evaluate(_ text: String,
                                settings: MathSettings = .default,
                                environment: EvaluationEnvironment = DictionaryEnvironment(),
                                context: ParseContext = .empty) throws -> Value {
        let line = try Parser.parseLine(text, context: context)
        let ev = Evaluator(settings: settings, environment: environment)
        switch line.statement {
        case .evaluate(let e): return try ev.evaluate(e)
        case .assignment(_, let e): return try ev.evaluate(e)
        default: throw MathError.unsupported("use solve() for equations")
        }
    }

    /// Evaluates and formats; returns a description of the error on failure.
    public static func display(_ text: String, settings: MathSettings = .default,
                               format: FormatSettings = .default) -> String {
        do {
            return ResultFormatter.format(try evaluate(text, settings: settings), format)
        } catch let e as MathError {
            return e.description
        } catch {
            return "\(error)"
        }
    }

    public static func solve(_ text: String, settings: MathSettings = .default,
                             environment: EvaluationEnvironment = DictionaryEnvironment()) throws -> SolveOutcome {
        let line = try Parser.parseLine(text)
        let solver = Solver(settings: settings, environment: environment)
        switch line.statement {
        case .equation(let l, let r): return try solver.solve(l, r)
        case .assignment(let n, let e):
            // "x = 2x - 3" parses as an equation already; a plain assignment
            // solved explicitly means "x equals this value".
            return try solver.solve(.variable(n), e, for: n)
        case .system(let parts):
            var eqs: [(Expr, Expr)] = []
            for p in parts {
                switch p {
                case .equation(let l, let r): eqs.append((l, r))
                case .assignment(let n, let e): eqs.append((.variable(n), e))
                default: throw MathError.notSolvable("each part of a system must be an equation")
                }
            }
            return try solver.solveLinearSystem(eqs)
        default:
            throw MathError.notSolvable("not an equation")
        }
    }
}
