import Foundation

/// A sampled pen point in page coordinates (points, y grows downward).
public struct InkPoint: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    /// Seconds since the stroke started.
    public var t: Double
    /// Normalized pen force (1 = nominal); 0 when unknown.
    public var force: Double

    public init(x: Double, y: Double, t: Double = 0, force: Double = 0) {
        self.x = x; self.y = y; self.t = t; self.force = force
    }
}

/// An axis-aligned rectangle (page coordinates).
public struct InkRect: Hashable, Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public static let null = InkRect(x: .infinity, y: .infinity, width: 0, height: 0)

    public var isNull: Bool { x == .infinity }
    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }

    public func union(_ r: InkRect) -> InkRect {
        if isNull { return r }
        if r.isNull { return self }
        let x0 = min(minX, r.minX), y0 = min(minY, r.minY)
        return InkRect(x: x0, y: y0, width: max(maxX, r.maxX) - x0, height: max(maxY, r.maxY) - y0)
    }

    public func insetBy(dx: Double, dy: Double) -> InkRect {
        InkRect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy)
    }

    public func intersects(_ r: InkRect) -> Bool {
        !(isNull || r.isNull) && minX <= r.maxX && r.minX <= maxX && minY <= r.maxY && r.minY <= maxY
    }

    public func intersectionArea(_ r: InkRect) -> Double {
        let w = min(maxX, r.maxX) - max(minX, r.minX)
        let h = min(maxY, r.maxY) - max(minY, r.minY)
        return w > 0 && h > 0 ? w * h : 0
    }

    /// Overlap of x-ranges divided by the narrower width.
    public func horizontalOverlapRatio(_ r: InkRect) -> Double {
        let o = min(maxX, r.maxX) - max(minX, r.minX)
        let w = max(1e-9, min(width, r.width))
        return max(0, o) / w
    }

    /// Overlap of y-ranges divided by the shorter height.
    public func verticalOverlapRatio(_ r: InkRect) -> Double {
        let o = min(maxY, r.maxY) - max(minY, r.minY)
        let h = max(1e-9, min(height, r.height))
        return max(0, o) / h
    }

    public func iou(_ r: InkRect) -> Double {
        let i = intersectionArea(r)
        let u = width * height + r.width * r.height - i
        return u > 0 ? i / u : 0
    }
}

/// A pen stroke. `key` identifies the stroke across edits; the app derives it
/// from PencilKit stroke data (creation date + geometry) because PKStroke has
/// no identifier.
public struct InkStroke: Hashable, Sendable {
    public var key: String
    public var points: [InkPoint]
    public let bounds: InkRect
    /// Order the stroke was written in (monotonic within a page).
    public var order: Int

    public init(key: String, points: [InkPoint], order: Int) {
        self.key = key
        self.points = points
        self.order = order
        var r = InkRect.null
        for p in points { r = r.union(InkRect(x: p.x, y: p.y, width: 0, height: 0)) }
        bounds = r
    }

    public var length: Double {
        var l = 0.0
        for i in 1..<max(1, points.count) {
            l += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        return l
    }
}

extension Array where Element == InkStroke {
    public var bounds: InkRect { reduce(InkRect.null) { $0.union($1.bounds) } }
}
