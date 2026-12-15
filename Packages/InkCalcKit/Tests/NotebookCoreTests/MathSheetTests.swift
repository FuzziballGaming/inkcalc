import XCTest
@testable import NotebookCore
@testable import MathEngine

final class MathSheetTests: XCTestCase {
    var ids: [UUID] = (0..<10).map { _ in UUID() }

    func lines(_ texts: [String]) -> [SheetLine] {
        texts.enumerated().map { SheetLine(id: ids[$0.offset], text: $0.element) }
    }

    func value(_ sheet: MathSheet, _ i: Int) -> String {
        switch sheet.results[ids[i]]?.outcome {
        case .value(let v)?: return ResultFormatter.format(v)
        case .definition(_, let v?, _)?: return ResultFormatter.format(v)
        case .definition(_, nil, let free)?: return "f(\(free.joined(separator: ",")))"
        case .error(let e)?: return e.description
        case .shadowed(let n, _)?: return "shadowed \(n)"
        case .equation(let u)?: return "equation in \(u.joined(separator: ","))"
        case .functionDefinition(let n, _)?: return "function \(n)"
        default: return "?"
        }
    }

    func testBriefExample() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["x = 5", "y = 8", "z = x + y", "z × 2 ="]))
        XCTAssertEqual(value(sheet, 3), "26")
        let changed = sheet.update(lines: lines(["x = 10", "y = 8", "z = x + y", "z × 2 ="]))
        XCTAssertEqual(value(sheet, 3), "36")
        // y's line does not depend on x, so it is not recomputed.
        XCTAssertFalse(changed.contains(ids[1]))
        XCTAssertTrue(changed.contains(ids[3]))
    }

    func testOrderIndependentAndShadowing() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["a × 3 =", "a = 2", "a = 4"]))
        XCTAssertEqual(value(sheet, 0), "12")
        XCTAssertEqual(value(sheet, 1), "shadowed a")
        XCTAssertEqual(value(sheet, 2), "4")
    }

    func testCycles() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["p = q + 1", "q = p", "p ="]))
        XCTAssertTrue(value(sheet, 0).hasPrefix("Circular reference"))
        XCTAssertTrue(value(sheet, 2).hasPrefix("Circular reference"))
    }

    func testDeletedAndUndefinedVariables() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["x = 3", "x + 1 ="]))
        XCTAssertEqual(value(sheet, 1), "4")
        sheet.update(lines: [SheetLine(id: ids[1], text: "x + 1 =")])
        XCTAssertEqual(value(sheet, 1), "x is not defined")
    }

    func testFunctionsAndFreeVariables() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["f(x) = 2x + 3", "f(4) =", "y = x² - 4", "k = 2", "g(t) = k t", "g(5) ="]))
        XCTAssertEqual(value(sheet, 1), "11")
        XCTAssertEqual(value(sheet, 2), "f(x)")
        XCTAssertEqual(value(sheet, 5), "10")
        sheet.update(lines: lines(["f(x) = 2x + 3", "f(4) =", "y = x² - 4", "k = 3", "g(t) = k t", "g(5) ="]))
        XCTAssertEqual(value(sheet, 5), "15")
    }

    func testPhysicsFormula() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["m = 2", "v = 3", "KE = 0.5mv²", "KE ="]))
        XCTAssertEqual(value(sheet, 3), "9")
    }

    func testEquationNeedsExplicitSolve() throws {
        let sheet = MathSheet()
        sheet.update(lines: lines(["b = 3", "2x + b = 11"]))
        XCTAssertEqual(value(sheet, 1), "equation in x")
        XCTAssertEqual(try sheet.solve(lineID: ids[1]).description, "x = 4")
    }

    func testRecursiveFunctionIsBounded() {
        let sheet = MathSheet()
        sheet.update(lines: lines(["f(n) = f(n - 1) + 1", "f(3) ="]))
        XCTAssertEqual(value(sheet, 1), MathError.recursionLimit.description)
    }
}
