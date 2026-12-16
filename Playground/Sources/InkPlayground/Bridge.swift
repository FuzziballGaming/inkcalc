import Foundation
import InkRecognition
import MathEngine
import NotebookCore

/// State shared across calls from JavaScript. The page loads the network
/// weights itself (no file system in the browser) and passes them in.
enum Playground {
    static var recognizer = MathInkRecognizer(classifier: HybridSymbolClassifier(net: nil))
    static var result: [UInt8] = [0]
    static var degrees = false

    static func run(_ values: UnsafeBufferPointer<Double>) -> String {
        // Input: groups of 4 doubles: stroke index, x, y, t (seconds).
        var byStroke: [Int: [InkPoint]] = [:]
        var i = 0
        while i + 3 < values.count {
            byStroke[Int(values[i]), default: []].append(InkPoint(x: values[i + 1], y: values[i + 2], t: values[i + 3]))
            i += 4
        }
        let strokes = byStroke.keys.sorted().map { k in InkStroke(key: "s\(k)", points: byStroke[k]!, order: k) }
        let start = Date()
        let found = recognizer.recognize(strokes, includeLinesWithoutEquals: true)
        let ms = Date().timeIntervalSince(start) * 1000
        var settings = NotebookSettings()
        settings.math.angleUnit = degrees ? .degrees : .radians
        let records = ExpressionTracker.merge(existing: [], recognized: found)
        let answers = PageCalculator(settings: settings).update(records: records)
        var lines: [[String: Any]] = []
        for r in PageCalculator.readingOrder(records) {
            guard let e = found.first(where: { Set($0.strokeKeys) == Set(r.strokeKeys) }) ?? found.first(where: { $0.text == r.recognizedText }) else { continue }
            var line: [String: Any] = [
                "text": e.text, "confidence": e.confidence,
                "bounds": [e.bounds.x, e.bounds.y, e.bounds.width, e.bounds.height],
                "symbols": e.symbols.map { s -> [String: Any] in
                    ["label": s.label.rawValue, "confidence": s.confidence,
                     "bounds": [s.bounds.x, s.bounds.y, s.bounds.width, s.bounds.height],
                     "alternatives": s.candidates.prefix(4).map { ["label": $0.label.rawValue, "score": $0.similarity] }]
                },
            ]
            if let a = answers[r.id] {
                line["answer"] = ["text": a.text, "kind": a.kind.rawValue, "detail": a.detail, "interpretedAs": a.interpretedAs ?? ""]
            }
            lines.append(line)
        }
        let out: [String: Any] = ["lines": lines, "ms": ms, "network": recognizer.classifier.net != nil]
        let data = (try? JSONSerialization.data(withJSONObject: out)) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

@_cdecl("ink_alloc")
public func inkAlloc(_ bytes: Int32) -> UnsafeMutableRawPointer {
    UnsafeMutableRawPointer.allocate(byteCount: Int(max(bytes, 1)), alignment: 8)
}

@_cdecl("ink_free")
public func inkFree(_ p: UnsafeMutableRawPointer) { p.deallocate() }

/// Loads symbol-net.bin. Returns 1 on success.
@_cdecl("ink_load_net")
public func inkLoadNet(_ p: UnsafeRawPointer, _ length: Int32) -> Int32 {
    let data = Data(bytes: p, count: Int(length))
    guard let net = NeuralSymbolNet(data: data) else { return 0 }
    Playground.recognizer = MathInkRecognizer(classifier: HybridSymbolClassifier(net: net))
    return 1
}

@_cdecl("ink_set_angle_degrees")
public func inkSetAngleDegrees(_ on: Int32) { Playground.degrees = on != 0 }

/// Recognizes `count` doubles of stroke data; returns the byte length of the
/// JSON result, readable at `ink_result_ptr()`.
@_cdecl("ink_recognize")
public func inkRecognize(_ p: UnsafePointer<Double>, _ count: Int32) -> Int32 {
    let json = Playground.run(UnsafeBufferPointer(start: p, count: Int(count)))
    Playground.result = Array(json.utf8)
    return Int32(Playground.result.count)
}

@_cdecl("ink_result_ptr")
public func inkResultPtr() -> UnsafeRawPointer {
    Playground.result.withUnsafeBytes { UnsafeRawPointer($0.baseAddress!) }
}
