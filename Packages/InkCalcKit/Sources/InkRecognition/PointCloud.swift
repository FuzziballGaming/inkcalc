import Foundation

/// Point-cloud gesture matching ($P recognizer).
///
/// Reference: R.-D. Vatavu, L. Anthony, J. O. Wobbrock, "Gestures as Point
/// Clouds: A $P Recognizer for User Interface Prototypes", ICMI 2012.
/// $P treats a multi-stroke symbol as an unordered set of points, so it is
/// insensitive to stroke order and direction, which suits handwriting.
/// This is an independent implementation from the published algorithm.
public struct PointCloud: Sendable, Hashable {
    public static let sampleCount = 32
    public var points: [SIMDPoint]
    public var strokeCount: Int
    /// Width / height of the original ink (before normalization).
    public var aspect: Double

    public struct SIMDPoint: Sendable, Hashable {
        public var x: Double
        public var y: Double
        var stroke: Int
    }

    public init(strokes: [[(Double, Double)]]) {
        var raw: [SIMDPoint] = []
        for (i, s) in strokes.enumerated() {
            for p in s { raw.append(SIMDPoint(x: p.0, y: p.1, stroke: i)) }
        }
        strokeCount = strokes.count
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in raw { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let w = max(maxX - minX, 1e-6), h = max(maxY - minY, 1e-6)
        aspect = w / h
        points = PointCloud.normalize(PointCloud.resample(raw, PointCloud.sampleCount))
    }

    static func resample(_ pts: [SIMDPoint], _ n: Int) -> [SIMDPoint] {
        guard pts.count > 1 else { return Array(repeating: pts.first ?? SIMDPoint(x: 0, y: 0, stroke: 0), count: n) }
        var total = 0.0
        for i in 1..<pts.count where pts[i].stroke == pts[i - 1].stroke {
            total += hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y)
        }
        if total < 1e-9 { return Array(repeating: pts[0], count: n) }
        let interval = total / Double(n - 1)
        var d = 0.0
        var out = [pts[0]]
        var src = pts
        var i = 1
        while i < src.count {
            if src[i].stroke == src[i - 1].stroke {
                let seg = hypot(src[i].x - src[i - 1].x, src[i].y - src[i - 1].y)
                if d + seg >= interval && seg > 0 {
                    let t = (interval - d) / seg
                    let q = SIMDPoint(x: src[i - 1].x + t * (src[i].x - src[i - 1].x),
                                      y: src[i - 1].y + t * (src[i].y - src[i - 1].y), stroke: src[i].stroke)
                    out.append(q)
                    src.insert(q, at: i)
                    d = 0
                } else {
                    d += seg
                }
            }
            i += 1
        }
        while out.count < n { out.append(src[src.count - 1]) }
        if out.count > n { out.removeLast(out.count - n) }
        return out
    }

    static func normalize(_ pts: [SIMDPoint]) -> [SIMDPoint] {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for p in pts { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let size = max(maxX - minX, maxY - minY, 1e-9)
        var cx = 0.0, cy = 0.0
        let scaled = pts.map { SIMDPoint(x: ($0.x - minX) / size, y: ($0.y - minY) / size, stroke: $0.stroke) }
        for p in scaled { cx += p.x; cy += p.y }
        cx /= Double(pts.count); cy /= Double(pts.count)
        return scaled.map { SIMDPoint(x: $0.x - cx, y: $0.y - cy, stroke: $0.stroke) }
    }

    /// $P greedy cloud distance (lower is more similar).
    public func distance(to other: PointCloud, bestSoFar: Double = .infinity) -> Double {
        let n = points.count
        let step = max(1, Int(Double(n).squareRoot()))
        var best = bestSoFar
        var i = 0
        while i < n {
            let d1 = PointCloud.cloudDistance(points, other.points, i, best)
            if d1 < best { best = d1 }
            let d2 = PointCloud.cloudDistance(other.points, points, i, best)
            if d2 < best { best = d2 }
            i += step
        }
        return best
    }

    static func cloudDistance(_ a: [SIMDPoint], _ b: [SIMDPoint], _ start: Int, _ cutoff: Double) -> Double {
        let n = a.count
        var matched = [Bool](repeating: false, count: n)
        var sum = 0.0
        var i = start
        var k = 0
        repeat {
            var minD = Double.infinity
            var index = 0
            let ax = a[i].x, ay = a[i].y
            for j in 0..<n where !matched[j] {
                let dx = ax - b[j].x, dy = ay - b[j].y
                let d = dx * dx + dy * dy
                if d < minD { minD = d; index = j }
            }
            matched[index] = true
            let weight = 1 - Double(k) / Double(n)
            sum += weight * minD.squareRoot()
            if sum >= cutoff { return sum }
            i = (i + 1) % n
            k += 1
        } while i != start
        return sum
    }
}
