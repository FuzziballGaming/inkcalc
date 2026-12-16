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

/// A mutual-exclusion lock. The WebAssembly build is single-threaded and
/// FoundationEssentials has no NSLock, so there it does nothing.
final class Lock {
    #if os(WASI) || INKCALC_ESSENTIALS
    func lock() {}
    func unlock() {}
    #else
    private let l = NSLock()
    func lock() { l.lock() }
    func unlock() { l.unlock() }
    #endif
}
