import Foundation

/// A scored label for a group of strokes.
public struct SymbolCandidate: Hashable, Sendable {
    public var label: SymbolLabel
    /// Shape similarity in 0...1 (1 = identical to a template).
    public var similarity: Double
    /// Probability among the labels considered, 0...1.
    public var probability: Double
}

/// Classifies one isolated symbol (a group of strokes). Implementations can
/// be swapped: the built-in point-cloud matcher, a Core ML model later.
public protocol SymbolClassifier: Sendable {
    /// Candidates sorted best first.
    func classify(_ strokes: [InkStroke]) -> [SymbolCandidate]
}

/// $P point-cloud classifier over built-in prototypes plus user samples.
public final class PointCloudClassifier: SymbolClassifier, @unchecked Sendable {
    private var templates: [SymbolTemplate]
    private let lock = NSLock()
    /// Distance scale for similarity = exp(-d / scale).
    public var distanceScale: Double = 2.2

    public init(templates: [SymbolTemplate] = BuiltinTemplates.all) {
        self.templates = templates
    }

    /// Adds a user's handwriting sample for a label (personalization).
    public func addUserSample(_ label: SymbolLabel, strokes: [InkStroke]) {
        let raw = strokes.map { $0.points.map { ($0.x, $0.y) } }
        lock.lock(); defer { lock.unlock() }
        templates.append(SymbolTemplate(label: label, strokes: raw, variant: "user-\(templates.count)", isUserSample: true))
    }

    public func removeUserSamples() {
        lock.lock(); defer { lock.unlock() }
        templates.removeAll { $0.isUserSample }
    }

    public var userSampleCount: Int {
        lock.lock(); defer { lock.unlock() }
        return templates.filter(\.isUserSample).count
    }

    public func classify(_ strokes: [InkStroke]) -> [SymbolCandidate] {
        classify(strokes, userSamplesOnly: false)
    }

    public func classify(_ strokes: [InkStroke], userSamplesOnly: Bool) -> [SymbolCandidate] {
        let raw = strokes.map { $0.points.map { ($0.x, $0.y) } }
        let cloud = PointCloud(strokes: raw)
        lock.lock()
        let ts = userSamplesOnly ? templates.filter(\.isUserSample) : templates
        lock.unlock()
        var bestByLabel: [SymbolLabel: Double] = [:]
        for t in ts {
            let diff = abs(t.cloud.strokeCount - cloud.strokeCount)
            if diff > 1 { continue }
            // Aspect prefilter: very different proportions cannot match.
            let aspectRatio = max(t.cloud.aspect, cloud.aspect) / max(1e-6, min(t.cloud.aspect, cloud.aspect))
            if aspectRatio > 6 && !(t.label == .minus || t.label == .d1) { continue }
            let current = bestByLabel[t.label] ?? .infinity
            var d = cloud.distance(to: t.cloud, bestSoFar: current)
            d *= 1 + 0.18 * Double(diff)
            if t.isUserSample { d *= 0.9 }
            if d < current { bestByLabel[t.label] = d }
        }
        let sims = bestByLabel.mapValues { exp(-$0 / distanceScale) }
        // Sharpen relative probabilities: similar shapes get close sims.
        let weights = sims.mapValues { pow($0, 8) }
        let total = max(1e-12, weights.values.reduce(0, +))
        return sims.map { SymbolCandidate(label: $0.key, similarity: $0.value, probability: weights[$0.key]! / total) }
            .sorted { $0.similarity > $1.similarity }
    }
}
