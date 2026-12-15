import XCTest
@testable import MathEngine

/// The required test cases from the project brief, plus edge cases.
final class RequiredCasesTests: XCTestCase {
    func show(_ s: String, _ settings: MathSettings = .default) -> String { Calculator.display(s, settings: settings) }

    func testRequiredArithmetic() {
        XCTAssertEqual(show("2 + 3 × 4"), "14")
        XCTAssertEqual(show("(2 + 3) × 4"), "20")
        XCTAssertEqual(show("2^3^2"), "512")
        XCTAssertEqual(show("-2^2"), "-4")
        XCTAssertEqual(show("(-2)^2"), "4")
        XCTAssertEqual(show("1/3 + 1/6"), "1/2")
        XCTAssertEqual(show("√144"), "12")
        XCTAssertEqual(show("2(3 + 4)"), "14")
        XCTAssertEqual(show("sin(30°)"), "1/2")
        XCTAssertEqual(show("cos(60°)"), "1/2")
        XCTAssertEqual(show("ln(e)"), "1")
        XCTAssertEqual(show("log10(1000)"), "3")
        XCTAssertEqual(show("5!"), "120")
    }

    func testRequiredSolving() throws {
        XCTAssertEqual(try Calculator.solve("2x + 3 = 11").description, "x = 4")
        XCTAssertEqual(try Calculator.solve("x² - 5x + 6 = 0").description, "x = 2, 3")
    }

    func testExactExampleFromBrief() {
        XCTAssertEqual(show("25 × 4 + 10"), "110")
        XCTAssertEqual(show("30 × 4 + 10"), "130")
    }

    func testImplicitMultiplication() {
        XCTAssertEqual(show("2π"), ResultFormatter.formatDouble(2 * Double.pi).text)
        XCTAssertEqual(show("(2 + 3)(4 + 5)"), "45")
        XCTAssertEqual(show("3√4"), "6")
        XCTAssertEqual(show("1/2(4)"), "2")   // (1/2)·4, documented convention
    }

    func testErrors() {
        XCTAssertEqual(show("1/0"), MathError.divisionByZero.description)
        XCTAssertEqual(show("0/0"), MathError.indeterminate("0 ÷ 0").description)
        XCTAssertTrue(show("2 +").hasPrefix("Syntax"))
        XCTAssertTrue(show("(2 + 3").hasPrefix("Syntax"))
        XCTAssertTrue(show("2 + 3)").hasPrefix("Syntax"))
        XCTAssertTrue(show("√-4").hasPrefix("Undefined"))
        XCTAssertTrue(show("ln(0)").hasPrefix("Undefined"))
        XCTAssertTrue(show("tan(90°)").hasPrefix("Undefined"))
        XCTAssertEqual(show("q + 1"), MathError.undefinedVariable("q").description)
        XCTAssertEqual(show("10^400.5"), MathError.overflow.description)
        XCTAssertEqual(show("1000!"), MathError.overflow.description)
    }

    func testDeepNestingIsBounded() {
        let deep = String(repeating: "(", count: 500) + "1" + String(repeating: ")", count: 500)
        XCTAssertEqual(show(deep), MathError.recursionLimit.description)
        let long = Array(repeating: "1", count: 3000).joined(separator: "+")
        XCTAssertEqual(show(long), MathError.tooComplex.description)
    }
}
