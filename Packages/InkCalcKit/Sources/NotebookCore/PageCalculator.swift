import Foundation
import MathEngine
import InkRecognition

/// Keeps expression identities stable across re-recognition so an answer
/// never silently moves to a different expression.
public enum ExpressionTracker {
    /// Minimum confidence for showing an answer without asking the user.
    public static let confirmationThreshold = 0.5

    public static func merge(existing: [ExpressionRecord], recognized: [InkExpression]) -> [ExpressionRecord] {
        var out = existing.filter { $0.source == .typed || $0.fromSelection }
        var available = existing.filter { $0.source == .handwriting && !$0.fromSelection }
        for e in recognized where e.containsEquals {
            let keys = Set(e.strokeKeys)
            let eqKeys = Set(e.trailingEquals?.strokeKeys ?? [])
            var bestIndex: Int?
            var bestScore = 0.0
            for (i, r) in available.enumerated() {
                let rk = Set(r.strokeKeys)
                let inter = Double(keys.intersection(rk).count)
                let jaccard = inter / Double(max(1, keys.union(rk).count))
                let sameEquals = !eqKeys.isEmpty && eqKeys.isSubset(of: rk)
                let score = jaccard + (sameEquals ? 0.5 : 0)
                if score > bestScore { bestScore = score; bestIndex = i }
            }
            let anchor = answerAnchor(e)
            if let i = bestIndex, bestScore >= 0.5 {
                var r = available.remove(at: i)
                let strokesUnchanged = Set(r.strokeKeys) == keys
                if !strokesUnchanged {
                    r.correctedText = nil
                    r.confirmed = false
                }
                if r.recognizedText != e.text { r.confirmed = false }
                r.strokeKeys = e.strokeKeys
                r.bounds = e.bounds
                r.anchor = anchor
                r.recognizedText = e.text
                r.confidence = e.confidence
                r.lineHeight = e.lineHeight
                out.append(r)
            } else {
                out.append(ExpressionRecord(source: .handwriting, strokeKeys: e.strokeKeys, bounds: e.bounds,
                                            anchor: anchor, recognizedText: e.text, confidence: e.confidence,
                                            lineHeight: e.lineHeight))
            }
        }
        return out
    }

    /// Updates selection-made records after strokes changed: drops records
    /// whose strokes are all gone and re-reads the others from the strokes
    /// now inside their area (excluding strokes that belong to "=" lines).
    public static func refreshSelections(_ records: [ExpressionRecord], strokes: [InkStroke],
                                         recognizer: HandwritingRecognizer) -> [ExpressionRecord] {
        let current = Set(strokes.map(\.key))
        let claimed = Set(records.filter { !$0.fromSelection }.flatMap(\.strokeKeys))
        return records.compactMap { r in
            guard r.fromSelection else { return r }
            let keys = Set(r.strokeKeys)
            if keys.isSubset(of: current) { return r }
            if keys.isDisjoint(with: current) { return nil }
            let area = r.bounds.insetBy(dx: -0.3 * r.lineHeight, dy: -0.3 * r.lineHeight)
            let inside = strokes.filter { area.intersects($0.bounds) && !claimed.contains($0.key) }
            guard let e = recognizer.recognizeSelection(inside) else { return nil }
            var u = r
            u.strokeKeys = e.strokeKeys
            u.bounds = e.bounds
            u.recognizedText = e.text + "="
            u.correctedText = nil
            u.confirmed = false
            u.confidence = e.confidence
            u.anchor = InkRect(x: e.bounds.maxX + 0.35 * e.lineHeight, y: e.baseline - e.lineHeight, width: e.lineHeight, height: e.lineHeight)
            return u
        }
    }

    /// A record for strokes the user selected and asked to calculate.
    public static func selectionRecord(_ e: InkExpression) -> ExpressionRecord {
        var r = ExpressionRecord(source: .handwriting, strokeKeys: e.strokeKeys, bounds: e.bounds,
                                 anchor: InkRect(x: e.bounds.maxX + 0.35 * e.lineHeight, y: e.baseline - e.lineHeight,
                                                 width: e.lineHeight, height: e.lineHeight),
                                 recognizedText: e.text.hasSuffix("=") ? e.text : e.text + "=",
                                 confidence: e.confidence, lineHeight: e.lineHeight)
        r.fromSelection = true
        return r
    }

    static func answerAnchor(_ e: InkExpression) -> InkRect {
        let h = e.lineHeight
        let x = (e.trailingEquals?.bounds.maxX ?? e.bounds.maxX) + 0.35 * h
        return InkRect(x: x, y: e.baseline - h, width: h, height: h)
    }
}

/// What to draw next to an expression.
public enum AnswerKind: String, Codable, Sendable {
    case exact, approximate, undefined, unsupported, error, needsConfirmation, equation, definition
}

public struct AnswerDisplay: Hashable, Sendable {
    public var expressionID: UUID
    public var kind: AnswerKind
    public var value: FormattedNumber?
    /// Plain text (value text, or a short message for errors).
    public var text: String
    /// Decimal form of an exact fraction.
    public var alternate: String?
    /// Longer explanation for the inspector.
    public var detail: String
    /// The parsed form ("interpreted as").
    public var interpretedAs: String?
}

/// Evaluates every expression on a page through a MathSheet and decides
/// what each one displays.
public final class PageCalculator {
    public let sheet: MathSheet
    public var format: FormatSettings

    public init(settings: NotebookSettings, outer: EvaluationEnvironment? = nil) {
        sheet = MathSheet(settings: settings.math, outer: outer)
        format = settings.format
    }

    /// Reading order: top to bottom by line, then left to right.
    public static func readingOrder(_ records: [ExpressionRecord]) -> [ExpressionRecord] {
        records.sorted { a, b in
            let tol = 0.5 * max(a.lineHeight, b.lineHeight, 1)
            if abs(a.bounds.midY - b.bounds.midY) < tol { return a.bounds.minX < b.bounds.minX }
            return a.bounds.midY < b.bounds.midY
        }
    }

    @discardableResult
    public func update(records: [ExpressionRecord], typedLines: [(UUID, String)] = []) -> [UUID: AnswerDisplay] {
        let ordered = Self.readingOrder(records)
        var lines = ordered.map { SheetLine(id: $0.id, text: $0.effectiveText) }
        lines += typedLines.map { SheetLine(id: $0.0, text: $0.1) }
        sheet.update(lines: lines)
        var out: [UUID: AnswerDisplay] = [:]
        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        for l in lines {
            guard let r = sheet.results[l.id] else { continue }
            out[l.id] = display(for: l.id, result: r, record: byID[l.id])
        }
        return out
    }

    func display(for id: UUID, result r: LineResult, record: ExpressionRecord?) -> AnswerDisplay {
        var d = AnswerDisplay(expressionID: id, kind: .error, value: nil, text: "", alternate: nil,
                              detail: "", interpretedAs: r.interpretedAs)
        let lowConfidence = record.map { $0.source == .handwriting && $0.correctedText == nil && !$0.confirmed &&
            $0.confidence < ExpressionTracker.confirmationThreshold } ?? false

        func setValue(_ v: Value) {
            switch v {
            case .number(let n):
                d.value = ResultFormatter.format(n, format)
                d.text = d.value!.text
                d.alternate = ResultFormatter.decimalAlternative(n, format)
                d.kind = n.isExact ? .exact : .approximate
                d.detail = n.isExact ? "Exact result" : "Approximate (rounded to \(format.significantDigits) significant digits)"
            case .list:
                d.text = ResultFormatter.format(v, format)
                d.kind = .approximate
                d.detail = "List result"
            }
        }

        switch r.outcome {
        case .value(let v):
            setValue(v)
        case .definition(let name, let v, let free):
            if let v = v {
                setValue(v)
                if !r.wantsResult { d.kind = .definition }
                d.detail = "\(name) is defined here. " + d.detail
            } else {
                d.kind = .definition
                d.detail = "\(name) depends on \(free.joined(separator: ", ")), which are not defined. It can be graphed."
            }
        case .functionDefinition(let name, let params):
            d.kind = .definition
            d.detail = "Defines the function \(name)(\(params.joined(separator: ", ")))."
        case .equation(let unknowns):
            d.kind = .equation
            d.text = "Solve"
            d.detail = unknowns.isEmpty ? "An equation. Tap Solve to check it." : "An equation in \(unknowns.joined(separator: ", ")). Tap Solve."
        case .solved(let s):
            d.kind = .exact
            d.text = s.description
        case .shadowed(let name, _):
            d.kind = .definition
            d.detail = "\(name) is defined again further down; that later definition is used."
        case .error(let e):
            d.text = e.isUndefined ? "undefined" : "?"
            d.detail = e.description
            switch e {
            case .divisionByZero, .domain, .indeterminate: d.kind = .undefined
            case .unsupported: d.kind = .unsupported
            default: d.kind = .error
            }
        }
        // Do not present a possibly misread expression's value as certain.
        if lowConfidence && d.kind != .definition {
            d.kind = .needsConfirmation
            d.detail = "Recognition is uncertain. Check that it reads \(record?.effectiveText ?? "") and confirm. " + d.detail
        }
        // Handwriting that failed to parse is most likely misrecognized.
        if case .error(.syntax) = r.outcome, record?.source == .handwriting {
            d.kind = .needsConfirmation
            d.text = "?"
        }
        return d
    }

    public func solve(_ id: UUID) -> AnswerDisplay? {
        do {
            let s = try sheet.solve(lineID: id)
            return AnswerDisplay(expressionID: id, kind: .exact, value: nil, text: s.description, alternate: nil,
                                 detail: "Solved", interpretedAs: sheet.results[id]?.interpretedAs)
        } catch {
            return AnswerDisplay(expressionID: id, kind: .error, value: nil, text: "?", alternate: nil,
                                 detail: MathSheet.mathError(error).description, interpretedAs: nil)
        }
    }
}
