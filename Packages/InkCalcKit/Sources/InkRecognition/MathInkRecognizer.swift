import Foundation

/// A handwritten math expression found on a page.
public struct InkExpression: Hashable, Sendable {
    /// Strokes that make up the expression (including the "=").
    public var strokeKeys: [String]
    public var bounds: InkRect
    /// Linear math text for the parser, e.g. "25×4+10=".
    public var text: String
    public var symbols: [InkSymbol]
    /// Lowest symbol confidence (0...1).
    public var confidence: Double
    /// The "=" written last on the line, if any: the answer goes to its right.
    public var trailingEquals: InkSymbol?
    /// True when the line contains "=" anywhere (assignment, equation or query).
    public var containsEquals: Bool
    /// Typical symbol height on this line, used to size the answer.
    public var lineHeight: Double
    /// Baseline (bottom of digits) used to align the answer.
    public var baseline: Double

    public init(strokeKeys: [String], bounds: InkRect, text: String, symbols: [InkSymbol], confidence: Double,
                trailingEquals: InkSymbol?, containsEquals: Bool, lineHeight: Double, baseline: Double) {
        self.strokeKeys = strokeKeys
        self.bounds = bounds
        self.text = text
        self.symbols = symbols
        self.confidence = confidence
        self.trailingEquals = trailingEquals
        self.containsEquals = containsEquals
        self.lineHeight = lineHeight
        self.baseline = baseline
    }
}

/// Recognition backend interface. The app talks to this protocol so a
/// different backend (e.g. a Core ML model) can replace the built-in one.
public protocol HandwritingRecognizer: AnyObject, Sendable {
    /// Finds math lines among page strokes. Lines without an "=" are skipped
    /// unless `includeLinesWithoutEquals` is true.
    func recognize(_ strokes: [InkStroke], includeLinesWithoutEquals: Bool) -> [InkExpression]
    /// Treats all given strokes as one expression (selection + Calculate).
    func recognizeSelection(_ strokes: [InkStroke]) -> InkExpression?
}

/// Built-in recognizer: line grouping → symbol segmentation ($P templates)
/// → 2-D layout analysis. Results are cached per line so re-recognizing a
/// page after one edit only reclassifies the lines whose strokes changed.
public final class MathInkRecognizer: HandwritingRecognizer, @unchecked Sendable {
    public let classifier: HybridSymbolClassifier
    let segmenter: SymbolSegmenter
    let layout = LayoutAnalyzer()
    private var cache: [String: [InkExpression]] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 300
    private let lock = NSLock()

    public init(classifier: HybridSymbolClassifier = HybridSymbolClassifier()) {
        self.classifier = classifier
        self.segmenter = SymbolSegmenter(classifier: classifier)
    }

    public func clearCache() {
        lock.lock(); defer { lock.unlock() }
        cache.removeAll()
        cacheOrder.removeAll()
    }

    public func recognize(_ strokes: [InkStroke], includeLinesWithoutEquals: Bool = false) -> [InkExpression] {
        let h = LineGrouper.typicalHeight(strokes)
        var out: [InkExpression] = []
        for line in LineGrouper.group(strokes, typicalHeight: h) {
            if !includeLinesWithoutEquals && !mightContainEquals(line, h) { continue }
            let sig = signature(line) + (includeLinesWithoutEquals ? "|all" : "")
            lock.lock()
            let cached = cache[sig]
            lock.unlock()
            if let c = cached { out += c; continue }
            let lineH = LineGrouper.typicalHeight(line)
            let found = recognizeLine(line, lineHeight: lineH).filter { includeLinesWithoutEquals || $0.containsEquals }
            lock.lock()
            cache[sig] = found
            cacheOrder.append(sig)
            if cacheOrder.count > cacheLimit { cache.removeValue(forKey: cacheOrder.removeFirst()) }
            lock.unlock()
            out += found
        }
        return out
    }

    public func recognizeSelection(_ strokes: [InkStroke]) -> InkExpression? {
        guard !strokes.isEmpty else { return nil }
        let h = LineGrouper.typicalHeight(strokes)
        let symbols = segmenter.segment(strokes, lineHeight: h)
        return makeExpression(symbols, h)
    }

    func signature(_ line: [InkStroke]) -> String {
        line.map(\.key).sorted().joined(separator: ",")
    }

    /// Cheap pre-check: two flat strokes stacked like "=".
    func mightContainEquals(_ line: [InkStroke], _ h: Double) -> Bool {
        let flats = line.filter { $0.bounds.height < 0.35 * h && $0.bounds.width > 0.25 * h }
        for i in flats.indices {
            for j in flats.indices where j > i {
                let a = flats[i].bounds, b = flats[j].bounds
                let gap = max(a.minY, b.minY) - min(a.maxY, b.maxY)
                if a.horizontalOverlapRatio(b) > 0.5 && gap < 0.8 * h { return true }
            }
        }
        return false
    }

    func recognizeLine(_ line: [InkStroke], lineHeight h: Double) -> [InkExpression] {
        let symbols = segmenter.segment(line, lineHeight: h)
        // Split on large horizontal gaps: separate expressions on one line.
        let sorted = symbols.sorted { $0.bounds.minX < $1.bounds.minX }
        var segments: [[InkSymbol]] = []
        var current: [InkSymbol] = []
        var right = -Double.infinity
        for s in sorted {
            if !current.isEmpty && s.bounds.minX - right > 2.2 * h {
                segments.append(current)
                current = []
            }
            current.append(s)
            right = max(right, s.bounds.maxX)
        }
        if !current.isEmpty { segments.append(current) }
        return segments.compactMap { makeExpression($0, h) }
    }

    func makeExpression(_ symbols: [InkSymbol], _ h: Double) -> InkExpression? {
        guard !symbols.isEmpty else { return nil }
        let items = layout.items(symbols, h)
        let text = items.map(\.text).joined()
        let flat = items.flatMap(\.symbols)
        let equalsItem = items.last.flatMap { $0.label == .equals ? $0.symbols.first : nil }
        let containsEquals = items.contains { $0.label == .equals }
        let digitBottoms = flat.filter { $0.label.isDigit }.map(\.bounds.maxY).sorted()
        let baseline = digitBottoms.isEmpty ? flat.map(\.bounds).reduce(InkRect.null) { $0.union($1) }.maxY
            : digitBottoms[digitBottoms.count / 2]
        let digitHeights = flat.filter { $0.label.isDigit }.map(\.bounds.height).sorted()
        let lineHeight = digitHeights.isEmpty ? h : digitHeights[digitHeights.count / 2]
        return InkExpression(strokeKeys: flat.flatMap(\.strokeKeys),
                             bounds: flat.map(\.bounds).reduce(InkRect.null) { $0.union($1) },
                             text: text,
                             symbols: flat,
                             confidence: flat.map(\.confidence).min() ?? 0,
                             trailingEquals: equalsItem,
                             containsEquals: containsEquals,
                             lineHeight: lineHeight,
                             baseline: baseline)
    }
}
