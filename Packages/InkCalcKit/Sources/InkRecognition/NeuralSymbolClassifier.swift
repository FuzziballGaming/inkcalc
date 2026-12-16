
/// A small convolutional network that classifies one handwritten symbol.
///
/// Trained on real handwriting from Google's MathWriting dataset
/// (CC BY-NC-SA 4.0; see Resources/symbol-net-LICENSE.md and
/// Tools/recognizer-training). Inference is plain Swift so it runs, and is
/// tested, identically on Linux, macOS and iPadOS, with no Core ML or Neural
/// Engine requirement. About 160k weights and 1.2M multiply-adds per symbol.
///
/// Architecture (must match Tools/recognizer-training/train.py):
/// 28×28 raster → conv3×3(16)+ReLU → maxpool2 → conv3×3(32)+ReLU → maxpool2
/// → concat 5 shape features → dense 96 + ReLU → dense (labels + "not a symbol").
public final class NeuralSymbolNet: @unchecked Sendable {
    public static let size = 28
    static let box = 24.0

    /// Output labels; nil for the "not a symbol" class.
    public let labels: [SymbolLabel?]
    let c1w: [Float], c1b: [Float], c2w: [Float], c2b: [Float]
    let f1w: [Float], f1b: [Float], f2w: [Float], f2b: [Float]

    public static let bundled: NeuralSymbolNet? = {
        #if os(WASI) || INKCALC_ESSENTIALS
        return nil  // no bundle here: the playground page passes the weights in
        #else
        guard let url = Bundle.module.url(forResource: "symbol-net", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        return NeuralSymbolNet(data: data)
        #endif
    }()

    public init?(data: Data) {
        var offset = 4  // after the "ICSN" magic
        func u32() -> Int? {
            guard offset + 4 <= data.count else { return nil }
            let v = data[data.startIndex + offset..<data.startIndex + offset + 4].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
            offset += 4
            return Int(UInt32(littleEndian: v))
        }
        func floats() -> [Float]? {
            guard let n = u32(), offset + 4 * n <= data.count else { return nil }
            var out = [Float](repeating: 0, count: n)
            out.withUnsafeMutableBytes { dst in
                data.copyBytes(to: dst, from: data.startIndex + offset..<data.startIndex + offset + 4 * n)
            }
            offset += 4 * n
            return out.map { Float(bitPattern: UInt32(littleEndian: $0.bitPattern)) }
        }
        guard data.count > 8, String(decoding: data.prefix(4), as: UTF8.self) == "ICSN", u32() == 1,
              let ln = u32(), offset + ln <= data.count else { return nil }
        let names = String(decoding: data[data.startIndex + offset..<data.startIndex + offset + ln], as: UTF8.self)
        offset += ln
        labels = names.split(separator: "\n", omittingEmptySubsequences: false).map { SymbolLabel(rawValue: String($0)) }
        guard let a = floats(), let b = floats(), let c = floats(), let d = floats(),
              let e = floats(), let f = floats(), let g = floats(), let h = floats() else { return nil }
        (c1w, c1b, c2w, c2b, f1w, f1b, f2w, f2b) = (a, b, c, d, e, f, g, h)
        let flat = 32 * 7 * 7 + 5
        guard c1w.count == 16 * 9, c1b.count == 16, c2w.count == 32 * 16 * 9, c2b.count == 32,
              f1b.count == 96, f1w.count == 96 * flat, f2b.count == labels.count, f2w.count == labels.count * 96 else { return nil }
    }

    /// Same algorithm as `rasterize` in Tools/recognizer-training/common.py.
    public static func rasterize(_ strokes: [[InkPoint]]) -> [Float] {
        let n = size
        var img = [Float](repeating: 0, count: n * n)
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for s in strokes { for p in s { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) } }
        guard minX.isFinite else { return img }
        let w = maxX - minX, h = maxY - minY, m = max(w, h)
        let sc = m > 1e-6 ? box / m : 1
        let ox = (Double(n) - w * sc) / 2 - minX * sc
        let oy = (Double(n) - h * sc) / 2 - minY * sc
        for s in strokes {
            let pts = s.map { (x: $0.x * sc + ox, y: $0.y * sc + oy) }
            let segs = pts.count > 1 ? Array(zip(pts, pts.dropFirst())) : [(pts[0], pts[0])]
            for (a, b) in segs {
                let x0 = max(0, Int((min(a.x, b.x) - 2).rounded(.down))), x1 = min(n - 1, Int((max(a.x, b.x) + 2).rounded(.up)))
                let y0 = max(0, Int((min(a.y, b.y) - 2).rounded(.down))), y1 = min(n - 1, Int((max(a.y, b.y) + 2).rounded(.up)))
                guard x0 <= x1, y0 <= y1 else { continue }
                let dx = b.x - a.x, dy = b.y - a.y, ll = dx * dx + dy * dy
                for py in y0...y1 {
                    let cy = Double(py) + 0.5
                    for px in x0...x1 {
                        let cx = Double(px) + 0.5
                        var t = ll > 1e-12 ? ((cx - a.x) * dx + (cy - a.y) * dy) / ll : 0
                        t = min(1, max(0, t))
                        let ex = a.x + t * dx - cx, ey = a.y + t * dy - cy
                        let v = Float(1.5 - (ex * ex + ey * ey).squareRoot())
                        if v > img[py * n + px] { img[py * n + px] = min(1, v) }
                    }
                }
            }
        }
        return img
    }

    static func features(_ strokes: [[InkPoint]]) -> [Float] {
        var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
        for s in strokes { for p in s { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) } }
        let w = max(maxX - minX, 1e-6), h = max(maxY - minY, 1e-6)
        let a = Float(max(-3, min(3, log(w / h))) / 3)
        let k = strokes.count
        return [a, k == 1 ? 1 : 0, k == 2 ? 1 : 0, k == 3 ? 1 : 0, k >= 4 ? 1 : 0]
    }

    /// conv 3×3, padding 1, ReLU, then 2×2 max pool.
    private static func convReluPool(_ input: [Float], inC: Int, side: Int, w: [Float], b: [Float], outC: Int) -> [Float] {
        var conv = [Float](repeating: 0, count: outC * side * side)
        input.withUnsafeBufferPointer { inp in
            w.withUnsafeBufferPointer { wp in
                conv.withUnsafeMutableBufferPointer { out in
                    for o in 0..<outC {
                        let ob = o * side * side
                        for i in 0..<side * side { out[ob + i] = b[o] }
                        for c in 0..<inC {
                            let ib = c * side * side
                            let wb = (o * inC + c) * 9
                            for ky in 0..<3 {
                                for kx in 0..<3 {
                                    let wv = wp[wb + ky * 3 + kx]
                                    if wv == 0 { continue }
                                    let yStart = max(0, 1 - ky), yEnd = min(side, side + 1 - ky)
                                    let xStart = max(0, 1 - kx), xEnd = min(side, side + 1 - kx)
                                    for y in yStart..<yEnd {
                                        let srcRow = ib + (y + ky - 1) * side + (kx - 1)
                                        let dstRow = ob + y * side
                                        for x in xStart..<xEnd { out[dstRow + x] += wv * inp[srcRow + x] }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        let half = side / 2
        var pooled = [Float](repeating: 0, count: outC * half * half)
        for o in 0..<outC {
            for y in 0..<half {
                for x in 0..<half {
                    let base = o * side * side + 2 * y * side + 2 * x
                    let m = max(conv[base], conv[base + 1], conv[base + side], conv[base + side + 1])
                    pooled[(o * half + y) * half + x] = max(0, m)
                }
            }
        }
        return pooled
    }

    private static func dense(_ x: [Float], w: [Float], b: [Float], relu: Bool) -> [Float] {
        let n = x.count
        var out = b
        x.withUnsafeBufferPointer { xp in
            w.withUnsafeBufferPointer { wp in
                for o in 0..<b.count {
                    var s: Float = 0
                    let row = o * n
                    for i in 0..<n { s += wp[row + i] * xp[i] }
                    out[o] += s
                    if relu && out[o] < 0 { out[o] = 0 }
                }
            }
        }
        return out
    }

    /// Softmax probabilities, one per entry of `labels`.
    public func predict(_ strokes: [[InkPoint]]) -> [Double] {
        let img = Self.rasterize(strokes)
        let a = Self.convReluPool(img, inC: 1, side: 28, w: c1w, b: c1b, outC: 16)
        let b = Self.convReluPool(a, inC: 16, side: 14, w: c2w, b: c2b, outC: 32)
        let h = Self.dense(b + Self.features(strokes), w: f1w, b: f1b, relu: true)
        let logits = Self.dense(h, w: f2w, b: f2b, relu: false).map(Double.init)
        let m = logits.max() ?? 0
        let e = logits.map { exp($0 - m) }
        let s = e.reduce(0, +)
        return e.map { $0 / s }
    }
}

/// The recognizer's classifier: the neural network for everyone's handwriting,
/// blended with $P matching against the user's own samples (personalization).
/// Falls back to the $P prototypes if the network file is missing.
public final class HybridSymbolClassifier: SymbolClassifier, @unchecked Sendable {
    public let net: NeuralSymbolNet?
    public let pointCloud: PointCloudClassifier
    /// Weight of the user's own samples when they match well.
    public var userWeight = 0.45

    public init(net: NeuralSymbolNet? = NeuralSymbolNet.bundled, pointCloud: PointCloudClassifier = PointCloudClassifier()) {
        self.net = net
        self.pointCloud = pointCloud
    }

    public func addUserSample(_ label: SymbolLabel, strokes: [InkStroke]) { pointCloud.addUserSample(label, strokes: strokes) }
    public func removeUserSamples() { pointCloud.removeUserSamples() }
    public var userSampleCount: Int { pointCloud.userSampleCount }

    public func classify(_ strokes: [InkStroke]) -> [SymbolCandidate] {
        guard let net else { return pointCloud.classify(strokes) }
        let probs = net.predict(strokes.map(\.points))
        var score: [SymbolLabel: Double] = [:]
        for (i, l) in net.labels.enumerated() { if let l { score[l, default: 0] += probs[i] } }
        if pointCloud.userSampleCount > 0 {
            let user = pointCloud.classify(strokes, userSamplesOnly: true)
            if let best = user.first {
                // Trust the user's samples in proportion to how closely they match.
                let w = userWeight * max(0, min(1, (best.similarity - 0.35) / 0.5))
                if w > 0 {
                    let junk = 1 - score.values.reduce(0, +)
                    for l in score.keys { score[l]! *= (1 - w) }
                    for c in user { score[c.label, default: 0] += w * c.probability * (1 - junk) }
                }
            }
        }
        let total = max(1e-12, score.values.reduce(0, +))
        return score.map { SymbolCandidate(label: $0.key, similarity: $0.value, probability: $0.value / total) }
            .sorted { $0.similarity > $1.similarity }
    }
}
