/// Where a course changes, in order: the moments something of it starts, ends or turns, and those of them where it
/// jumps, one value just before and another from then on. What an output that samples a course has to keep besides
/// its samples.
public struct Changes: Hashable {
    /// All of them, its jumps included.
    public let moments: [Moment]
    public let jumps: [Moment]

    public init(moments: [Moment] = [], jumps: [Moment] = []) {
        (self.moments, self.jumps) = (Self.merged(moments, jumps), Self.merged(jumps, []))
    }

    public static var none: Changes { Changes() }

    /// Where either changes, and where either jumps.
    public func union(_ other: Changes) -> Changes {
        Changes(moments: moments + other.moments, jumps: jumps + other.jumps)
    }

    /// Each moment moved, its jumps still jumps.
    @usableFromInline package func map(_ transform: (Moment) -> Moment) -> Changes {
        Changes(moments: moments.map(transform), jumps: jumps.map(transform))
    }
    @usableFromInline package func filter(_ isIncluded: (Moment) -> Bool) -> Changes {
        Changes(moments: moments.filter(isIncluded), jumps: jumps.filter(isIncluded))
    }

    /// Lists of moments as one, in order, each once.
    private static func merged(_ a: [Moment], _ b: [Moment]) -> [Moment] {
        (a + b).sorted(by: <).reduce(into: [Moment]()) { all, moment in
            if all.last.map({ $0 < moment }) ?? true { all.append(moment) }
        }
    }
}
