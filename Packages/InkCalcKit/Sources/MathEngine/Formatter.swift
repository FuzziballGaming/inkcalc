
/// How results are displayed.
public struct FormatSettings: Hashable, Codable, Sendable {
    /// Significant digits for approximate values.
    public var significantDigits: Int
    /// Fixed decimal places, overriding significant digits when set.
    public var fixedDecimalPlaces: Int?
    /// Show exact non-integer rationals as fractions (1/3) instead of decimals.
    public var preferFractions: Bool
    /// Largest denominator digit count still shown as a fraction.
    public var maxFractionDigits: Int

    public init(significantDigits: Int = 10, fixedDecimalPlaces: Int? = nil,
                preferFractions: Bool = true, maxFractionDigits: Int = 6) {
        self.significantDigits = significantDigits
        self.fixedDecimalPlaces = fixedDecimalPlaces
        self.preferFractions = preferFractions
        self.maxFractionDigits = maxFractionDigits
    }

    public static let `default` = FormatSettings()
}

/// A display-ready number. Renderers use the structured form to draw
/// stacked fractions and raised exponents; `text` is a plain-text fallback.
public enum FormattedNumber: Hashable, Sendable {
    case plain(String)
    case fraction(negative: Bool, numerator: String, denominator: String)
    case scientific(mantissa: String, exponent: Int)
    case complex(re: String, im: String)

    public var text: String {
        switch self {
        case .plain(let s): return s
        case .fraction(let neg, let n, let d): return (neg ? "-" : "") + n + "/" + d
        case .scientific(let m, let e): return "\(m)×10^\(e)"
        case .complex(let re, let im):
            if re == "0" { return im + "i" }
            if im.hasPrefix("-") { return re + " - " + im.dropFirst() + "i" }
            return re + " + " + im + "i"
        }
    }
}

public enum ResultFormatter {
    public static func format(_ n: Number, _ s: FormatSettings = .default) -> FormattedNumber {
        switch n {
        case .exact(let r):
            if r.isInteger {
                let t = r.numerator.description
                if t.count > 24 { return formatDouble(r.doubleValue, s) }
                return .plain(t)
            }
            if s.preferFractions && s.fixedDecimalPlaces == nil &&
                r.denominator.description.count <= s.maxFractionDigits &&
                r.numerator.magnitude.description.count <= 12 {
                return .fraction(negative: r.isNegative, numerator: r.numerator.magnitude.description,
                                 denominator: r.denominator.description)
            }
            return formatDouble(r.doubleValue, s)
        case .real(let d):
            return formatDouble(d, s)
        case .complex(let c):
            let re = formatDouble(c.re, s).text, im = formatDouble(c.im, s).text
            let imText = im == "1" ? "" : (im == "-1" ? "-" : im)
            return .complex(re: re, im: imText)
        }
    }

    /// Decimal approximation for an exact fraction, shown as a secondary value.
    public static func decimalAlternative(_ n: Number, _ s: FormatSettings = .default) -> String? {
        guard case .exact(let r) = n, !r.isInteger else { return nil }
        return formatDouble(r.doubleValue, s).text
    }

    public static func format(_ v: Value, _ s: FormatSettings = .default) -> String {
        switch v {
        case .number(let n): return format(n, s).text
        case .list(let l): return "[" + l.map { format($0, s).text }.joined(separator: ", ") + "]"
        }
    }

    public static func formatDouble(_ d: Double, _ s: FormatSettings = .default) -> FormattedNumber {
        if d.isNaN { return .plain("undefined") }
        if d.isInfinite { return .plain(d < 0 ? "-∞" : "∞") }
        if d == 0 { return .plain("0") }
        if let places = s.fixedDecimalPlaces {
            if abs(d) < 1e15 && abs(d) >= 1e-15 {
                let t = cFormat("%.\(max(0, min(places, 15)))f", d)
                return .plain(t == "-0" || t.allSatisfy({ $0 == "0" || $0 == "." || $0 == "-" }) && t.hasPrefix("-") ? String(t.dropFirst()) : t)
            }
        }
        let digits = max(1, min(s.significantDigits, 15))
        let mag = abs(d)
        // Round to the requested significant digits first, then decide notation.
        let rounded = Double(cFormat("%.\(digits - 1)e", d)) ?? d
        let exponent = Int(floor(log10(abs(rounded))))
        if mag >= 1e12 || mag < 1e-5 {
            let mantissa = rounded / pow(10, Double(exponent))
            var m = trim(cFormat("%.\(digits - 1)f", mantissa))
            if m == "10" { m = "1"; return .scientific(mantissa: m, exponent: exponent + 1) }
            return .scientific(mantissa: m, exponent: exponent)
        }
        let decimals = max(0, digits - 1 - exponent)
        var t = trim(cFormat("%.\(min(decimals, 15))f", rounded))
        if t == "-0" { t = "0" }
        return .plain(t)
    }

    private static func trim(_ s: String) -> String {
        guard s.contains(".") else { return s }
        var t = s
        while t.hasSuffix("0") { t.removeLast() }
        if t.hasSuffix(".") { t.removeLast() }
        return t
    }
}

/// printf-style formatting of one Double through the C library, the same
/// routine String(format:) uses for %f and %e, so it works with
/// FoundationEssentials (the WebAssembly build) as well as full Foundation.
func cFormat(_ format: String, _ value: Double) -> String {
    var buffer = [CChar](repeating: 0, count: 512)
    let n = withVaList([value]) { args in
        buffer.withUnsafeMutableBufferPointer { vsnprintf($0.baseAddress, $0.count, format, args) }
    }
    guard n >= 0 else { return String(value) }
    return String(cString: buffer)
}
