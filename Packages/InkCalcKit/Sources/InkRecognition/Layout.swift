import Foundation

/// Turns classified symbols of one line into linear math text, using their
/// 2-D arrangement: fraction bars, radicals, exponents, "=" built from two
/// bars, decimal points versus multiplication dots, and the letter x
/// versus the × sign.
public struct LayoutAnalyzer: Sendable {
    public init() {}

    struct Item {
        var bounds: InkRect
        var text: String
        var symbols: [InkSymbol]
        var label: SymbolLabel?      // nil for structures (fraction, radical)
        var isStructure: Bool { label == nil }

        var endsOperand: Bool {
            guard let l = label else { return true }
            return l.isOperand || l == .rparen
        }
        var startsOperand: Bool {
            guard let l = label else { return true }
            return l.isOperand || l == .lparen || l == .sqrt
        }
    }

    public func linearize(_ symbols: [InkSymbol], lineHeight h: Double) -> String {
        items(symbols, h).map(\.text).joined()
    }

    func items(_ input: [InkSymbol], _ h: Double) -> [Item] {
        var syms = input
        syms = mergeEquals(syms, h)
        var items: [Item] = []

        // Fractions, outermost (widest bar) first.
        var consumed = Set<Int>()
        let bars = syms.indices.filter { syms[$0].label == .minus }.sorted { syms[$0].bounds.width > syms[$1].bounds.width }
        for b in bars where !consumed.contains(b) {
            let bar = syms[b].bounds
            var above: [Int] = [], below: [Int] = []
            for i in syms.indices where i != b && !consumed.contains(i) {
                let r = syms[i].bounds
                guard r.midX >= bar.minX - 0.1 * h, r.midX <= bar.maxX + 0.1 * h else { continue }
                if r.maxY <= bar.midY + 0.15 * h && bar.minY - r.maxY < 1.4 * h && r.midY < bar.midY { above.append(i) }
                else if r.minY >= bar.midY - 0.15 * h && r.minY - bar.maxY < 1.4 * h && r.midY > bar.midY { below.append(i) }
            }
            // Require the bar to span its numerator and denominator (a minus sign is short).
            guard !above.isEmpty, !below.isEmpty else { continue }
            let num = above.map { syms[$0] }, den = below.map { syms[$0] }
            let spanNeeded = max(num.map(\.bounds).reduce(InkRect.null) { $0.union($1) }.width,
                                 den.map(\.bounds).reduce(InkRect.null) { $0.union($1) }.width)
            guard bar.width >= 0.6 * spanNeeded else { continue }
            let numText = linearize(num, lineHeight: h), denText = linearize(den, lineHeight: h)
            consumed.insert(b)
            above.forEach { consumed.insert($0) }
            below.forEach { consumed.insert($0) }
            let all = [syms[b]] + num + den
            items.append(Item(bounds: all.map(\.bounds).reduce(InkRect.null) { $0.union($1) },
                              text: "((\(numText))/(\(denText)))", symbols: all, label: nil))
        }

        // Radicals with a top bar cover their radicand.
        for r in syms.indices where syms[r].label == .sqrt && !consumed.contains(r) {
            let rb = syms[r].bounds
            guard rb.width > 0.9 * rb.height else { continue }   // check-mark only: radicand follows
            let startX = rb.minX + 0.35 * rb.height
            var inside: [Int] = []
            for i in syms.indices where i != r && !consumed.contains(i) {
                let s = syms[i].bounds
                if s.midX > startX && s.midX < rb.maxX + 0.1 * h && s.midY > rb.minY && s.midY < rb.maxY + 0.2 * h {
                    inside.append(i)
                }
            }
            // Fractions already turned into items can also sit under a radical.
            var innerItems: [Item] = []
            items.removeAll { it in
                let s = it.bounds
                if s.midX > startX && s.midX < rb.maxX + 0.1 * h && s.midY > rb.minY && s.midY < rb.maxY + 0.2 * h {
                    innerItems.append(it); return true
                }
                return false
            }
            consumed.insert(r)
            inside.forEach { consumed.insert($0) }
            let innerSyms = inside.map { syms[$0] }
            let sub = (self.items(innerSyms, h) + innerItems).sorted { $0.bounds.minX < $1.bounds.minX }
            let text = sub.isEmpty ? "√" : "√(" + assemble(sub, h) + ")"
            let all = [syms[r]] + innerSyms + innerItems.flatMap(\.symbols)
            items.append(Item(bounds: all.map(\.bounds).reduce(InkRect.null) { $0.union($1) },
                              text: text, symbols: all, label: sub.isEmpty ? .sqrt : nil))
        }

        for i in syms.indices where !consumed.contains(i) {
            items.append(Item(bounds: syms[i].bounds, text: syms[i].label.rawValue, symbols: [syms[i]], label: syms[i].label))
        }
        items.sort { $0.bounds.minX < $1.bounds.minX }
        return resolveContext(items, h)
    }

    /// Two stacked bars of similar length become "=", bar with dots above and below becomes "÷".
    func mergeEquals(_ syms: [InkSymbol], _ h: Double) -> [InkSymbol] {
        var out = syms
        var used = Set<Int>()
        var merged: [InkSymbol] = []
        let bars = out.indices.filter { out[$0].label == .minus }
        for i in bars where !used.contains(i) {
            for j in bars where j != i && !used.contains(j) && !used.contains(i) {
                let a = out[i].bounds, b = out[j].bounds
                let (top, bottom) = a.midY < b.midY ? (a, b) : (b, a)
                let gap = bottom.minY - top.maxY
                let lenRatio = min(a.width, b.width) / max(a.width, b.width)
                guard a.horizontalOverlapRatio(b) > 0.4, lenRatio > 0.35, gap > -0.05 * h, gap < 0.9 * h,
                      max(a.width, b.width) < 3 * h else { continue }
                // Nothing else between them (a fraction numerator would sit between).
                let between = out.indices.contains { k in
                    k != i && k != j && out[k].bounds.midY > top.maxY && out[k].bounds.midY < bottom.minY &&
                        out[k].bounds.midX > min(a.minX, b.minX) && out[k].bounds.midX < max(a.maxX, b.maxX)
                }
                if between { continue }
                used.insert(i); used.insert(j)
                let conf = min(out[i].confidence, out[j].confidence)
                merged.append(InkSymbol(strokeKeys: out[i].strokeKeys + out[j].strokeKeys, bounds: a.union(b),
                                        candidates: [SymbolCandidate(label: .equals, similarity: conf, probability: 1)],
                                        label: .equals, confidence: conf))
            }
        }
        // ÷ : a bar with a dot centered above and below.
        let dots = out.indices.filter { out[$0].label == .dot && !used.contains($0) }
        for i in bars where !used.contains(i) {
            let bar = out[i].bounds
            let near = dots.filter { d in
                !used.contains(d) && out[d].bounds.midX > bar.minX && out[d].bounds.midX < bar.maxX &&
                    abs(out[d].bounds.midY - bar.midY) < 0.8 * h
            }
            let up = near.first { out[$0].bounds.midY < bar.midY }
            let down = near.first { out[$0].bounds.midY > bar.midY }
            if let u = up, let d = down, bar.width < 1.5 * h {
                used.formUnion([i, u, d])
                let conf = out[i].confidence
                merged.append(InkSymbol(strokeKeys: out[i].strokeKeys + out[u].strokeKeys + out[d].strokeKeys,
                                        bounds: bar.union(out[u].bounds).union(out[d].bounds),
                                        candidates: [SymbolCandidate(label: .divide, similarity: conf, probability: 1)],
                                        label: .divide, confidence: conf))
            }
        }
        out = out.indices.filter { !used.contains($0) }.map { out[$0] } + merged
        return out
    }

    /// Superscripts, decimal points vs multiplication dots, x vs ×.
    func resolveContext(_ items: [Item], _ h: Double) -> [Item] {
        var out: [Item] = []
        var i = 0
        while i < items.count {
            var it = items[i]
            if it.label == .x || it.label == .times {
                let prev = out.last
                let next = i + 1 < items.count ? items[i + 1] : nil
                let prevNumeric = prev.map { $0.label?.isDigit == true || $0.label == .rparen || $0.label == .dot || $0.isStructure } ?? false
                let nextNumeric = next.map { $0.label?.isDigit == true || $0.label == .lparen || $0.label == .sqrt || $0.label == .pi || $0.isStructure } ?? false
                let isTimes = prevNumeric && nextNumeric
                it.label = isTimes ? .times : .x
                it.text = isTimes ? "×" : "x"
            }
            if it.label == .dot {
                let ref = out.last(where: { $0.label?.isDigit == true }) ?? (i + 1 < items.count ? items[i + 1] : nil)
                if let r = ref?.bounds, it.bounds.midY < r.minY + 0.62 * r.height {
                    it.text = "×"   // raised dot: multiplication
                } else {
                    it.text = "."
                }
            }
            // Exponent: items raised relative to the operand before them.
            if let base = out.last, base.endsOperand, isRaised(it, over: base, h),
               // An operator only starts an exponent (x^-1) when it sits near the
               // top of the base and an operand follows it, also raised. A minus
               // at mid-height after "x" is subtraction.
               !Self.isOperator(it.label) || (it.bounds.maxY < base.bounds.minY + 0.3 * max(base.bounds.height, 0.7 * h) &&
                    i + 1 < items.count && !Self.isOperator(items[i + 1].label) && isRaised(items[i + 1], over: base, h)) {
                var group = [it]
                var j = i + 1
                while j < items.count, isRaised(items[j], over: base, h),
                      items[j].bounds.minX - group.last!.bounds.maxX < 0.8 * h {
                    group.append(items[j])
                    j += 1
                }
                let inner = resolveContext(group, h).map(\.text).joined()
                var merged = base
                merged.text = base.text + "^(" + inner + ")"
                merged.bounds = group.reduce(base.bounds) { $0.union($1.bounds) }
                merged.symbols += group.flatMap(\.symbols)
                out[out.count - 1] = merged
                i = j
                continue
            }
            out.append(it)
            i += 1
        }
        return out
    }

    static func isOperator(_ l: SymbolLabel?) -> Bool {
        guard let l else { return false }
        return [.plus, .minus, .times, .divide, .slash, .equals].contains(l)
    }

    func isRaised(_ it: Item, over base: Item, _ h: Double) -> Bool {
        guard it.label != .equals, it.label != .minus || it.bounds.width < 0.5 * h else { return false }
        let b = base.bounds
        let refHeight = max(b.height, 0.7 * h)
        let baseline = b.maxY
        // Bottom of the candidate clearly above the base's middle, and smaller.
        return it.bounds.maxY < baseline - 0.45 * refHeight &&
            it.bounds.height < 0.9 * refHeight &&
            it.bounds.minX >= b.maxX - 0.25 * h &&
            it.bounds.minX - b.maxX < 1.0 * h
    }

    func assemble(_ items: [Item], _ h: Double) -> String { resolveContext(items, h).map(\.text).joined() }
}
