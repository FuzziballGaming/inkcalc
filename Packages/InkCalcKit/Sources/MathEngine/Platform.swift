// Foundation for this module. The browser playground (WebAssembly) uses the
// smaller FoundationEssentials: full Foundation adds about 37 MB of ICU locale
// data. INKCALC_ESSENTIALS lets Linux check that path without the WASM SDK.
#if os(WASI) || INKCALC_ESSENTIALS
@_exported import FoundationEssentials
#if canImport(WASILibc)
@_exported import WASILibc
#elseif canImport(Glibc)
@_exported import Glibc
#endif
#else
@_exported import Foundation
#endif

extension StringProtocol {
    /// Leading and trailing spaces and tabs removed (Foundation's
    /// trimmingCharacters(in: .whitespaces) without needing CharacterSet).
    var trimmingSpaces: String {
        let isSpace: (Character) -> Bool = { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" }
        guard let first = firstIndex(where: { !isSpace($0) }), let last = lastIndex(where: { !isSpace($0) }) else { return "" }
        return String(self[first...last])
    }
}

/// The C math functions, for code inside types whose own members share these
/// names (written Foundation.sqrt before; this works without full Foundation).
enum Libm {
    static func sqrt(_ x: Double) -> Double { cSqrt(x) }
    static func pow(_ x: Double, _ y: Double) -> Double { cPow(x, y) }
    static func exp(_ x: Double) -> Double { cExp(x) }
    static func log(_ x: Double) -> Double { cLog(x) }
    static func atan2(_ y: Double, _ x: Double) -> Double { cAtan2(y, x) }
}
private func cSqrt(_ x: Double) -> Double { sqrt(x) }
private func cPow(_ x: Double, _ y: Double) -> Double { pow(x, y) }
private func cExp(_ x: Double) -> Double { exp(x) }
private func cLog(_ x: Double) -> Double { log(x) }
private func cAtan2(_ y: Double, _ x: Double) -> Double { atan2(y, x) }
