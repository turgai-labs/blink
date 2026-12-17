#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// The few real functions motion needs, from the platform's C library, so core needs no Foundation.
enum Math {
    static func pow(_ base: Double, _ exponent: Double) -> Double {
        #if canImport(Darwin)
            Darwin.pow(base, exponent)
        #elseif canImport(Glibc)
            Glibc.pow(base, exponent)
        #else
            Musl.pow(base, exponent)
        #endif
    }
    static func exp(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.exp(x)
        #elseif canImport(Glibc)
            Glibc.exp(x)
        #else
            Musl.exp(x)
        #endif
    }
    static func sin(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.sin(x)
        #elseif canImport(Glibc)
            Glibc.sin(x)
        #else
            Musl.sin(x)
        #endif
    }
    static func cos(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.cos(x)
        #elseif canImport(Glibc)
            Glibc.cos(x)
        #else
            Musl.cos(x)
        #endif
    }
    static func acos(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.acos(x)
        #elseif canImport(Glibc)
            Glibc.acos(x)
        #else
            Musl.acos(x)
        #endif
    }
    static func tan(_ x: Double) -> Double {
        #if canImport(Darwin)
            Darwin.tan(x)
        #elseif canImport(Glibc)
            Glibc.tan(x)
        #else
            Musl.tan(x)
        #endif
    }
}
