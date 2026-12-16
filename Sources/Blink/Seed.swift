/// Where a run of random numbers starts. The same seed gives the same numbers every time, on every platform, so a
/// scene with scattered things in it renders the same twice.
public struct Seed: Sendable, Hashable {
    public let value: UInt64

    public init(_ value: UInt64) { self.value = value }

    /// A generator that starts at this seed: `Double.random(in: 0...1, using: &random)`.
    public var generator: SeededGenerator { SeededGenerator(state: value) }
}

/// Random numbers from a seed, by SplitMix64: small, fast, and well studied.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(state: UInt64) { self.state = state }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
