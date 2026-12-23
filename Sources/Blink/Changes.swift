/// Where a course changes, in order: the moments something of it starts, ends or turns, and those of them where it
/// jumps, one value just before and another from then on. What an output that samples a course has to keep besides
/// its samples.
public struct Changes: Hashable {
    /// All of them, its jumps included.
    public let moments: [Moment]
    public let jumps: [Moment]

    public init(moments: [Moment] = [], jumps: [Moment] = []) {
        let jumps = Self.ordered(jumps)
        self.init(ordered: Self.merged(Self.ordered(moments), jumps), jumps: jumps)
    }
    /// Moments known to be in order, each once, jumps among them.
    private init(ordered moments: [Moment], jumps: [Moment]) { (self.moments, self.jumps) = (moments, jumps) }

    public static var none: Changes { Changes(ordered: [], jumps: []) }

    /// Where either changes, and where either jumps.
    public func union(_ other: Changes) -> Changes {
        Changes(ordered: Self.merged(moments, other.moments), jumps: Self.merged(jumps, other.jumps))
    }
    /// Where any of them changes, and where any jumps.
    package static func union(_ all: [Changes]) -> Changes {
        Changes(moments: all.flatMap { $0.moments }, jumps: all.flatMap { $0.jumps })
    }

    /// The same changes, all that much later.
    @usableFromInline package func advanced(by duration: Duration) -> Changes {
        Changes(
            ordered: moments.map { $0.advanced(by: duration) }, jumps: jumps.map { $0.advanced(by: duration) })
    }
    @usableFromInline package func filter(_ isIncluded: (Moment) -> Bool) -> Changes {
        Changes(ordered: moments.filter(isIncluded), jumps: jumps.filter(isIncluded))
    }

    /// Two lists of moments, each in order and each moment once, as one that is: a step through both.
    package static func merged(_ a: [Moment], _ b: [Moment]) -> [Moment] {
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        var (all, i, j) = ([Moment](), 0, 0)
        all.reserveCapacity(a.count + b.count)
        while i < a.count, j < b.count {
            if a[i] < b[j] {
                all.append(a[i])
                i += 1
            } else {
                if !(b[j] < a[i]) { i += 1 }
                all.append(b[j])
                j += 1
            }
        }
        all += a[i...]
        all += b[j...]
        return all
    }

    /// Moments in order, each once: as they are when they're so already.
    private static func ordered(_ moments: [Moment]) -> [Moment] {
        if zip(moments, moments.dropFirst()).allSatisfy({ $0 < $1 }) { return moments }
        return moments.sorted(by: <).reduce(into: [Moment]()) { all, moment in
            if all.last.map({ $0 < moment }) ?? true { all.append(moment) }
        }
    }
}
