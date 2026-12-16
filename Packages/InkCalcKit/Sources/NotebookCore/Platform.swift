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

/// A recursive lock. The WebAssembly build is single-threaded and
/// FoundationEssentials has no NSRecursiveLock, so there it does nothing.
final class RecursiveLock {
    #if os(WASI) || INKCALC_ESSENTIALS
    func lock() {}
    func unlock() {}
    #else
    private let l = NSRecursiveLock()
    func lock() { l.lock() }
    func unlock() { l.unlock() }
    #endif
}
