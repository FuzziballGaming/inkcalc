import Foundation

/// Names the parser needs to know to split runs of letters correctly.
///
/// Handwriting has no spaces, so "mv" could be one variable or m·v. The
/// parser keeps a run whole only when it is a known name (a built-in
/// function, a constant, or a name defined somewhere on the page);
/// otherwise it splits into single letters, which is implicit multiplication.
public struct ParseContext: Sendable {
    public var variables: Set<String>
    public var functions: Set<String>

    public init(variables: Set<String> = [], functions: Set<String> = []) {
        self.variables = variables
        self.functions = functions
    }

    public static let empty = ParseContext()

    func isFunction(_ n: String) -> Bool { functions.contains(n) || Builtins.functionNames.contains(n) }
    func isKnownName(_ n: String) -> Bool {
        variables.contains(n) || isFunction(n) || Builtins.constantNames.contains(n)
    }
}

/// A parsed line: the statement, and whether the user asked to see a result
/// (wrote a trailing "=" or tapped Calculate).
public struct ParsedLine: Hashable, Sendable {
    public var statement: Statement
    public var wantsResult: Bool
}

/// Pratt (top-down operator precedence) parser.
///
/// Binding powers, lowest to highest (see ARCHITECTURE.md "Precedence"):
///   10  + -                left associative
///   20  * / and implicit   left associative (1/2x = (1/2)·x)
///   25  unary - +          so -2^2 = -(2^2) = -4
///   30  ^                  right associative (2^3^2 = 2^9)
///   40  postfix ! % °
/// Function application without parentheses ("sin 2x") takes a
/// multiplicative argument but stops before another function name.
public final class Parser {
    public static let maxDepth = 120

    private var tokens: [Token] = []
    private var pos = 0
    private let ctx: ParseContext
    private var depth = 0
    private var absDepth = 0
    private var bareArgDepth = 0

    public init(context: ParseContext = .empty) {
        self.ctx = context
    }

    // MARK: Entry points

    public static func parseExpression(_ text: String, context: ParseContext = .empty) throws -> Expr {
        let p = Parser(context: context)
        p.tokens = try p.expandIdentifiers(Lexer.tokenize(text))
        p.pos = 0
        let e = try p.expression(0)
        try p.expectEnd()
        return e
    }

    public static func parseLine(_ text: String, context: ParseContext = .empty) throws -> ParsedLine {
        try Parser(context: context).line(text)
    }

    /// Quick syntactic look at the left of "=" to find the name a line
    /// defines, without full parsing. Used to build ParseContext for a page.
    public static func definitionHint(_ text: String) -> (name: String, isFunction: Bool, parameters: [String])? {
        guard let toks = try? Lexer.tokenize(text) else { return nil }
        guard let eq = toks.firstIndex(where: { $0.kind == .op("=") }), eq > 0 else { return nil }
        // Need something on the right of '='.
        guard eq + 1 < toks.count, toks[eq + 1].kind != .end else { return nil }
        let lhs = Array(toks[..<eq])
        guard case .identifier(let name) = lhs[0].kind else { return nil }
        if Builtins.functionNames.contains(name) || Builtins.constantNames.contains(name) { return nil }
        if lhs.count == 1 { return (name, false, []) }
        // f(x) or f(x, y)
        guard lhs.count >= 4, lhs[1].kind == .op("("), lhs.last?.kind == .op(")") else { return nil }
        var params: [String] = []
        var i = 2
        while i < lhs.count - 1 {
            guard case .identifier(let p) = lhs[i].kind else { return nil }
            params.append(p)
            i += 1
            if i < lhs.count - 1 {
                guard lhs[i].kind == .op(",") else { return nil }
                i += 1
            }
        }
        return params.isEmpty ? nil : (name, true, params)
    }

    // MARK: Lines

    private func line(_ text: String) throws -> ParsedLine {
        let raw = try Lexer.tokenize(text)
        // Split systems on top-level ';'.
        if raw.contains(where: { $0.kind == .op(";") }) {
            var parts: [Statement] = []
            for piece in text.split(separator: ";") where !piece.trimmingCharacters(in: .whitespaces).isEmpty {
                parts.append(try Parser(context: ctx).line(String(piece)).statement)
            }
            return ParsedLine(statement: .system(parts), wantsResult: true)
        }
        let eqIdx = raw.indices.filter { raw[$0].kind == .op("=") }
        if eqIdx.isEmpty {
            return ParsedLine(statement: .evaluate(try exprFrom(raw[...])), wantsResult: false)
        }
        var wantsResult = false
        var body = raw
        // Trailing "=": the user asks for the value.
        if let last = eqIdx.last, raw[last + 1].kind == .end {
            wantsResult = true
            body = Array(raw[..<last]) + [raw[raw.count - 1]]
        }
        let eqs = body.indices.filter { body[$0].kind == .op("=") }
        if eqs.isEmpty {
            guard body.count > 1 else { throw MathError.syntax("nothing before =") }
            return ParsedLine(statement: .evaluate(try exprFrom(body[...])), wantsResult: wantsResult)
        }
        guard eqs.count == 1 else { throw MathError.syntax("too many = signs") }
        let eq = eqs[0]
        let lhs = Array(body[..<eq]), rhsSlice = body[(eq + 1)...]
        guard !lhs.isEmpty else { throw MathError.syntax("nothing before =") }
        guard rhsSlice.count > 1 else { throw MathError.syntax("nothing after =") }
        let rhs = try exprFrom(rhsSlice)

        // name = expr
        if lhs.count == 1, case .identifier(let name) = lhs[0].kind,
           !Builtins.functionNames.contains(name), !Builtins.constantNames.contains(name) {
            if rhs.variables.contains(name) {
                // x = 2x - 3 is an equation in x, not a definition.
                return ParsedLine(statement: .equation(.variable(name), rhs), wantsResult: wantsResult)
            }
            return ParsedLine(statement: .assignment(name: name, value: rhs), wantsResult: wantsResult)
        }
        // f(x) = expr
        if let hint = Parser.definitionHint(Self.reconstruct(lhs) + " = 0"), hint.isFunction {
            let params = hint.parameters
            if Set(params).count == params.count {
                return ParsedLine(statement: .functionDefinition(name: hint.name, parameters: params, body: rhs),
                                  wantsResult: wantsResult)
            }
        }
        let l = try exprFrom(lhs[...] + [Token(kind: .end, range: 0..<0, spaceBefore: false)])
        return ParsedLine(statement: .equation(l, rhs), wantsResult: wantsResult)
    }

    private static func reconstruct(_ toks: [Token]) -> String {
        toks.map { t -> String in
            switch t.kind {
            case .identifier(let s), .number(let s): return s
            case .op(let c): return String(c)
            case .end: return ""
            }
        }.joined(separator: " ")
    }

    private func exprFrom(_ slice: ArraySlice<Token>) throws -> Expr {
        var toks = Array(slice)
        if toks.last?.kind != .end {
            toks.append(Token(kind: .end, range: 0..<0, spaceBefore: false))
        }
        let p = Parser(context: ctx)
        p.tokens = try p.expandIdentifiers(toks)
        let e = try p.expression(0)
        try p.expectEnd()
        return e
    }

    // MARK: Identifier splitting

    private func expandIdentifiers(_ toks: [Token]) throws -> [Token] {
        var out: [Token] = []
        out.reserveCapacity(toks.count)
        for t in toks {
            guard case .identifier(let text) = t.kind else { out.append(t); continue }
            for (k, name) in splitIdentifier(text).enumerated() {
                out.append(Token(kind: .identifier(name), range: t.range, spaceBefore: k == 0 ? t.spaceBefore : false))
            }
        }
        return out
    }

    func splitIdentifier(_ text: String) -> [String] {
        if ctx.isKnownName(text) { return [text] }
        if text.hasPrefix("log_") { return [text] }
        var base = text
        var subscriptPart = ""
        if let u = text.firstIndex(of: "_") {
            base = String(text[..<u])
            subscriptPart = String(text[u...])
        }
        let chars = Array(base)
        var parts: [String] = []
        var i = 0
        while i < chars.count {
            var matched: String?
            var len = chars.count - i
            while len >= 2 {
                let cand = String(chars[i..<(i + len)])
                // A subscript belongs to the last name in the run.
                let full = (i + len == chars.count) ? cand + subscriptPart : cand
                if ctx.isKnownName(full) { matched = full; break }
                if ctx.isKnownName(cand) && i + len < chars.count { matched = cand; break }
                len -= 1
            }
            if let m = matched {
                parts.append(m)
                i += len
            } else {
                parts.append(String(chars[i]))
                i += 1
            }
        }
        if !subscriptPart.isEmpty, let last = parts.last, !last.contains("_") {
            parts[parts.count - 1] = last + subscriptPart
        }
        return parts
    }

    // MARK: Pratt core

    private var current: Token { tokens[pos] }

    private func advance() -> Token {
        let t = tokens[pos]
        if pos < tokens.count - 1 { pos += 1 }
        return t
    }

    private func expect(_ c: Character, _ message: String) throws {
        guard current.kind == .op(c) else { throw MathError.syntax(message) }
        _ = advance()
    }

    private func expectEnd() throws {
        switch current.kind {
        case .end: return
        case .op(")"): throw MathError.syntax("unmatched )")
        case .op("|"): throw MathError.syntax("unmatched |")
        case .op(let c): throw MathError.syntax("unexpected \(c)")
        default: throw MathError.syntax("missing operator")
        }
    }

    private func startsOperand(_ t: Token) -> Bool {
        switch t.kind {
        case .number: return true
        case .identifier(let n):
            if bareArgDepth > 0 && ctx.isFunction(n) { return false }
            return true
        case .op(let c):
            if c == "(" || c == "√" || c == "[" { return true }
            if c == "|" { return absDepth == 0 }
            return false
        case .end: return false
        }
    }

    private func infixBindingPower(_ t: Token) -> Int {
        switch t.kind {
        case .op("+"), .op("-"): return 10
        case .op("*"), .op("/"): return 20
        case .op("^"): return 30
        case .op("!"), .op("%"), .op("°"): return 40
        default: return startsOperand(t) ? 20 : 0
        }
    }

    func expression(_ rbp: Int) throws -> Expr {
        depth += 1
        defer { depth -= 1 }
        if depth > Parser.maxDepth { throw MathError.recursionLimit }
        var left = try prefix()
        var leftIsNumberLiteral: Bool = { if case .number = left { return true }; return false }()
        while true {
            let t = current
            let lbp = infixBindingPower(t)
            if lbp <= rbp { break }
            switch t.kind {
            case .op("+"): _ = advance(); left = .add(left, try expression(10))
            case .op("-"): _ = advance(); left = .subtract(left, try expression(10))
            case .op("*"): _ = advance(); left = .multiply(left, try expression(20))
            case .op("/"): _ = advance(); left = .divide(left, try expression(20))
            case .op("^"): _ = advance(); left = .power(left, try expression(29))
            case .op("!"): _ = advance(); left = .factorial(left)
            case .op("%"): _ = advance(); left = .percent(left)
            case .op("°"): _ = advance(); left = .degrees(left)
            default:
                // Implicit multiplication: 2x, 2(3+4), (a)(b), 3√2
                if leftIsNumberLiteral, case .number = t.kind {
                    throw MathError.syntax("two numbers without an operator")
                }
                left = .multiply(left, try expression(20))
            }
            leftIsNumberLiteral = false
        }
        return left
    }

    private func prefix() throws -> Expr {
        let t = advance()
        switch t.kind {
        case .number(let text):
            guard let r = Rational(decimal: text) else { throw MathError.syntax("bad number \(text)") }
            return .number(r)
        case .identifier(let name):
            return try identifier(name)
        case .op("-"):
            let operand = try expression(25)
            if case .number(let r) = operand { return .number(-r) }
            return .negate(operand)
        case .op("+"):
            return try expression(25)
        case .op("("):
            let saveAbs = absDepth, saveBare = bareArgDepth
            absDepth = 0; bareArgDepth = 0
            let e = try expression(0)
            absDepth = saveAbs; bareArgDepth = saveBare
            try expect(")", "missing )")
            return e
        case .op("["):
            var items: [Expr] = []
            if current.kind != .op("]") {
                repeat {
                    items.append(try expression(0))
                } while try consumeComma()
            }
            try expect("]", "missing ]")
            return .list(items)
        case .op("|"):
            absDepth += 1
            let saveBare = bareArgDepth
            bareArgDepth = 0
            let e = try expression(0)
            bareArgDepth = saveBare
            absDepth -= 1
            try expect("|", "missing closing |")
            return .call("abs", [e])
        case .op("√"):
            return .call("sqrt", [try expression(29)])
        case .end:
            throw MathError.syntax("expression is incomplete")
        case .op(let c):
            throw MathError.syntax("unexpected \(c)")
        }
    }

    private func consumeComma() throws -> Bool {
        if current.kind == .op(",") { _ = advance(); return true }
        return false
    }

    private func identifier(_ name: String) throws -> Expr {
        // log with a base: log_2(x), log10(x), log 2 (x) is not supported.
        if name == "log", case .number(let baseText) = current.kind, !current.spaceBefore,
           tokens[pos + 1].kind == .op("(") {
            _ = advance()
            guard let base = Rational(decimal: baseText) else { throw MathError.syntax("bad log base") }
            let args = try callArguments(name)
            guard args.count == 1 else { throw MathError.wrongArgumentCount("log", expected: "1") }
            return .call("log", [args[0], .number(base)])
        }
        if name.hasPrefix("log_") {
            let baseText = String(name.dropFirst(4))
            let baseExpr: Expr = Rational(decimal: baseText).map { .number($0) } ?? .variable(baseText)
            let arg = try functionArgument(name)
            return .call("log", [arg, baseExpr])
        }
        guard ctx.isFunction(name) else { return .variable(name) }
        let isUser = ctx.functions.contains(name)
        // User-defined functions require parentheses; otherwise f could be a variable.
        if isUser && current.kind != .op("(") && !Builtins.functionNames.contains(name) {
            return .variable(name)
        }
        // sin^2 x and sin^-1 x
        var outerPower: Expr?
        var fname = name
        if current.kind == .op("^") && Builtins.functionNames.contains(name) {
            _ = advance()
            let exp = try prefixForFunctionPower()
            if exp == .number(Rational(-1)), let inv = Builtins.inverseName[name] {
                fname = inv
            } else {
                outerPower = exp
            }
        }
        let args: [Expr]
        if current.kind == .op("(") {
            args = try callArguments(fname)
        } else {
            args = [try functionArgument(fname)]
        }
        let call = Expr.call(fname, args)
        if let p = outerPower { return .power(call, p) }
        return call
    }

    private func prefixForFunctionPower() throws -> Expr {
        if current.kind == .op("-") {
            _ = advance()
            let e = try prefix()
            if case .number(let r) = e { return .number(-r) }
            return .negate(e)
        }
        return try prefix()
    }

    private func callArguments(_ name: String) throws -> [Expr] {
        try expect("(", "missing ( after \(name)")
        let saveAbs = absDepth, saveBare = bareArgDepth
        absDepth = 0; bareArgDepth = 0
        defer { absDepth = saveAbs; bareArgDepth = saveBare }
        var args: [Expr] = []
        if current.kind != .op(")") {
            repeat {
                args.append(try expression(0))
            } while try consumeComma()
        }
        try expect(")", "missing ) after arguments of \(name)")
        return args
    }

    /// Argument of a function written without parentheses, e.g. "sin 30°", "ln 2x".
    private func functionArgument(_ name: String) throws -> Expr {
        if current.kind == .op("(") {
            let args = try callArguments(name)
            guard args.count == 1 else { throw MathError.wrongArgumentCount(name, expected: "1") }
            return args[0]
        }
        guard startsOperand(current) || current.kind == .op("-") else {
            throw MathError.syntax("\(name) needs an argument")
        }
        bareArgDepth += 1
        defer { bareArgDepth -= 1 }
        return try expression(19)
    }
}
