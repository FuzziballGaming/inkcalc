import Foundation

/// A classified symbol: one or more strokes with label hypotheses.
public struct InkSymbol: Hashable, Sendable {
    public var strokeKeys: [String]
    public var bounds: InkRect
    public var candidates: [SymbolCandidate]
    public var label: SymbolLabel
    /// 0...1, combining shape similarity and margin over the runner-up.
    public var confidence: Double

    public init(strokeKeys: [String], bounds: InkRect, candidates: [SymbolCandidate], label: SymbolLabel, confidence: Double) {
        self.strokeKeys = strokeKeys
        self.bounds = bounds
        self.candidates = candidates
        self.label = label
        self.confidence = confidence
    }
}

/// Groups page strokes into text lines.
public enum LineGrouper {
    /// Typical symbol height among strokes (ignores dots and flat strokes).
    public static func typicalHeight(_ strokes: [InkStroke]) -> Double {
        let hs = strokes.map { $0.bounds.height }.filter { $0 > 4 }.sorted()
        guard !hs.isEmpty else { return 24 }
        return max(8, hs[hs.count / 2])
    }

    static func isFlat(_ s: InkStroke, _ h: Double) -> Bool {
        s.bounds.height < 0.3 * h && s.bounds.width > 0.35 * h
    }

    /// Union-find over stroke pairs. Two strokes join when they share a
    /// row (vertical overlap) and are horizontally close, or when one is a flat
    /// bar with the other directly above/below it (fractions).
    public static func group(_ strokes: [InkStroke], typicalHeight h: Double? = nil) -> [[InkStroke]] {
        let n = strokes.count
        guard n > 0 else { return [] }
        let h = h ?? typicalHeight(strokes)
        var parent = Array(0..<n)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        func union(_ a: Int, _ b: Int) { parent[find(a)] = find(b) }

        func rowBox(_ s: InkStroke) -> InkRect {
            var r = s.bounds
            if r.height < 0.6 * h {
                let grow = (0.6 * h - r.height) / 2
                r = InkRect(x: r.x, y: r.y - grow, width: r.width, height: r.height + 2 * grow)
            }
            return r
        }
        let boxes = strokes.map(rowBox)
        let order = (0..<n).sorted { strokes[$0].bounds.minX < strokes[$1].bounds.minX }
        for ii in 0..<n {
            let i = order[ii]
            for jj in (ii + 1)..<n {
                let j = order[jj]
                let a = boxes[i], b = boxes[j]
                let gap = strokes[j].bounds.minX - strokes[i].bounds.maxX
                // Sorted by minX: once j starts far right of i's reach, later ones also do
                // for the row test; fraction test is covered by the bar itself (wide).
                if b.minX > a.maxX + 3 * h && gap > 3 * h { break }
                let vOverlap = a.verticalOverlapRatio(b)
                if vOverlap >= 0.5 && gap <= 2.6 * h { union(i, j); continue }
                // Fraction bars link to what sits right above/below them.
                for (bar, other) in [(i, j), (j, i)] where isFlat(strokes[bar], h) {
                    let br = strokes[bar].bounds, orr = strokes[other].bounds
                    let centered = orr.midX >= br.minX - 0.15 * h && orr.midX <= br.maxX + 0.15 * h
                    let above = br.minY - orr.maxY, below = orr.minY - br.maxY
                    if centered && ((above >= -0.2 * h && above <= 0.9 * h) || (below >= -0.2 * h && below <= 0.9 * h)) {
                        union(bar, other)
                    }
                }
            }
        }
        var groups: [Int: [InkStroke]] = [:]
        for i in 0..<n { groups[find(i), default: []].append(strokes[i]) }
        return groups.values
            .map { $0.sorted { $0.order < $1.order } }
            .sorted { $0.bounds.midY < $1.bounds.midY }
    }
}

/// Splits a line's strokes into symbols and classifies them.
///
/// Considers groupings of up to 4 strokes written consecutively that touch
/// each other, and chooses the segmentation with the lowest total cost by
/// dynamic programming. Cost = shape dissimilarity + a per-symbol constant +
/// a penalty for splitting strokes that overlap (separate symbols rarely
/// overlap; a "+" drawn as two strokes does).
public struct SymbolSegmenter: Sendable {
    public let classifier: SymbolClassifier
    public var maxGroup = 4
    public var symbolCost = 0.25
    public var splitOverlapPenalty = 0.9
    public var touchPenalty = 0.3

    public init(classifier: SymbolClassifier) {
        self.classifier = classifier
    }

    func isDot(_ s: InkStroke, _ h: Double) -> Bool {
        max(s.bounds.width, s.bounds.height) < 0.2 * h
    }

    public func segment(_ strokes: [InkStroke], lineHeight h: Double) -> [InkSymbol] {
        let ss = strokes.sorted { $0.order < $1.order }
        let n = ss.count
        guard n > 0 else { return [] }
        let tol = 0.12 * h
        var best = [Double](repeating: .infinity, count: n + 1)
        var choice = [(Int, InkSymbol?)](repeating: (0, nil), count: n + 1)
        best[0] = 0
        for i in 0..<n {
            guard best[i].isFinite else { continue }
            let penalty: Double = {
                guard i > 0 else { return 0 }
                let a = ss[i - 1].bounds, b = ss[i].bounds
                let inter = a.intersectionArea(b)
                let smaller = max(1e-6, min(a.width * a.height, b.width * b.height))
                // Thin strokes have near-zero area; use crossing of boxes as overlap.
                let crossing = a.horizontalOverlapRatio(b) > 0.5 && a.verticalOverlapRatio(b) > 0.5 ? 0.6 : 0
                // Strokes that touch side by side with the same height (the two
                // arcs of a curly x) are rarely separate symbols.
                let gapX = max(a.minX, b.minX) - min(a.maxX, b.maxX)
                let touching = gapX < 0.04 * h && a.verticalOverlapRatio(b) > 0.7 ? touchPenalty : 0
                return max(splitOverlapPenalty * max(min(1, inter / smaller), crossing), touching)
            }()
            for k in 1...min(maxGroup, n - i) {
                let s = ss[i + k - 1]
                if k > 1 && (isDot(s, h) || isDot(ss[i], h)) { break }
                let group = Array(ss[i..<(i + k)])
                // Strokes of one symbol touch each other (possibly through a
                // later stroke, as with π drawn legs first).
                if k > 1 && !isConnected(group, tol) { continue }
                // Strokes of one symbol share horizontal extent; neighbours side by side do not.
                if k > 1 && !stacksHorizontally(group, h) { continue }
                if k > 1 && group.bounds.width > 2.5 * h && group.bounds.height < 2.5 * h { break }
                let symbol = classify(group, lineHeight: h)
                // x and × have one shape (context decides later), so their scores add up.
                let top = symbol.candidates.first
                let shapeScore = symbol.candidates.filter { c in top.map { Self.equivalent($0.label, c.label) } ?? false }
                    .reduce(0) { $0 + $1.similarity }
                let cost = (1 - min(1, shapeScore)) + symbolCost
                let total = best[i] + cost + penalty
                if total < best[i + k] {
                    best[i + k] = total
                    choice[i + k] = (k, symbol)
                }
            }
        }
        var out: [InkSymbol] = []
        var j = n
        while j > 0 {
            let (k, sym) = choice[j]
            guard let s = sym, k > 0 else { break }
            out.append(s)
            j -= k
        }
        return out.reversed()
    }

    func stacksHorizontally(_ group: [InkStroke], _ h: Double) -> Bool {
        for (i, s) in group.enumerated() {
            let others = group.enumerated().filter { $0.offset != i }.map(\.element).bounds
            let o = min(s.bounds.maxX, others.maxX) - max(s.bounds.minX, others.minX)
            let narrow = min(s.bounds.width, others.width)
            if narrow < 0.15 * h {
                // A thin vertical stroke (π leg, | of "+") must lie within the other's x-range.
                if o < -0.1 * h { return false }
                continue
            }
            if o >= 0.3 * narrow { continue }
            // Curly x: two arcs side by side that touch and share their height.
            if s.bounds.insetBy(dx: -0.15 * h, dy: 0).intersects(others) && s.bounds.verticalOverlapRatio(others) > 0.6 { continue }
            return false
        }
        return true
    }

    func isConnected(_ group: [InkStroke], _ tol: Double) -> Bool {
        var reached: Set<Int> = [0]
        var frontier = [0]
        while let i = frontier.popLast() {
            let grown = group[i].bounds.insetBy(dx: -tol, dy: -tol)
            for j in group.indices where !reached.contains(j) && grown.intersects(group[j].bounds) {
                reached.insert(j)
                frontier.append(j)
            }
        }
        return reached.count == group.count
    }

    func classify(_ group: [InkStroke], lineHeight h: Double) -> InkSymbol {
        let keys = group.map(\.key)
        let bounds = group.bounds
        if group.count == 1, isDot(group[0], h) {
            let c = SymbolCandidate(label: .dot, similarity: 1, probability: 1)
            return InkSymbol(strokeKeys: keys, bounds: bounds, candidates: [c], label: .dot, confidence: 1)
        }
        // Straight flat stroke: a bar ("-", fraction line). $P sees a line in any
        // orientation as similar, so decide orientation geometrically.
        if group.count == 1, let bar = barCandidate(group[0], h) {
            return InkSymbol(strokeKeys: keys, bounds: bounds, candidates: [bar], label: .minus, confidence: bar.similarity)
        }
        var cands = classifier.classify(group)
        if group.count == 1 && LineGrouper.isFlat(group[0], h) == false {
            cands.removeAll { $0.label == .minus }
        }
        guard let top = cands.first else {
            return InkSymbol(strokeKeys: keys, bounds: bounds, candidates: [], label: .minus, confidence: 0)
        }
        let second = cands.dropFirst().first(where: { !Self.equivalent($0.label, top.label) })
        let margin = second.map { top.similarity - $0.similarity } ?? top.similarity
        let confidence = min(1, top.similarity * (0.55 + 4 * max(0, margin)))
        return InkSymbol(strokeKeys: keys, bounds: bounds, candidates: Array(cands.prefix(5)), label: top.label, confidence: confidence)
    }

    /// Labels whose shapes are identical and are resolved by context instead.
    static func equivalent(_ a: SymbolLabel, _ b: SymbolLabel) -> Bool {
        let cross: Set<SymbolLabel> = [.x, .times]
        return a == b || (cross.contains(a) && cross.contains(b))
    }

    func barCandidate(_ s: InkStroke, _ h: Double) -> SymbolCandidate? {
        let b = s.bounds
        guard b.width > 0.3 * h, b.height < 0.25 * b.width else { return nil }
        // Straightness: path length close to the chord.
        guard let first = s.points.first, let last = s.points.last else { return nil }
        let chord = hypot(last.x - first.x, last.y - first.y)
        let straight = chord / max(1e-6, s.length)
        guard straight > 0.85 else { return nil }
        return SymbolCandidate(label: .minus, similarity: min(1, 0.6 + 0.4 * straight), probability: 1)
    }
}
