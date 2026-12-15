import XCTest
@testable import MathEngine

final class BigIntRationalTests: XCTestCase {
    func testBigIntArithmetic() {
        let a = BigInt("123456789012345678901234567890")!
        let b = BigInt("987654321098765432109876543210")!
        XCTAssertEqual((a * b).description, "121932631137021795226185032733622923332237463801111263526900")
        XCTAssertEqual((b / a).description, "8")
        XCTAssertEqual((b % a).description, "9000000000900000000090")
        XCTAssertEqual((a - b).description, "-864197532086419753208641975320")
        XCTAssertEqual(BigInt.gcd(BigInt(48), BigInt(-36)).description, "12")
        XCTAssertEqual(BigInt(2).power(100).description, "1267650600228229401496703205376")
        XCTAssertEqual(BigInt("1000000000000000000000")!.isqrt().description, "31622776601")
        XCTAssertEqual(BigInt(-7).quotientAndRemainder(dividingBy: BigInt(2)).quotient, BigInt(-3))
        XCTAssertEqual(BigInt(-7).quotientAndRemainder(dividingBy: BigInt(2)).remainder, BigInt(-1))
    }

    func testBigGcdPath() {
        let a = BigInt(2).power(130) * BigInt(3)
        let b = BigInt(2).power(120) * BigInt(5)
        XCTAssertEqual(BigInt.gcd(a, b), BigInt(2).power(120))
    }

    func testRationalParsing() {
        XCTAssertEqual(Rational(decimal: "0.125"), Rational(1, 8))
        XCTAssertEqual(Rational(decimal: "2.5e3"), Rational(2500))
        XCTAssertEqual(Rational(decimal: "1.5e-2"), Rational(3, 200))
        XCTAssertEqual(Rational(6, -4).description, "-3/2")
    }

    func testExactRoots() {
        XCTAssertEqual(Rational(9, 4).exactSquareRoot(), Rational(3, 2))
        XCTAssertNil(Rational(2).exactSquareRoot())
        XCTAssertEqual(Rational(-8).exactRoot(3), Rational(-2))
    }
}

final class ParserTests: XCTestCase {
    func parse(_ s: String, _ ctx: ParseContext = .empty) throws -> String {
        try Parser.parseExpression(s, context: ctx).description
    }

    func testPrecedenceShapes() throws {
        XCTAssertEqual(try parse("2^3^2"), "2^3^2")
        XCTAssertEqual(try parse("-2^2"), "-2^2")
        XCTAssertEqual(try parse("2x^2"), "2·x^2")
        XCTAssertEqual(try parse("a - b - c"), "a - b - c")
        XCTAssertEqual(try parse("a - (b - c)"), "a - (b - c)")
        XCTAssertEqual(try parse("sin 2x"), "sin(2·x)")
        XCTAssertEqual(try parse("sin x cos x"), "sin(x)·cos(x)")
        XCTAssertEqual(try parse("sin^2 x"), "sin(x)^2")
        XCTAssertEqual(try parse("sin^-1(x)"), "asin(x)")
        XCTAssertEqual(try parse("|x - 3|"), "abs(x - 3)")
        XCTAssertEqual(try parse("2|x|"), "2·abs(x)")
        XCTAssertEqual(try parse("log_2(8)"), "log(8, 2)")
    }

    func testIdentifierSplitting() throws {
        XCTAssertEqual(try parse("xy"), "x·y")
        XCTAssertEqual(try parse("2pi"), "2·π")
        XCTAssertEqual(try parse("xsin(x)"), "x·sin(x)")
        let ctx = ParseContext(variables: ["KE", "ΔT", "v_0"])
        XCTAssertEqual(try parse("KE + 1", ctx), "KE + 1")
        XCTAssertEqual(try parse("mcΔT", ctx), "m·c·ΔT")
        XCTAssertEqual(try parse("v_0t", ctx), "v_0·t")
        XCTAssertEqual(try parse("mv_0", ctx), "m·v_0")
    }

    func testSuperscriptsAndUnicode() throws {
        XCTAssertEqual(try parse("x²"), "x^2")
        XCTAssertEqual(try parse("x⁻¹"), "x^-1")
        XCTAssertEqual(try parse("6 ÷ 2 × 3"), "6/2·3")
        XCTAssertEqual(try parse("5 − 3"), "5 - 3")
    }

    func testStatementKinds() throws {
        func kind(_ s: String) throws -> String {
            switch try Parser.parseLine(s).statement {
            case .evaluate: return "evaluate"
            case .assignment: return "assignment"
            case .functionDefinition: return "function"
            case .equation: return "equation"
            case .system: return "system"
            }
        }
        XCTAssertEqual(try kind("25 × 4 + 10 ="), "evaluate")
        XCTAssertEqual(try kind("x = 5"), "assignment")
        XCTAssertEqual(try kind("y = x² - 4"), "assignment")
        XCTAssertEqual(try kind("f(x) = 2x + 3"), "function")
        XCTAssertEqual(try kind("2x + 3 = 11"), "equation")
        XCTAssertEqual(try kind("x = 2x - 3"), "equation")
        XCTAssertEqual(try kind("x + y = 3; x - y = 1"), "system")
        XCTAssertTrue(try Parser.parseLine("z × 2 =").wantsResult)
        XCTAssertFalse(try Parser.parseLine("x = 5").wantsResult)
        XCTAssertThrowsError(try Parser.parseLine("= 5"))
        XCTAssertThrowsError(try Parser.parseLine("2 = = 3"))
    }

    func testScientificNotationVersusE() throws {
        XCTAssertEqual(Calculator.display("2e3"), "2000")
        XCTAssertEqual(Calculator.display("1.5E-2"), "3/200")
        XCTAssertEqual(try parse("2e"), "2·e")
        XCTAssertEqual(Calculator.display("2 × 10^3"), "2000")
    }
}

final class EvaluationTests: XCTestCase {
    func show(_ s: String, _ settings: MathSettings = .default, env: DictionaryEnvironment = DictionaryEnvironment()) -> String {
        do {
            return ResultFormatter.format(try Calculator.evaluate(s, settings: settings, environment: env))
        } catch { return "\(error)" }
    }

    func testPercentDecimalsAndFractions() {
        XCTAssertEqual(show("50%"), "1/2")
        XCTAssertEqual(show("0.1 + 0.2"), "3/10")
        XCTAssertEqual(show("1/3"), "1/3")
        XCTAssertEqual(ResultFormatter.decimalAlternative(.exact(Rational(1, 3))), "0.3333333333")
        XCTAssertEqual(show("2^-2"), "1/4")
        XCTAssertEqual(show("8^(1/3)"), "2")
        XCTAssertEqual(show("(-8)^(1/3)"), "-2")
        XCTAssertEqual(show("4^0.5"), "2")
    }

    func testFunctions() {
        XCTAssertEqual(show("abs(-3)"), "3")
        XCTAssertEqual(show("floor(-2.5)"), "-3")
        XCTAssertEqual(show("ceil(2.1)"), "3")
        XCTAssertEqual(show("round(2.5)"), "3")
        XCTAssertEqual(show("round(-2.5)"), "-3")
        XCTAssertEqual(show("nCr(5, 2)"), "10")
        XCTAssertEqual(show("nPr(5, 2)"), "20")
        XCTAssertEqual(show("gcd(12, 18)"), "6")
        XCTAssertEqual(show("lcm(4, 6)"), "12")
        XCTAssertEqual(show("mod(-7, 3)"), "2")
        XCTAssertEqual(show("log_2(1/8)"), "-3")
        XCTAssertEqual(show("log(100)"), "2")
        XCTAssertEqual(show("ln(e^3)"), "3")
        XCTAssertEqual(show("exp(0)"), "1")
        XCTAssertEqual(show("cbrt(27)"), "3")
        XCTAssertEqual(show("root(16, 4)"), "2")
        XCTAssertEqual(show("√(2)"), "1.414213562")
    }

    func testTrigModes() {
        let deg = MathSettings(angleUnit: .degrees)
        XCTAssertEqual(show("sin(30)", deg), "1/2")
        XCTAssertEqual(show("sin(pi/6)"), "1/2")
        XCTAssertEqual(show("cos(pi)"), "-1")
        XCTAssertEqual(show("tan(45°)"), "1")
        XCTAssertEqual(show("sin(45°)"), "0.7071067812")
        XCTAssertEqual(show("asin(1/2)", deg), "30")
        XCTAssertEqual(show("acos(0)", deg), "90")
        XCTAssertEqual(show("sin(1)"), "0.8414709848")
        XCTAssertTrue(show("asin(2)").contains("arcsin"))
    }

    func testComplexMode() {
        let c = MathSettings(allowComplex: true)
        XCTAssertEqual(show("√-4", c), "2i")
        XCTAssertEqual(show("(1 + i)(1 - i)", c), "2")
        XCTAssertEqual(show("i^2", c), "-1")
    }

    func testVariablesAndFunctions() {
        let env = DictionaryEnvironment(values: ["x": .number(Number(5)), "y": .number(Number(8))],
                                        functions: ["f": UserFunction(parameters: ["t"], body: try! Parser.parseExpression("2t + 3"))])
        XCTAssertEqual(show("(x + y) × 2", env: env), "26")
        let ctx = ParseContext(variables: ["x", "y"], functions: ["f"])
        let v = try! Calculator.evaluate("f(x) + 1", environment: env, context: ctx)
        XCTAssertEqual(ResultFormatter.format(v), "14")
    }

    func testStatistics() {
        XCTAssertEqual(show("mean([1, 2, 3, 4])"), "5/2")
        XCTAssertEqual(show("median([3, 1, 2])"), "2")
        XCTAssertEqual(show("mode([1, 2, 2, 3])"), "2")
        XCTAssertEqual(show("var([2, 4, 4, 4, 5, 5, 7, 9])"), "32/7")
        XCTAssertEqual(show("stdevp([2, 4, 4, 4, 5, 5, 7, 9])"), "2")
        XCTAssertEqual(show("Q_1([1, 2, 3, 4, 5, 6, 7])"), "2")
        XCTAssertEqual(show("Q_3([1, 2, 3, 4, 5, 6, 7])"), "6")
        XCTAssertEqual(show("sum(1, 2, 3)"), "6")
    }

    func testVectors() {
        XCTAssertEqual(show("dot([1, 2, 3], [4, 5, 6])"), "32")
        XCTAssertEqual(show("cross([1, 0, 0], [0, 1, 0])"), "[0, 0, 1]")
        XCTAssertEqual(show("norm([3, 4])"), "5")
        XCTAssertEqual(show("[1, 2] + [3, 4]"), "[4, 6]")
        XCTAssertEqual(show("2[1, 2]"), "[2, 4]")
    }

    func testNumericCalculus() {
        XCTAssertEqual(show("derivative(x^3, x, 2)"), "12")
        XCTAssertEqual(show("integral(x^2, x, 0, 3)"), "9")
        XCTAssertEqual(show("integral(sin(x), x, 0, pi)"), "2")
    }

    func testFormatting() {
        XCTAssertEqual(ResultFormatter.formatDouble(1.23456789e15).text, "1.23456789×10^15")
        XCTAssertEqual(ResultFormatter.formatDouble(0.000001234).text, "1.234×10^-6")
        XCTAssertEqual(ResultFormatter.formatDouble(-0.0000000000001).text, "-1×10^-13")
        XCTAssertEqual(ResultFormatter.formatDouble(0.49999999999999994).text, "0.5")
        XCTAssertEqual(ResultFormatter.formatDouble(2.0 / 3.0, FormatSettings(fixedDecimalPlaces: 2)).text, "0.67")
        XCTAssertEqual(ResultFormatter.formatDouble(-0.001, FormatSettings(fixedDecimalPlaces: 2)).text, "0.00")
        XCTAssertEqual(ResultFormatter.format(.exact(Rational(-3, 4))), .fraction(negative: true, numerator: "3", denominator: "4"))
        XCTAssertEqual(ResultFormatter.format(.exact(Rational(1, 3)), FormatSettings(preferFractions: false)).text, "0.3333333333")
    }
}

final class SolverTests: XCTestCase {
    func solve(_ s: String, _ settings: MathSettings = .default) -> String {
        do { return try Calculator.solve(s, settings: settings).description } catch { return "\(error)" }
    }

    func testLinearAndQuadratic() {
        XCTAssertEqual(solve("3x - 7 = 2"), "x = 3")
        XCTAssertEqual(solve("x/4 = 3/8"), "x = 3/2")
        XCTAssertEqual(solve("x = 2x - 3"), "x = 3")
        XCTAssertEqual(solve("x^2 = 2"), "x = -√2, √2")
        XCTAssertEqual(solve("x^2 - 5x + 3 = 0"), "x = (5 - √13)/2, (5 + √13)/2")
        XCTAssertEqual(solve("2x^2 + 4x + 1 = 0"), "x = (-2 - √2)/2, (-2 + √2)/2")
        XCTAssertEqual(solve("x^2 - 4x + 4 = 0"), "x = 2")
        XCTAssertEqual(solve("x^2 + 1 = 0"), "no solution for x (no real roots, discriminant is negative)")
        XCTAssertEqual(solve("x^2 + 1 = 0", MathSettings(allowComplex: true)), "x = -i, i")
        XCTAssertEqual(solve("2(x + 1) = 2x + 2"), "true for every x")
        XCTAssertEqual(solve("x + 1 = x"), "no solution for x (the sides are never equal)")
        XCTAssertEqual(solve("2 + 2 = 4"), "true")
    }

    func testHigherDegree() {
        XCTAssertEqual(solve("x^3 - 6x^2 + 11x - 6 = 0"), "x = 1, 2, 3")
        XCTAssertEqual(solve("x^3 = x"), "x = -1, 0, 1")
        XCTAssertEqual(solve("2x^3 - x^2 - 2x + 1 = 0"), "x = -1, 1/2, 1")
    }

    func testNumeric() {
        XCTAssertEqual(solve("2^x = 8"), "x = 3")
        XCTAssertEqual(solve("cos(x) = x"), "x = 0.7390851332")
        XCTAssertEqual(solve("1/x = 0"), "no solution for x (no real root found between -10000 and 10000)")
    }

    func testSystems() {
        XCTAssertEqual(solve("x + y = 3; x - y = 1"), "x = 2, y = 1")
        XCTAssertEqual(solve("2a + 3b = 12; a - b = 1"), "a = 3, b = 2")
        XCTAssertEqual(solve("x + y = 1; 2x + 2y = 2"), "no solution for x, y (infinitely many solutions)")
        XCTAssertEqual(solve("x + y = 1; x + y = 2"), "no solution for x, y (the equations contradict each other)")
        XCTAssertEqual(solve("x + y + z = 6; x - y = 0; z = 2x"), "x = 3/2, y = 3/2, z = 3")
    }
}
