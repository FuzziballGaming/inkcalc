import Foundation
import InkRecognition

// Evaluation harness for the handwriting recognizer.
//
//   swift run inkeval synthetic [count] [distortion]
//       Symbol and expression accuracy on SYNTHETIC ink (generated from the
//       built-in prototypes). Optimistic by construction; not a real-handwriting result.
//   swift run inkeval dataset <file.json>
//       Accuracy on a recorded dataset (see Documentation/RecognitionDataset.md).

func timeIt<T>(_ f: () -> T) -> (T, Double) {
    let start = DispatchTime.now().uptimeNanoseconds
    let r = f()
    return (r, Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6)
}

struct DatasetSample: Codable {
    var expected: String
    var strokes: [[[Double]]]   // strokes → points → [x, y, t?]
    var writer: String?
    /// From the app's "Export Handwriting Samples": false when the user did not
    /// correct or confirm the line, so `expected` is only the recognizer's guess.
    var labeled: Bool?
}

/// The app's export wraps samples with device and page information.
struct AppExport: Codable { var samples: [DatasetSample] }

func loadSamples(_ data: Data) throws -> [DatasetSample] {
    if let plain = try? JSONDecoder().decode([DatasetSample].self, from: data) { return plain }
    return try JSONDecoder().decode(AppExport.self, from: data).samples
}

let args = CommandLine.arguments
let mode = args.count > 1 ? args[1] : "synthetic"
let recognizer = MathInkRecognizer()

if mode == "dataset", args.count > 2 {
    let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    let all = try loadSamples(data)
    let samples = all.filter { $0.labeled != false }
    if samples.count < all.count { print("skipping \(all.count - samples.count) unlabeled samples") }
    var correct = 0
    var times: [Double] = []
    for (i, s) in samples.enumerated() {
        let strokes = s.strokes.enumerated().map { (k, pts) in
            InkStroke(key: "\(i)-\(k)", points: pts.map { InkPoint(x: $0[0], y: $0[1], t: $0.count > 2 ? $0[2] : 0) }, order: k)
        }
        recognizer.clearCache()
        let (r, ms) = timeIt { recognizer.recognizeSelection(strokes) }
        times.append(ms)
        if r?.text == s.expected { correct += 1 } else { print("MISS expected \(s.expected) got \(r?.text ?? "nil")") }
    }
    times.sort()
    print("dataset samples: \(samples.count)  expression accuracy: \(Double(correct) / Double(max(1, samples.count)))")
    print("latency ms (this machine, not an iPad): median \(times[times.count / 2])")
    exit(0)
}

// Real handwriting: isolated symbols from Google's MathWriting dataset
// (CC BY-NC-SA 4.0, not shipped with the app). Evaluates the classifier on a
// held-out part, with built-in prototypes only and with K dataset templates
// per class added. MathWriting has no writer IDs, so held-out symbols may come
// from writers also present in the template part.
//   inkeval mathwriting <symbols-dir> [K]
let mwLabels: [String: SymbolLabel] = {
    var m: [String: SymbolLabel] = [:]
    for l in SymbolLabel.allCases where l != .caret { m[l.rawValue] = l }
    m["\\times"] = .times; m["\\div"] = .divide; m["\\pi"] = .pi; m["\\sqrt"] = .sqrt
    return m
}()

func parseInkML(_ text: String) -> (label: String, strokes: [[InkPoint]])? {
    guard let lr = text.range(of: "type=\"label\">"), let le = text.range(of: "</annotation>", range: lr.upperBound..<text.endIndex) else { return nil }
    let label = String(text[lr.upperBound..<le.lowerBound]).replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&lt;", with: "<")
    var strokes: [[InkPoint]] = []
    var rest = text[...]
    while let a = rest.range(of: "<trace id="), let b = rest.range(of: ">", range: a.upperBound..<rest.endIndex),
          let c = rest.range(of: "</trace>", range: b.upperBound..<rest.endIndex) {
        let pts = rest[b.upperBound..<c.lowerBound].split(separator: ",").compactMap { p -> InkPoint? in
            let v = p.split(separator: " ").compactMap { Double($0) }
            return v.count >= 2 ? InkPoint(x: v[0], y: v[1], t: v.count > 2 ? v[2] / 1000 : 0) : nil
        }
        if !pts.isEmpty { strokes.append(pts) }
        rest = rest[c.upperBound...]
    }
    return (label, strokes)
}

if mode == "mathwriting", args.count > 2 {
    let dir = URL(fileURLWithPath: args[2])
    let k = args.count > 3 ? Int(args[3]) ?? 10 : 10
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "inkml" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    var byLabel: [SymbolLabel: [[InkStroke]]] = [:]
    for f in files {
        guard let t = try? String(contentsOf: f, encoding: .utf8), let (raw, pts) = parseInkML(t), let label = mwLabels[raw] else { continue }
        byLabel[label, default: []].append(pts.enumerated().map { InkStroke(key: "\(f.lastPathComponent)-\($0.offset)", points: $0.element, order: $0.offset) })
    }
    print("MathWriting symbols loaded:", byLabel.map { "\($0.key.rawValue):\($0.value.count)" }.sorted().joined(separator: " "))
    var templ: [SymbolLabel: [[InkStroke]]] = [:], test: [SymbolLabel: [[InkStroke]]] = [:]
    for (l, v) in byLabel { let n = min(k, v.count / 2); templ[l] = Array(v.prefix(n)); test[l] = Array(v.dropFirst(n)) }
    func run(_ c: SymbolClassifier, _ name: String) {
        var ok = 0, total = 0, top3 = 0
        var conf: [String: Int] = [:]
        for (l, v) in test { for s in v {
            let cands = c.classify(s)
            total += 1
            if cands.first?.label == l || (l == .times && cands.first?.label == .x) { ok += 1 } else { conf["\(l.rawValue)→\(cands.first?.label.rawValue ?? "nil")", default: 0] += 1 }
            if cands.prefix(3).contains(where: { $0.label == l }) { top3 += 1 }
        } }
        print("\(name): top-1 \(ok)/\(total) (\(String(format: "%.1f", 100.0 * Double(ok) / Double(max(1, total))))%), top-3 \(top3)/\(total)")
        print("  confusions:", conf.sorted { $0.value > $1.value }.prefix(10).map { "\($0.key)×\($0.value)" }.joined(separator: " "))
    }
    if args.contains("-debug"), let s2 = test[.d2]?.first {
        print("2 sample: strokes \(s2.count) points \(s2.map(\.points.count))")
        print("first pts", s2[0].points.prefix(5).map { "(\($0.x),\($0.y))" })
        let cl = PointCloud(strokes: s2.map { $0.points.map { ($0.x, $0.y) } })
        print("cloud", cl.points.prefix(32).map { String(format: "(%.2f,%.2f)", $0.x, $0.y) }.joined())
        for c in PointCloudClassifier().classify(s2).prefix(5) { print(c.label.rawValue, c.similarity) }
    }
    run(PointCloudClassifier(), "built-in prototypes only")
    print("bundled net loaded:", NeuralSymbolNet.bundled != nil)
    run(HybridSymbolClassifier(), "neural network (bundled)")
    let withData = PointCloudClassifier()
    for (l, v) in templ { for s in v { withData.addUserSample(l, strokes: s) } }
    run(withData, "built-in + \(k) MathWriting templates per class")
    exit(0)
}

// Whole expressions from MathWriting's valid/test splits whose labels use
// only symbols InkCalc knows, through the full recognizer.
//   inkeval mwexpr <dir> [limit] [-v]
if mode == "mwexpr", args.count > 2 {
    let dir = URL(fileURLWithPath: args[2])
    let limit = args.count > 3 ? Int(args[3]) ?? 500 : 500
    let tokenMap = ["\\times": "×", "\\div": "÷", "\\pi": "π"]
    func flatLabel(_ raw: String) -> String? {
        var out = "", rest = Substring(raw.replacingOccurrences(of: " ", with: ""))
        while !rest.isEmpty {
            if let (k, v) = tokenMap.first(where: { rest.hasPrefix($0.key) }) { out += v; rest = rest.dropFirst(k.count); continue }
            guard let c = rest.first, "0123456789+-=().xyzabc".contains(c) else { return nil }
            out.append(c); rest = rest.dropFirst()
        }
        return out.isEmpty ? nil : out
    }
    let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "inkml" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    var total = 0, correct = 0, symTotal = 0, symCorrect = 0
    var times: [Double] = []
    for f in files where total < limit {
        guard let t = try? String(contentsOf: f, encoding: .utf8) else { continue }
        let norm = t.range(of: "type=\"normalizedLabel\">").flatMap { r in t.range(of: "</annotation>", range: r.upperBound..<t.endIndex).map { String(t[r.upperBound..<$0.lowerBound]) } }
        guard let raw = norm, let expected = flatLabel(raw), expected.count >= 2, let (_, pts) = parseInkML(t) else { continue }
        let strokes = pts.enumerated().map { InkStroke(key: "\(f.lastPathComponent)-\($0.offset)", points: $0.element, order: $0.offset) }
        recognizer.clearCache()
        let (r, ms) = timeIt { recognizer.recognizeSelection(strokes) }
        times.append(ms)
        total += 1
        let got = r?.text ?? ""
        if got == expected { correct += 1 } else if args.contains("-v") { print("  \(expected)  →  \(got)") }
        // Symbol-level: position-wise matches when lengths agree.
        symTotal += expected.count
        if got.count == expected.count { symCorrect += zip(got, expected).filter { $0 == $1 }.count }
    }
    times.sort()
    print("MathWriting expressions (real handwriting, other writers): \(correct)/\(total) exactly right (\(String(format: "%.1f", 100.0 * Double(correct) / Double(max(1, total))))%)")
    print("symbols right where the length matched: \(symCorrect)/\(symTotal)")
    if !times.isEmpty { print("latency ms on this machine (not an iPad): median \(String(format: "%.1f", times[times.count / 2])), p90 \(String(format: "%.1f", times[times.count * 9 / 10]))") }
    exit(0)
}

let count = args.count > 2 ? Int(args[2]) ?? 200 : 200
let distortion = args.count > 3 ? Double(args[3]) ?? 1 : 1
let alphabet = Array("0123456789+-×()xyzabcπ")
var symbolTotal = 0, symbolCorrect = 0
var confusion: [String: Int] = [:]
var rng = SeededRandom(seed: 42)
// Isolated symbols.
for i in 0..<count {
    let ch = alphabet[Int(rng.next() % UInt64(alphabet.count))]
    var ink = SyntheticInk(seed: UInt64(i + 1000), distortion: distortion)
    ink.write(String(ch))
    let h = 40.0
    let seg = SymbolSegmenter(classifier: recognizer.classifier)
    let syms = seg.segment(ink.strokes, lineHeight: h)
    symbolTotal += 1
    let got = syms.count == 1 ? syms[0].label.rawValue : syms.map(\.label.rawValue).joined()
    let ok = got == String(ch) || (ch == "×" && got == "x") || (ch == "x" && got == "×")
    if ok { symbolCorrect += 1 } else { confusion["\(ch)→\(got)", default: 0] += 1 }
}
// Expressions.
let exprs = ["25×4+10=", "3+4=", "12-7=", "(2+3)×4=", "9×9=", "100-1=", "2x+1=", "7×(8-5)=", "45+55=", "6-2×3="]
var exprCorrect = 0, exprTotal = 0
var times: [Double] = []
for i in 0..<count {
    let e = exprs[i % exprs.count]
    var ink = SyntheticInk(seed: UInt64(i + 5000), distortion: distortion)
    ink.write(e)
    recognizer.clearCache()
    let (r, ms) = timeIt { recognizer.recognize(ink.strokes) }
    times.append(ms)
    exprTotal += 1
    if r.first?.text == e { exprCorrect += 1 } else if CommandLine.arguments.contains("-v") { print("  miss \(e) → \(r.map(\.text))") }
}
times.sort()
print("SYNTHETIC ink (prototype-derived, distortion \(distortion)) — not real handwriting")
print("isolated symbol accuracy: \(symbolCorrect)/\(symbolTotal)")
print("expression accuracy:      \(exprCorrect)/\(exprTotal)")
print("latency ms on this machine (x86 container, not A9X): median \(String(format: "%.1f", times[times.count / 2])), p90 \(String(format: "%.1f", times[times.count * 9 / 10]))")
print("top confusions:", confusion.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key)×\($0.value)" }.joined(separator: "  "))
