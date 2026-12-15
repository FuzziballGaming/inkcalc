import XCTest
@testable import NotebookCore
import MathEngine

final class GraphTests: XCTestCase {
    let view = GraphSampler.Viewport(xMin: -10, xMax: 10, yMin: -10, yMax: 10)

    func testReciprocalHasNoLineAcrossZero() throws {
        let f = try PlotFunction(text: "y = 1/x")
        let segs = GraphSampler.sample(f.value, viewport: view)
        XCTAssertGreaterThanOrEqual(segs.count, 2)
        for s in segs {
            for i in 1..<s.count {
                // No segment may span from negative to positive x through the pole.
                XCTAssertFalse(s[i - 1].0 < 0 && s[i].0 > 0, "joined across x = 0")
            }
        }
    }

    func testTanBreaksAtAsymptotes() throws {
        let f = try PlotFunction(text: "tan(x)")
        let segs = GraphSampler.sample(f.value, viewport: view)
        // Asymptotes at ±π/2, ±3π/2, ±5π/2 inside [-10, 10]: 7 branches.
        XCTAssertEqual(segs.count, 7)
    }

    func testSqrtDomain() throws {
        let f = try PlotFunction(text: "y = √x")
        let segs = GraphSampler.sample(f.value, viewport: view)
        XCTAssertEqual(segs.count, 1)
        XCTAssertGreaterThanOrEqual(segs[0].first!.0, -1e-9)
    }

    func testFeatures() throws {
        let f = try PlotFunction(text: "y = x² - 4")
        XCTAssertEqual(GraphSampler.roots(f.value, in: view).map { ($0 * 1e6).rounded() / 1e6 }, [-2, 2])
        let ex = GraphSampler.extrema(f.value, in: view)
        XCTAssertEqual(ex.count, 1)
        XCTAssertEqual(ex[0].0, 0, accuracy: 1e-6)
        XCTAssertEqual(ex[0].1, -4, accuracy: 1e-9)
        let g = try PlotFunction(text: "f(x) = 2x + 3")
        let pts = GraphSampler.intersections(f.value, g.value, in: view)
        XCTAssertEqual(pts.count, 2)
        XCTAssertEqual(pts[0].0, 1 - 8.0.squareRoot(), accuracy: 1e-9)   // x² - 2x - 7 = 0
        XCTAssertEqual(pts[1].0, 1 + 8.0.squareRoot(), accuracy: 1e-9)
        XCTAssertTrue(GraphSampler.roots(try PlotFunction(text: "1/x").value, in: view).isEmpty)
    }

    func testSliderParameters() throws {
        var f = try PlotFunction(text: "y = a x²")
        XCTAssertEqual(f.freeParameters(environment: DictionaryEnvironment()), ["a"])
        f = try PlotFunction(text: "y = a x²", parameters: ["a": 3])
        XCTAssertEqual(f.value(at: 2), 12)
    }
}
