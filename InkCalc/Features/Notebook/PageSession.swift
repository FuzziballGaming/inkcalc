import Foundation
import PencilKit
import NotebookCore
import InkRecognition
import MathEngine

@MainActor
protocol PageSessionDelegate: AnyObject {
    func sessionAnswersChanged(_ session: PageSession)
    func sessionModelChanged(_ session: PageSession)
}

/// Owns one open page: its model, recognition, calculation and autosave.
///
/// Recognition runs off the main thread after a short pause in writing
/// (debounced), and stale runs are discarded, so drawing stays responsive.
/// Only lines that contain "=" (or that the user selected) are recognized,
/// and the recognizer caches lines whose strokes have not changed.
@MainActor
final class PageSession {
    weak var delegate: PageSessionDelegate?

    let notebookID: UUID
    private(set) var model: PageModel
    private(set) var settings: NotebookSettings
    private let repository: DocumentRepository
    private let recognizer: MathInkRecognizer
    private let calculator: PageCalculator
    private(set) var answers: [UUID: AnswerDisplay] = [:]
    /// Explicit Solve results, kept until the expression changes.
    private var solved: [UUID: (text: String, display: AnswerDisplay)] = [:]

    var mathEnabled = true { didSet { if mathEnabled { scheduleRecognition(immediately: true) } else { answers = [:]; delegate?.sessionAnswersChanged(self) } } }

    private var drawing: PKDrawing
    private var generation = 0
    private var recognitionTask: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var dirty = false
    private static let saveQueue = DispatchQueue(label: "inkcalc.save", qos: .utility)
    private(set) var lastRecognitionMilliseconds: Double = 0

    init(notebookID: UUID, content: PageContent, drawing: PKDrawing, settings: NotebookSettings,
         repository: DocumentRepository, recognizer: MathInkRecognizer, outer: EvaluationEnvironment?) {
        self.notebookID = notebookID
        self.model = content.model
        self.drawing = drawing
        self.settings = settings
        self.repository = repository
        self.recognizer = recognizer
        self.calculator = PageCalculator(settings: settings, outer: outer)
        recalculate()
    }

    var currentDrawing: PKDrawing { drawing }

    // MARK: Drawing changes

    func drawingChanged(_ d: PKDrawing) {
        drawing = d
        markDirty()
        scheduleRecognition()
    }

    func scheduleRecognition(immediately: Bool = false) {
        guard mathEnabled, settings.autoCalculate || immediately || model.expressions.contains(where: \.fromSelection) else { return }
        generation += 1
        let gen = generation
        recognitionTask?.cancel()
        let snapshot = drawing
        let existing = model.expressions
        let recognizer = self.recognizer
        let auto = settings.autoCalculate
        recognitionTask = Task { [weak self] in
            if !immediately {
                try? await Task.sleep(nanoseconds: 350_000_000)
                if Task.isCancelled { return }
            }
            let start = DispatchTime.now().uptimeNanoseconds
            let result = await Task.detached(priority: .userInitiated) { () -> [ExpressionRecord] in
                let strokes = StrokeConversion.inkStrokes(snapshot)
                let found = auto ? recognizer.recognize(strokes, includeLinesWithoutEquals: false) : []
                var merged = ExpressionTracker.merge(existing: existing, recognized: found)
                if merged.contains(where: \.fromSelection) {
                    merged = ExpressionTracker.refreshSelections(merged, strokes: strokes, recognizer: recognizer)
                }
                return merged
            }.value
            guard let self, !Task.isCancelled, gen == self.generation else { return }
            self.lastRecognitionMilliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
            self.applyRecognized(result, snapshotIDs: Set(existing.map(\.id)))
        }
    }

    /// Takes stroke-derived fields from the background result and keeps any
    /// changes the user made meanwhile (moved, hid, corrected, added).
    private func applyRecognized(_ result: [ExpressionRecord], snapshotIDs: Set<UUID>) {
        let current = Dictionary(uniqueKeysWithValues: model.expressions.map { ($0.id, $0) })
        var out: [ExpressionRecord] = []
        for var r in result {
            if let cur = current[r.id] {
                r.answerOffsetX = cur.answerOffsetX
                r.answerOffsetY = cur.answerOffsetY
                r.isHidden = cur.isHidden
                if r.strokeKeys == cur.strokeKeys {
                    r.correctedText = cur.correctedText
                    r.confirmed = cur.confirmed
                }
            } else if snapshotIDs.contains(r.id) {
                continue   // deleted by the user meanwhile
            }
            out.append(r)
        }
        // Records added while recognition ran (e.g. a new selection).
        for r in model.expressions where !snapshotIDs.contains(r.id) && !out.contains(where: { $0.id == r.id }) {
            out.append(r)
        }
        if out != model.expressions {
            for r in out {
                if let old = current[r.id], old.effectiveText != r.effectiveText { solved[r.id] = nil }
            }
            model.expressions = out
            markDirty()
        }
        recalculate()
    }

    // MARK: Calculation

    func recalculate() {
        let typed = model.textBoxes.filter(\.isMath).map { ($0.id, $0.text) }
        var displays = calculator.update(records: model.expressions, typedLines: typed)
        for (id, s) in solved {
            if let r = model.expressions.first(where: { $0.id == id }), r.effectiveText == s.text { displays[id] = s.display } else { solved[id] = nil }
        }
        // Remember the last result so a reopened page shows answers at once.
        var changed = false
        for i in model.expressions.indices {
            let t = displays[model.expressions[i].id]?.text
            if model.expressions[i].lastResult != t { model.expressions[i].lastResult = t; changed = true }
        }
        if changed { markDirty() }
        answers = mathEnabled ? displays : [:]
        delegate?.sessionAnswersChanged(self)
    }

    var variableTable: [(name: String, value: String)] {
        calculator.sheet.variableTable().map { ($0.name, $0.value.map { ResultFormatter.format($0, settings.format) } ?? "depends on undefined names") }
    }

    var parseContext: ParseContext { calculator.sheet.parseContext }
    var environment: EvaluationEnvironment { calculator.sheet.environment }

    // MARK: Expression edits (inspector)

    func record(_ id: UUID) -> ExpressionRecord? { model.expressions.first { $0.id == id } }

    func updateRecord(_ id: UUID, _ change: (inout ExpressionRecord) -> Void) {
        guard let i = model.expressions.firstIndex(where: { $0.id == id }) else { return }
        change(&model.expressions[i])
        markDirty()
        recalculate()
    }

    func deleteRecord(_ id: UUID) {
        model.expressions.removeAll { $0.id == id }
        markDirty()
        recalculate()
    }

    func solve(_ id: UUID) {
        guard let r = record(id), let d = calculator.solve(id) else { return }
        solved[id] = (r.effectiveText, d)
        recalculate()
    }

    func addSelection(_ strokes: [InkStroke]) -> Bool {
        guard let e = recognizer.recognizeSelection(strokes) else { return false }
        // Replace an earlier selection over the same strokes.
        let keys = Set(e.strokeKeys)
        model.expressions.removeAll { $0.fromSelection && !Set($0.strokeKeys).isDisjoint(with: keys) }
        model.expressions.append(ExpressionTracker.selectionRecord(e))
        markDirty()
        recalculate()
        return true
    }

    func settingsChanged(_ s: NotebookSettings) {
        settings = s
        calculator.sheet.settings = s.math
        calculator.format = s.format
        recalculate()
    }

    // MARK: Page items

    func mutateModel(_ change: (inout PageModel) -> Void) {
        change(&model)
        markDirty()
        recalculate()
        delegate?.sessionModelChanged(self)
    }

    // MARK: Saving

    private func markDirty() {
        dirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes the page now (also called when the app goes to the background).
    func saveNow(completion: (() -> Void)? = nil) {
        guard dirty else { completion?(); return }
        dirty = false
        saveTask?.cancel()
        let data = drawing.dataRepresentation()
        let model = self.model
        let repo = repository
        let nb = notebookID
        Self.saveQueue.async {
            do {
                try repo.savePage(notebook: nb, model: model, drawing: data)
            } catch {
                NSLog("InkCalc: saving page failed: \(error)")
            }
            DispatchQueue.main.async { completion?() }
        }
    }

    func close() {
        recognitionTask?.cancel()
        saveNow()
    }
}
