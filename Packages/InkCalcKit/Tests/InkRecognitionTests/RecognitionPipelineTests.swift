import XCTest
@testable import InkRecognition

/// Pipeline tests on SYNTHETIC ink generated from the built-in prototypes.
/// These check that grouping, segmentation and layout work end to end.
/// They are not a measure of accuracy on real handwriting.
final class RecognitionPipelineTests: XCTestCase {
    let recognizer = MathInkRecognizer()

    func recognize(_ build: (inout SyntheticInk) -> Void, seed: UInt64 = 1, distortion: Double = 1) -> [InkExpression] {
        var ink = SyntheticInk(seed: seed, distortion: distortion)
        build(&ink)
        return recognizer.recognize(ink.strokes)
    }

    func testTemplatesClassifyThemselves() {
        let c = PointCloudClassifier()
        var wrong: [String] = []
        for t in BuiltinTemplates.all {
            let strokes = t.rawStrokes.enumerated().map { InkStroke(key: "\($0.offset)", points: $0.element.map { InkPoint(x: $0.x * 50, y: $0.y * 50) }, order: $0.offset) }
            let top = c.classify(strokes).first!
            if !SymbolSegmenter.equivalent(top.label, t.label) { wrong.append("\(t.label.rawValue)/\(t.variant)→\(top.label.rawValue)") }
        }
        XCTAssertEqual(wrong, [])
    }

    func testBriefExampleUndistorted() {
        let r = recognize({ $0.write("25×4+10=") }, distortion: 0)
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r.first?.text, "25×4+10=")
        XCTAssertNotNil(r.first?.trailingEquals)
    }

    func testBriefExampleDistortedSeeds() {
        var failures: [String] = []
        for seed in UInt64(1)...20 {
            let r = recognize({ $0.write("25×4+10=") }, seed: seed)
            let text = r.first?.text ?? "<none>"
            if text != "25×4+10=" { failures.append("seed \(seed): \(text)") }
        }
        // Report rather than hide: allow a few misses on distorted synthetic ink.
        XCTAssertLessThanOrEqual(failures.count, 4, failures.joined(separator: "\n"))
    }

    func testVariableX() {
        let r = recognize({ $0.write("2x+1=") }, distortion: 0)
        XCTAssertEqual(r.first?.text, "2x+1=")
    }

    func testFraction() {
        let r = recognize({ ink in ink.fraction("1", "2"); ink.write("+3=") }, distortion: 0)
        XCTAssertEqual(r.first?.text, "((1)/(2))+3=")
    }

    func testExponent() {
        let r = recognize({ ink in ink.write("2"); ink.write("3", scale: 0.55, raise: 0.6); ink.write("=") }, distortion: 0)
        XCTAssertEqual(r.first?.text, "2^(3)=")
    }

    func testDecimalPoint() {
        let r = recognize({ ink in ink.write("1"); ink.write(.dot); ink.write("5+1=") }, distortion: 0)
        XCTAssertEqual(r.first?.text, "1.5+1=")
    }

    func testProseLinesAreSkipped() {
        var ink = SyntheticInk(seed: 3, distortion: 0)
        ink.write("abc")
        XCTAssertTrue(recognizer.recognize(ink.strokes).isEmpty)
    }

    func testTwoLinesStaySeparate() {
        var ink = SyntheticInk(seed: 4, distortion: 0, origin: (100, 200))
        ink.write("1+2=")
        var ink2 = SyntheticInk(seed: 5, distortion: 0, origin: (100, 300))
        ink2.write("3+4=")
        let strokes = ink.strokes + ink2.strokes.map { var s = $0; s.order += 100; s.key = "b" + s.key; return s }
        let texts = recognizer.recognize(strokes).map(\.text)
        XCTAssertEqual(texts, ["1+2=", "3+4="])
    }

    func testSelectionWithoutEquals() {
        var ink = SyntheticInk(seed: 6, distortion: 0)
        ink.write("7×8")
        XCTAssertEqual(recognizer.recognizeSelection(ink.strokes)?.text, "7×8")
    }
}
