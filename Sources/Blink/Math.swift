#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(WASILibc)
    import WASILibc
#endif

/// The few real functions motion needs, from the platform's C library, so core needs no Foundation: Darwin's,
/// Glibc's, Musl's, or WASI's in the browser.
enum Math {
    static func pow(_ base: Double, _ exponent: Double) -> Double {
        #if canImport(Darwin)
            Darwin.pow(base, exponent)
        #elseif canImport(Glibc)
            Glibc.pow(base, exponent)
        #elseif canImport(Musl)
            Musl.pow(base, exponent)
        #else
            WASILibc.pow(base, exponent)
        #endif
    }
    static func exp(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.exp(x)
        #elseif canImport(Glibc)
            Glibc.exp(x)
        #elseif canImport(Musl)
            Musl.exp(x)
        #else
            WASILibc.exp(x)
        #endif
    }
    static func sin(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.sin(x)
        #elseif canImport(Glibc)
            Glibc.sin(x)
        #elseif canImport(Musl)
            Musl.sin(x)
        #else
            WASILibc.sin(x)
        #endif
    }
    static func cos(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.cos(x)
        #elseif canImport(Glibc)
            Glibc.cos(x)
        #elseif canImport(Musl)
            Musl.cos(x)
        #else
            WASILibc.cos(x)
        #endif
    }
    static func acos(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.acos(x)
        #elseif canImport(Glibc)
            Glibc.acos(x)
        #elseif canImport(Musl)
            Musl.acos(x)
        #else
            WASILibc.acos(x)
        #endif
    }
    static func tan(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.tan(x)
        #elseif canImport(Glibc)
            Glibc.tan(x)
        #elseif canImport(Musl)
            Musl.tan(x)
        #else
            WASILibc.tan(x)
        #endif
    }
    static func atan2(_ y: Double, _ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.atan2(y, x)
        #elseif canImport(Glibc)
            Glibc.atan2(y, x)
        #elseif canImport(Musl)
            Musl.atan2(y, x)
        #else
            WASILibc.atan2(y, x)
        #endif
    }
}
