import Foundation
import InkRecognition

/// Persists the user's handwriting samples (personalization) and loads
/// them into the classifier. Samples never leave the device.
final class UserTemplateStore {
    struct Sample: Codable {
        var label: String
        var strokes: [[[Double]]]
    }

    let url: URL
    private(set) var samples: [Sample] = []

    init(url: URL) {
        self.url = url
        if let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode([Sample].self, from: data) {
            samples = s
        }
    }

    func load(into classifier: HybridSymbolClassifier) {
        classifier.removeUserSamples()
        for s in samples {
            guard let label = SymbolLabel(rawValue: s.label) else { continue }
            let strokes = s.strokes.enumerated().map { i, pts in
                InkStroke(key: "user-\(i)", points: pts.map { InkPoint(x: $0[0], y: $0[1]) }, order: i)
            }
            classifier.addUserSample(label, strokes: strokes)
        }
    }

    func add(_ label: SymbolLabel, strokes: [InkStroke], classifier: HybridSymbolClassifier) {
        samples.append(Sample(label: label.rawValue, strokes: strokes.map { $0.points.map { [$0.x, $0.y] } }))
        classifier.addUserSample(label, strokes: strokes)
        save()
    }

    func count(for label: SymbolLabel) -> Int { samples.filter { $0.label == label.rawValue }.count }

    func removeAll(classifier: HybridSymbolClassifier) {
        samples.removeAll()
        classifier.removeUserSamples()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(samples) { try? data.write(to: url, options: .atomic) }
    }
}
