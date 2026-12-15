// Arbitrary-precision signed integer used by exact rational arithmetic.
//
// Deliberately small: sign-magnitude with little-endian UInt32 limbs,
// schoolbook multiplication, bitwise long division and binary GCD.
// Values used in schoolwork are small; Rational caps operand size
// (see Rational.maxBits) and falls back to floating point beyond it, so
// the quadratic algorithms here never see huge inputs.

public struct BigInt: Hashable, Comparable, CustomStringConvertible, Sendable {
    /// Magnitude limbs, least significant first. Never has trailing zero limbs.
    fileprivate(set) var mag: [UInt32]
    /// True for negative values. Always false for zero.
    fileprivate(set) var negative: Bool

    public static let zero = BigInt(0)
    public static let one = BigInt(1)

    public init(_ v: Int) {
        negative = v < 0
        var m = v.magnitude
        mag = []
        while m != 0 {
            mag.append(UInt32(truncatingIfNeeded: m))
            m >>= 32
        }
    }

    fileprivate init(mag: [UInt32], negative: Bool) {
        var m = mag
        while let last = m.last, last == 0 { m.removeLast() }
        self.mag = m
        self.negative = m.isEmpty ? false : negative
    }

    /// Parses an optionally signed decimal integer.
    public init?(_ text: String) {
        var s = Substring(text)
        var neg = false
        if s.first == "-" { neg = true; s = s.dropFirst() } else if s.first == "+" { s = s.dropFirst() }
        guard !s.isEmpty else { return nil }
        var result = BigInt.zero
        let ten9 = BigInt(1_000_000_000)
        var chunk: UInt64 = 0
        var chunkDigits = 0
        for ch in s {
            guard let d = ch.wholeNumberValue, ch.isASCII else { return nil }
            chunk = chunk * 10 + UInt64(d)
            chunkDigits += 1
            if chunkDigits == 9 {
                result = result * ten9 + BigInt(Int(chunk))
                chunk = 0
                chunkDigits = 0
            }
        }
        if chunkDigits > 0 {
            var p = 1
            for _ in 0..<chunkDigits { p *= 10 }
            result = result * BigInt(p) + BigInt(Int(chunk))
        }
        self = neg ? -result : result
    }

    public var isZero: Bool { mag.isEmpty }
    public var isNegative: Bool { negative }
    public var signum: Int { isZero ? 0 : (negative ? -1 : 1) }
    public var magnitude: BigInt { BigInt(mag: mag, negative: false) }
    public var isOdd: Bool { (mag.first ?? 0) & 1 == 1 }

    /// Number of significant bits in the magnitude.
    public var bitWidth: Int {
        guard let last = mag.last else { return 0 }
        return (mag.count - 1) * 32 + (32 - last.leadingZeroBitCount)
    }

    /// The value as Int when it fits.
    public var intValue: Int? {
        if isZero { return 0 }
        guard mag.count <= 2 else { return nil }
        var m: UInt64 = UInt64(mag[0])
        if mag.count == 2 { m |= UInt64(mag[1]) << 32 }
        if negative {
            if m <= UInt64(Int.max) + 1 { return m == UInt64(Int.max) + 1 ? Int.min : -Int(m) }
            return nil
        }
        return m <= UInt64(Int.max) ? Int(m) : nil
    }

    public var doubleValue: Double {
        // Use the top 64 bits to keep precision and avoid overflow in intermediate sums.
        let bw = bitWidth
        if bw == 0 { return 0 }
        if bw <= 64 {
            var m: UInt64 = 0
            for (i, limb) in mag.enumerated() { m |= UInt64(limb) << (32 * UInt64(i)) }
            let d = Double(m)
            return negative ? -d : d
        }
        let shift = bw - 64
        let top = BigInt.shiftRightMag(mag, shift)
        var m: UInt64 = 0
        for (i, limb) in top.enumerated() where i < 2 { m |= UInt64(limb) << (32 * UInt64(i)) }
        let d = Double(m) * pow2(shift)
        return negative ? -d : d
    }

    public var description: String {
        if isZero { return "0" }
        var parts: [UInt32] = []
        var m = mag
        while !m.isEmpty {
            let (q, r) = BigInt.divModSmall(m, 1_000_000_000)
            parts.append(r)
            m = q
        }
        var s = negative ? "-" : ""
        s += String(parts.last!)
        for p in parts.dropLast().reversed() {
            let t = String(p)
            s += String(repeating: "0", count: 9 - t.count) + t
        }
        return s
    }

    // MARK: Comparison

    public static func < (a: BigInt, b: BigInt) -> Bool {
        if a.negative != b.negative { return a.negative }
        let c = cmpMag(a.mag, b.mag)
        return a.negative ? c > 0 : c < 0
    }

    // MARK: Arithmetic

    public static prefix func - (a: BigInt) -> BigInt { BigInt(mag: a.mag, negative: !a.negative) }

    public static func + (a: BigInt, b: BigInt) -> BigInt {
        if a.negative == b.negative { return BigInt(mag: addMag(a.mag, b.mag), negative: a.negative) }
        let c = cmpMag(a.mag, b.mag)
        if c == 0 { return .zero }
        if c > 0 { return BigInt(mag: subMag(a.mag, b.mag), negative: a.negative) }
        return BigInt(mag: subMag(b.mag, a.mag), negative: b.negative)
    }

    public static func - (a: BigInt, b: BigInt) -> BigInt { a + (-b) }

    public static func * (a: BigInt, b: BigInt) -> BigInt {
        if a.isZero || b.isZero { return .zero }
        return BigInt(mag: mulMag(a.mag, b.mag), negative: a.negative != b.negative)
    }

    /// Truncated division (quotient rounds toward zero), like Swift's Int.
    public func quotientAndRemainder(dividingBy d: BigInt) -> (quotient: BigInt, remainder: BigInt) {
        precondition(!d.isZero, "BigInt division by zero")
        if BigInt.cmpMag(mag, d.mag) < 0 { return (.zero, self) }
        let (q, r): ([UInt32], [UInt32])
        if d.mag.count == 1 {
            let (qq, rr) = BigInt.divModSmall(mag, d.mag[0])
            q = qq
            r = rr == 0 ? [] : [rr]
        } else {
            (q, r) = BigInt.divModMag(mag, d.mag)
        }
        return (BigInt(mag: q, negative: negative != d.negative), BigInt(mag: r, negative: negative))
    }

    public static func / (a: BigInt, b: BigInt) -> BigInt { a.quotientAndRemainder(dividingBy: b).quotient }
    public static func % (a: BigInt, b: BigInt) -> BigInt { a.quotientAndRemainder(dividingBy: b).remainder }

    public func power(_ e: Int) -> BigInt {
        precondition(e >= 0)
        var result = BigInt.one
        var base = self
        var e = e
        while e > 0 {
            if e & 1 == 1 { result = result * base }
            e >>= 1
            if e > 0 { base = base * base }
        }
        return result
    }

    /// Greatest common divisor (always non-negative), binary GCD.
    public static func gcd(_ a: BigInt, _ b: BigInt) -> BigInt {
        var u = a.mag
        var v = b.mag
        if u.isEmpty { return BigInt(mag: v, negative: false) }
        if v.isEmpty { return BigInt(mag: u, negative: false) }
        // Fast path for values that fit in 64 bits.
        if u.count <= 2 && v.count <= 2 {
            var x = toU64(u), y = toU64(v)
            while y != 0 { (x, y) = (y, x % y) }
            return BigInt(mag: fromU64(x), negative: false)
        }
        let shift = min(trailingZeroBits(u), trailingZeroBits(v))
        u = shiftRightMag(u, trailingZeroBits(u))
        repeat {
            v = shiftRightMag(v, trailingZeroBits(v))
            if cmpMag(u, v) > 0 { swap(&u, &v) }
            v = subMag(v, u)
        } while !v.isEmpty
        return BigInt(mag: shiftLeftMag(u, shift), negative: false)
    }

    /// Integer square root of a non-negative value (floor).
    public func isqrt() -> BigInt {
        precondition(!negative)
        if isZero { return .zero }
        // Newton iteration starting above the root.
        var x = BigInt(mag: BigInt.shiftLeftMag([1], (bitWidth + 1) / 2 + 1), negative: false)
        while true {
            let y = (x + self / x) / BigInt(2)
            if y >= x { return x }
            x = y
        }
    }

    // MARK: Magnitude helpers

    static func toU64(_ m: [UInt32]) -> UInt64 {
        var r: UInt64 = 0
        for (i, limb) in m.enumerated() { r |= UInt64(limb) << (32 * UInt64(i)) }
        return r
    }

    static func fromU64(_ v: UInt64) -> [UInt32] {
        var r: [UInt32] = []
        var v = v
        while v != 0 { r.append(UInt32(truncatingIfNeeded: v)); v >>= 32 }
        return r
    }

    static func cmpMag(_ a: [UInt32], _ b: [UInt32]) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        var i = a.count - 1
        while i >= 0 {
            if a[i] != b[i] { return a[i] < b[i] ? -1 : 1 }
            i -= 1
        }
        return 0
    }

    static func addMag(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        let (long, short) = a.count >= b.count ? (a, b) : (b, a)
        var r = [UInt32]()
        r.reserveCapacity(long.count + 1)
        var carry: UInt64 = 0
        for i in 0..<long.count {
            let s = UInt64(long[i]) + (i < short.count ? UInt64(short[i]) : 0) + carry
            r.append(UInt32(truncatingIfNeeded: s))
            carry = s >> 32
        }
        if carry != 0 { r.append(UInt32(carry)) }
        return r
    }

    /// a - b where |a| >= |b|.
    static func subMag(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var r = [UInt32]()
        r.reserveCapacity(a.count)
        var borrow: Int64 = 0
        for i in 0..<a.count {
            var d = Int64(a[i]) - (i < b.count ? Int64(b[i]) : 0) - borrow
            if d < 0 { d += 1 << 32; borrow = 1 } else { borrow = 0 }
            r.append(UInt32(d))
        }
        while let last = r.last, last == 0 { r.removeLast() }
        return r
    }

    static func mulMag(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var r = [UInt32](repeating: 0, count: a.count + b.count)
        for i in 0..<a.count {
            var carry: UInt64 = 0
            let ai = UInt64(a[i])
            if ai == 0 { continue }
            for j in 0..<b.count {
                let t = ai * UInt64(b[j]) + UInt64(r[i + j]) + carry
                r[i + j] = UInt32(truncatingIfNeeded: t)
                carry = t >> 32
            }
            var k = i + b.count
            while carry != 0 {
                let t = UInt64(r[k]) + carry
                r[k] = UInt32(truncatingIfNeeded: t)
                carry = t >> 32
                k += 1
            }
        }
        while let last = r.last, last == 0 { r.removeLast() }
        return r
    }

    static func divModSmall(_ a: [UInt32], _ d: UInt32) -> ([UInt32], UInt32) {
        var q = [UInt32](repeating: 0, count: a.count)
        var rem: UInt64 = 0
        var i = a.count - 1
        while i >= 0 {
            let cur = (rem << 32) | UInt64(a[i])
            q[i] = UInt32(cur / UInt64(d))
            rem = cur % UInt64(d)
            i -= 1
        }
        while let last = q.last, last == 0 { q.removeLast() }
        return (q, UInt32(rem))
    }

    /// Bitwise long division; adequate for the operand sizes Rational allows.
    static func divModMag(_ a: [UInt32], _ b: [UInt32]) -> ([UInt32], [UInt32]) {
        let bits = (a.count - 1) * 32 + (32 - a.last!.leadingZeroBitCount)
        var q = [UInt32](repeating: 0, count: a.count)
        var r: [UInt32] = []
        var i = bits - 1
        while i >= 0 {
            r = shiftLeftMag(r, 1)
            if (a[i / 32] >> UInt32(i % 32)) & 1 == 1 {
                if r.isEmpty { r = [1] } else { r[0] |= 1 }
            }
            if cmpMag(r, b) >= 0 {
                r = subMag(r, b)
                q[i / 32] |= 1 << UInt32(i % 32)
            }
            i -= 1
        }
        while let last = q.last, last == 0 { q.removeLast() }
        return (q, r)
    }

    static func shiftLeftMag(_ a: [UInt32], _ n: Int) -> [UInt32] {
        if a.isEmpty || n == 0 { return a }
        let limbs = n / 32, bits = UInt32(n % 32)
        var r = [UInt32](repeating: 0, count: limbs)
        if bits == 0 {
            r.append(contentsOf: a)
        } else {
            var carry: UInt32 = 0
            for limb in a {
                r.append((limb << bits) | carry)
                carry = limb >> (32 - bits)
            }
            if carry != 0 { r.append(carry) }
        }
        return r
    }

    static func shiftRightMag(_ a: [UInt32], _ n: Int) -> [UInt32] {
        let limbs = n / 32, bits = UInt32(n % 32)
        if limbs >= a.count { return [] }
        var r = Array(a[limbs...])
        if bits != 0 {
            for i in 0..<r.count {
                let hi: UInt32 = i + 1 < r.count ? r[i + 1] << (32 - bits) : 0
                r[i] = (r[i] >> bits) | hi
            }
        }
        while let last = r.last, last == 0 { r.removeLast() }
        return r
    }

    static func trailingZeroBits(_ a: [UInt32]) -> Int {
        for (i, limb) in a.enumerated() where limb != 0 { return i * 32 + limb.trailingZeroBitCount }
        return 0
    }
}

@inline(__always) func pow2(_ n: Int) -> Double {
    var r = 1.0
    var n = n
    var b = 2.0
    while n > 0 {
        if n & 1 == 1 { r *= b }
        b *= b
        n >>= 1
    }
    return r
}
