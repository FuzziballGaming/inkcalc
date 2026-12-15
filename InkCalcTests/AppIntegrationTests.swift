import XCTest
import UIKit
import PencilKit
@testable import InkCalc
import NotebookCore
import InkRecognition

/// Integration tests that need UIKit/PencilKit. They run in the iPad
/// simulator on CI; they are not physical-device tests.
@MainActor
final class AppIntegrationTests: XCTestCase {
    func makeStroke(_ points: [CGPoint], date: Date = Date()) -> PKStroke {
        let pts = points.enumerated().map { i, p in
            PKStrokePoint(location: p, timeOffset: Double(i) * 0.01, size: CGSize(width: 3, height: 3), opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        return PKStroke(ink: PKInk(.pen, color: .black), path: PKStrokePath(controlPoints: pts, creationDate: date))
    }

    /// Builds a PencilKit drawing from synthetic ink (prototype-derived, not real handwriting).
    func drawing(from ink: [InkStroke]) -> PKDrawing {
        PKDrawing(strokes: ink.enumerated().map { i, s in
            makeStroke(s.points.map { CGPoint(x: $0.x, y: $0.y) }, date: Date(timeIntervalSinceReferenceDate: 1000 + Double(i)))
        })
    }

    func testStrokeConversionKeepsGeometryAndStableKeys() {
        let d = PKDrawing(strokes: [makeStroke([CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 10), CGPoint(x: 90, y: 12)])])
        let a = StrokeConversion.inkStrokes(d)
        let b = StrokeConversion.inkStrokes(PKDrawing(strokes: d.strokes))
        XCTAssertEqual(a.count, 1)
        XCTAssertEqual(a.first?.key, b.first?.key)
        XCTAssertEqual(a.first!.bounds.minX, 10, accuracy: 3)
    }

    func testRecognitionFromPencilKitDrawing() throws {
        var ink = SyntheticInk(seed: 7, distortion: 0)
        ink.write("25×4+10=")
        let d = drawing(from: ink.strokes)
        // Round-trip through PencilKit's serialization, as saving and reopening does.
        let reopened = try PKDrawing(data: d.dataRepresentation())
        let found = MathInkRecognizer().recognize(StrokeConversion.inkStrokes(reopened))
        XCTAssertEqual(found.first?.text, "25×4+10=")
        let records = ExpressionTracker.merge(existing: [], recognized: found)
        let answers = PageCalculator(settings: NotebookSettings()).update(records: records)
        XCTAssertEqual(answers[records[0].id]?.text, "110")
    }

    func testPageSavesAndReopensWithAnswers() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inkcalc-app-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try FileDocumentRepository(root: dir)
        let m = try repo.createNotebook(title: "Test", folderID: nil, paper: .default)
        var ink = SyntheticInk(seed: 8, distortion: 0)
        ink.write("3+4=")
        let d = drawing(from: ink.strokes)
        var page = try repo.loadPage(notebook: m.id, page: m.pageIDs[0]).model
        page.expressions = ExpressionTracker.merge(existing: [], recognized: MathInkRecognizer().recognize(StrokeConversion.inkStrokes(d)))
        try repo.savePage(notebook: m.id, model: page, drawing: d.dataRepresentation())

        let reopened = try repo.loadPage(notebook: m.id, page: page.id)
        let drawing2 = try PKDrawing(data: reopened.drawing)
        XCTAssertEqual(drawing2.strokes.count, d.strokes.count)
        let answers = PageCalculator(settings: NotebookSettings()).update(records: reopened.model.expressions)
        XCTAssertEqual(answers.values.first?.text, "7")
    }

    func testPDFExportProducesPages() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inkcalc-pdf-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try FileDocumentRepository(root: dir)
        let m = try repo.createNotebook(title: "PDF", folderID: nil, paper: .default)
        _ = try repo.addPage(to: m.id, after: m.pageIDs[0])
        let ids = try repo.loadNotebook(m.id).pageIDs
        let data = PDFExporter.render(pageIDs: ids, notebookID: m.id, repository: repo, settings: NotebookSettings())
        XCTAssertGreaterThan(data.count, 500)
        XCTAssertEqual(String(data: data.prefix(5), encoding: .ascii), "%PDF-")
        let doc = CGPDFDocument(CGDataProvider(data: data as CFData)!)
        XCTAssertEqual(doc?.numberOfPages, 2)
    }

    func testAnswerFontIsBundled() {
        XCTAssertNotNil(UIFont(name: "PatrickHand-Regular", size: 20), "Patrick Hand font is not registered")
    }
}
