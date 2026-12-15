import XCTest
@testable import NotebookCore
import InkRecognition

final class RepositoryTests: XCTestCase {
    var dir: URL!
    var repo: FileDocumentRepository!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("inkcalc-tests-\(UUID())")
        repo = try FileDocumentRepository(root: dir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testCreateSaveReload() throws {
        let m = try repo.createNotebook(title: "Physics", folderID: nil, paper: .default)
        XCTAssertEqual(m.pageIDs.count, 1)
        var page = try repo.loadPage(notebook: m.id, page: m.pageIDs[0]).model
        page.textBoxes.append(TextBox(frame: InkRect(x: 0, y: 0, width: 100, height: 30), text: "Kinematics"))
        try repo.savePage(notebook: m.id, model: page, drawing: Data([1, 2, 3]))
        // A fresh repository on the same folder (app relaunch).
        let repo2 = try FileDocumentRepository(root: dir)
        let loaded = try repo2.loadPage(notebook: m.id, page: page.id)
        XCTAssertEqual(loaded.model.textBoxes.first?.text, "Kinematics")
        XCTAssertEqual(loaded.drawing, Data([1, 2, 3]))
        XCTAssertFalse(loaded.recovered)
        XCTAssertEqual(try repo2.loadLibrary().notebooks.map(\.title), ["Physics"])
    }

    func testCorruptedPageFallsBackToBackup() throws {
        let m = try repo.createNotebook(title: "A", folderID: nil, paper: .default)
        var page = try repo.loadPage(notebook: m.id, page: m.pageIDs[0]).model
        page.textBoxes.append(TextBox(frame: InkRect(x: 0, y: 0, width: 1, height: 1), text: "v1"))
        try repo.savePage(notebook: m.id, model: page, drawing: Data([9]))
        page.textBoxes[0].text = "v2"
        try repo.savePage(notebook: m.id, model: page, drawing: Data([10]))
        // Simulate a torn write of the main file.
        let url = repo.pagesDir(m.id).appendingPathComponent("\(page.id).json")
        try Data("{ broken".utf8).write(to: url)
        let loaded = try repo.loadPage(notebook: m.id, page: page.id)
        XCTAssertTrue(loaded.recovered)
        XCTAssertEqual(loaded.model.textBoxes.first?.text, "v1")
    }

    func testCorruptedLibraryIsRebuilt() throws {
        let a = try repo.createNotebook(title: "A", folderID: nil, paper: .default)
        _ = try repo.createNotebook(title: "B", folderID: nil, paper: .default)
        try Data("garbage".utf8).write(to: repo.libraryURL)
        try? FileManager.default.removeItem(at: repo.libraryURL.appendingPathExtension("bak"))
        let idx = try repo.loadLibrary()
        XCTAssertEqual(Set(idx.notebooks.map(\.title)), ["A", "B"])
        XCTAssertTrue(idx.notebooks.contains { $0.id == a.id })
    }

    func testPageOperations() throws {
        var m = try repo.createNotebook(title: "N", folderID: nil, paper: .default)
        let first = m.pageIDs[0]
        let (m2, p2) = try repo.addPage(to: m.id, after: first)
        XCTAssertEqual(m2.pageIDs, [first, p2.id])
        let (m3, dup) = try repo.duplicatePage(first, in: m.id)
        XCTAssertEqual(m3.pageIDs, [first, dup.id, p2.id])
        m = try repo.movePage(in: m.id, from: 2, to: 0)
        XCTAssertEqual(m.pageIDs, [p2.id, first, dup.id])
        m = try repo.deletePage(first, from: m.id)
        XCTAssertEqual(m.pageIDs, [p2.id, dup.id])
    }

    func testExportImportDuplicateDelete() throws {
        let m = try repo.createNotebook(title: "Chem", folderID: nil, paper: PaperStyle(kind: .graph, spacing: 20))
        var page = try repo.loadPage(notebook: m.id, page: m.pageIDs[0]).model
        page.expressions.append(ExpressionRecord(source: .typed, strokeKeys: [], bounds: InkRect(x: 0, y: 0, width: 10, height: 10),
                                                 anchor: InkRect(x: 10, y: 0, width: 10, height: 10), recognizedText: "PV = nRT", confidence: 1, lineHeight: 20))
        try repo.savePage(notebook: m.id, model: page, drawing: Data([7, 7]))
        try repo.saveAsset(Data([1]), notebook: m.id, name: "img.jpg")
        let archive = try repo.exportNotebook(m.id)
        let imported = try repo.importNotebook(archive)
        XCTAssertNotEqual(imported.id, m.id)
        let ip = try repo.loadPage(notebook: imported.id, page: imported.pageIDs[0])
        XCTAssertEqual(ip.drawing, Data([7, 7]))
        XCTAssertEqual(ip.model.expressions.first?.recognizedText, "PV = nRT")
        XCTAssertEqual(repo.asset(notebook: imported.id, name: "img.jpg"), Data([1]))
        let dup = try repo.duplicateNotebook(m.id)
        XCTAssertEqual(dup.title, "Chem copy")
        XCTAssertEqual(try repo.search("nrt").count, 3)
        try repo.deleteNotebook(m.id)
        XCTAssertEqual(try repo.loadLibrary().notebooks.count, 2)
        XCTAssertThrowsError(try repo.importNotebook(Data("nope".utf8)))
    }

    func testFolders() throws {
        let f = try repo.createFolder("AP Physics")
        var m = try repo.createNotebook(title: "Unit 1", folderID: f.id, paper: .default)
        XCTAssertEqual(try repo.loadLibrary().notebooks.first?.folderID, f.id)
        try repo.deleteFolder(f.id)
        m = try repo.loadNotebook(m.id)
        XCTAssertNil(m.folderID)
        XCTAssertTrue(try repo.loadLibrary().folders.isEmpty)
    }

    func testLargeNotebook() throws {
        let m = try repo.createNotebook(title: "Big", folderID: nil, paper: .default)
        var last = m.pageIDs[0]
        for _ in 0..<200 { last = try repo.addPage(to: m.id, after: last).1.id }
        XCTAssertEqual(try repo.loadNotebook(m.id).pageIDs.count, 201)
        // Loading one page does not need the others.
        XCTAssertNoThrow(try repo.loadPage(notebook: m.id, page: last))
    }
}

final class PageCalculatorTests: XCTestCase {
    func record(_ text: String, y: Double, confidence: Double = 0.9, keys: [String]) -> ExpressionRecord {
        ExpressionRecord(source: .handwriting, strokeKeys: keys, bounds: InkRect(x: 0, y: y, width: 100, height: 30),
                         anchor: InkRect(x: 110, y: y, width: 30, height: 30), recognizedText: text, confidence: confidence, lineHeight: 30)
    }

    func testAnswersAndConfirmation() {
        let calc = PageCalculator(settings: NotebookSettings())
        let a = record("25×4+10=", y: 0, keys: ["a"])
        let b = record("1/0=", y: 50, keys: ["b"])
        let c = record("7+7=", y: 100, confidence: 0.2, keys: ["c"])
        let d = record("2+=", y: 150, keys: ["d"])
        let out = calc.update(records: [a, b, c, d])
        XCTAssertEqual(out[a.id]?.text, "110")
        XCTAssertEqual(out[a.id]?.kind, .exact)
        XCTAssertEqual(out[b.id]?.kind, .undefined)
        XCTAssertEqual(out[c.id]?.kind, .needsConfirmation)
        XCTAssertEqual(out[d.id]?.kind, .needsConfirmation)
        var c2 = c
        c2.confirmed = true
        XCTAssertEqual(calc.update(records: [a, b, c2, d])[c.id]?.text, "14")
    }

    func testTrackerKeepsIdentityAndDropsStaleCorrections() {
        func expr(_ text: String, _ keys: [String], eq: [String]) -> InkExpression {
            let eqSym = InkSymbol(strokeKeys: eq, bounds: InkRect(x: 90, y: 0, width: 10, height: 10), candidates: [], label: .equals, confidence: 1)
            return InkExpression(strokeKeys: keys + eq, bounds: InkRect(x: 0, y: 0, width: 100, height: 30), text: text, symbols: [],
                                 confidence: 0.9, trailingEquals: eqSym, containsEquals: true, lineHeight: 30, baseline: 30)
        }
        var records = ExpressionTracker.merge(existing: [], recognized: [expr("25×4+10=", ["2", "5", "x", "4", "+", "1", "0"], eq: ["e1", "e2"])])
        XCTAssertEqual(records.count, 1)
        let id = records[0].id
        records[0].correctedText = "25×4+10="
        records[0].answerOffsetX = 12
        // User erases 25 and writes 30: different digit strokes, same "=".
        records = ExpressionTracker.merge(existing: records, recognized: [expr("30×4+10=", ["3", "0b", "x", "4", "+", "1", "0"], eq: ["e1", "e2"])])
        XCTAssertEqual(records[0].id, id)
        XCTAssertEqual(records[0].answerOffsetX, 12)
        XCTAssertNil(records[0].correctedText)   // stale correction is not applied to new strokes
        XCTAssertEqual(PageCalculator(settings: NotebookSettings()).update(records: records)[id]?.text, "130")
        // A completely different expression elsewhere does not inherit the answer.
        let other = ExpressionTracker.merge(existing: records, recognized: [expr("1+1=", ["p", "q", "r"], eq: ["e9", "e10"])])
        XCTAssertNotEqual(other[0].id, id)
    }
}

final class SelectionTests: XCTestCase {
    func testSelectionRecordsSurviveAndUpdate() {
        let recognizer = MathInkRecognizer()
        var ink = SyntheticInk(seed: 11, distortion: 0)
        ink.write("7×8")
        let e = recognizer.recognizeSelection(ink.strokes)!
        var records = [ExpressionTracker.selectionRecord(e)]
        XCTAssertEqual(PageCalculator(settings: NotebookSettings()).update(records: records)[records[0].id]?.text, "56")
        // A normal recognition pass (no "=" lines) keeps the selection record.
        records = ExpressionTracker.merge(existing: records, recognized: recognizer.recognize(ink.strokes))
        XCTAssertEqual(records.count, 1)
        // Erase part of the "8": the record re-reads what remains in its area.
        let remaining = Array(ink.strokes.dropLast())
        records = ExpressionTracker.refreshSelections(records, strokes: remaining, recognizer: recognizer)
        XCTAssertEqual(records.count, 1)
        XCTAssertTrue(records[0].recognizedText.hasPrefix("7×"))
        XCTAssertNotEqual(records[0].recognizedText, "7×8=")
        // Erase everything: the record goes away.
        XCTAssertTrue(ExpressionTracker.refreshSelections(records, strokes: [], recognizer: recognizer).isEmpty)
    }
}
