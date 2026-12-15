import UIKit
import PencilKit
import InkRecognition
import NotebookCore

/// Exports the current page's handwritten expressions in the `inkeval`
/// dataset format (Documentation/RecognitionDataset.md), so recognition can be
/// measured and tuned on real handwriting. Lines the user corrected or
/// confirmed in the answer inspector are marked `labeled`: their `expected`
/// text is known to be right. Nothing leaves the iPad unless the user shares it.
@MainActor
enum RecognitionSampleExporter {
    struct Sample: Codable {
        var expected: String
        var recognized: String
        var labeled: Bool
        var confidence: Double
        var writer: String?
        var strokes: [[[Double]]]
    }

    struct Export: Codable {
        var format = "inkcalc-recognition-samples"
        var version = 1
        var device: String
        var app: String
        var samples: [Sample]
        /// Every stroke on the page, for checking line grouping and segmentation.
        var pageStrokes: [[[Double]]]
    }

    static func encode(_ s: InkStroke) -> [[Double]] {
        s.points.map { [($0.x * 10).rounded() / 10, ($0.y * 10).rounded() / 10, ($0.t * 1000).rounded() / 1000] }
    }

    static func export(records: [ExpressionRecord], drawing: PKDrawing) throws -> URL {
        let strokes = StrokeConversion.inkStrokes(drawing)
        let byKey = Dictionary(strokes.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let samples: [Sample] = records.compactMap { r in
            guard r.source == .handwriting else { return nil }
            let ink = r.strokeKeys.compactMap { byKey[$0] }.sorted { $0.order < $1.order }
            guard !ink.isEmpty else { return nil }
            return Sample(expected: r.effectiveText, recognized: r.recognizedText,
                          labeled: r.correctedText != nil || r.confirmed,
                          confidence: r.confidence, writer: "owner", strokes: ink.map(encode))
        }
        let info = Bundle.main.infoDictionary
        let export = Export(device: UIDevice.current.model + " iPadOS " + UIDevice.current.systemVersion,
                            app: "\(info?["CFBundleShortVersionString"] ?? "?") (\(info?["CFBundleVersion"] ?? "?"))",
                            samples: samples, pageStrokes: strokes.map(encode))
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let data = try enc.encode(export)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inkcalc-samples-\(stamp).json")
        try data.write(to: url, options: .atomic)
        return url
    }
}
