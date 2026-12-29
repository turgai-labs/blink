/// A value that has an in-between, so a move can carry it from one value to another.
public protocol Interpolatable {
    /// The value a fraction of the way between two: 0 is `from`, 1 is `to`; a spring may go past either end.
    static func interpolate(_ from: Self, _ to: Self, _ progress: Double) -> Self
    /// Whether every value between two, as far as a move reaches, is the plain in-between of them: false when a limit
    /// stops one, as an opacity stops at 1 while a spring goes past it. A reach of none is anywhere at all. It says
    /// nothing of what the values are then made into, which `mapLinearly` asks of its transform. False unless a type
    /// says otherwise: then a course is worked out at each moment, which is always right, and never written as keys.
    /// A type that says so of two values says it of any between them, which a bent move goes through.
    static func preservesInterpolation(_ from: Self, _ to: Self, within reach: ClosedRange<Double>?) -> Bool
}

extension Interpolatable {
    public static func preservesInterpolation(_ from: Self, _ to: Self, within reach: ClosedRange<Double>?) -> Bool {
        false
    }
}

extension ClosedRange<Double> {
    /// Whether numbers going from one to another stay in these limits, as far as a move reaches.
    func holds(_ from: Double, _ to: Double, within reach: ClosedRange<Double>?) -> Bool {
        guard let reach else { return false }
        return contains(.interpolate(from, to, reach.lowerBound)) && contains(.interpolate(from, to, reach.upperBound))
    }
}

extension Double: Interpolatable {
    public static func interpolate(_ from: Double, _ to: Double, _ progress: Double) -> Double {
        from + (to - from) * progress
    }
    public static func preservesInterpolation(_ from: Double, _ to: Double, within reach: ClosedRange<Double>?) -> Bool
    {
        true
    }
}
extension Point: Interpolatable {
    public static func interpolate(_ from: Point, _ to: Point, _ progress: Double) -> Point {
        Point(x: .interpolate(from.x, to.x, progress), y: .interpolate(from.y, to.y, progress))
    }
    public static func preservesInterpolation(_ from: Point, _ to: Point, within reach: ClosedRange<Double>?) -> Bool {
        true
    }
}
extension Distance: Interpolatable {
    public static func interpolate(_ from: Distance, _ to: Distance, _ progress: Double) -> Distance {
        Distance(clamping: .interpolate(from.points, to.points, progress))
    }
    public static func preservesInterpolation(_ from: Distance, _ to: Distance, within reach: ClosedRange<Double>?)
        -> Bool
    {
        (0...Double.greatestFiniteMagnitude).holds(from.points, to.points, within: reach)
    }
}
extension Size: Interpolatable {
    public static func interpolate(_ from: Size, _ to: Size, _ progress: Double) -> Size {
        Size(
            width: .interpolate(from.width, to.width, progress), height: .interpolate(from.height, to.height, progress))
    }
    public static func preservesInterpolation(_ from: Size, _ to: Size, within reach: ClosedRange<Double>?) -> Bool {
        Distance.preservesInterpolation(from.width, to.width, within: reach)
            && Distance.preservesInterpolation(from.height, to.height, within: reach)
    }
}
extension Scale: Interpolatable {
    public static func interpolate(_ from: Scale, _ to: Scale, _ progress: Double) -> Scale {
        Scale(clamping: .interpolate(from.factor, to.factor, progress))
    }
    public static func preservesInterpolation(_ from: Scale, _ to: Scale, within reach: ClosedRange<Double>?) -> Bool {
        (0...Double.greatestFiniteMagnitude).holds(from.factor, to.factor, within: reach)
    }
}
extension Opacity: Interpolatable {
    public static func interpolate(_ from: Opacity, _ to: Opacity, _ progress: Double) -> Opacity {
        Opacity(clamping: .interpolate(from.value, to.value, progress))
    }
    public static func preservesInterpolation(_ from: Opacity, _ to: Opacity, within reach: ClosedRange<Double>?)
        -> Bool
    {
        (0...1).holds(from.value, to.value, within: reach)
    }
}
extension Color: Interpolatable {
    public static func interpolate(_ from: Color, _ to: Color, _ progress: Double) -> Color {
        Color(
            displayP3: .interpolate(from.red, to.red, progress), .interpolate(from.green, to.green, progress),
            .interpolate(from.blue, to.blue, progress), alpha: .interpolate(from.alpha, to.alpha, progress))
    }
    public static func preservesInterpolation(_ from: Color, _ to: Color, within reach: ClosedRange<Double>?) -> Bool {
        (0...1).holds(from.red, to.red, within: reach) && (0...1).holds(from.green, to.green, within: reach)
            && (0...1).holds(from.blue, to.blue, within: reach)
            && Opacity.preservesInterpolation(from.alpha, to.alpha, within: reach)
    }
}

extension Angle: Interpolatable {
    public static func interpolate(_ from: Angle, _ to: Angle, _ progress: Double) -> Angle {
        .radians(.interpolate(from.radians, to.radians, progress))
    }
    public static func preservesInterpolation(_ from: Angle, _ to: Angle, within reach: ClosedRange<Double>?) -> Bool {
        true
    }
}
extension Placement: Interpolatable {
    public static func interpolate(_ from: Placement, _ to: Placement, _ progress: Double) -> Placement {
        .combined(from, 1 - progress, to, progress)
    }
    public static func preservesInterpolation(_ from: Placement, _ to: Placement, within reach: ClosedRange<Double>?)
        -> Bool
    {
        true
    }
}
extension Extent: Interpolatable {
    public static func interpolate(_ from: Extent, _ to: Extent, _ progress: Double) -> Extent {
        Extent(share: .interpolate(from.share, to.share, progress), fixed: .interpolate(from.fixed, to.fixed, progress))
    }
    public static func preservesInterpolation(_ from: Extent, _ to: Extent, within reach: ClosedRange<Double>?) -> Bool
    {
        (0...Double.greatestFiniteMagnitude).holds(from.share, to.share, within: reach)
            && Size.preservesInterpolation(from.fixed, to.fixed, within: reach)
    }
}

/// A cubic Bézier from (0, 0) to (1, 1) through two control points, as CSS's `cubic-bezier` and SVG's `keySplines`.
public struct Bezier: Hashable, Sendable {
    public let x1: Double
    public let y1: Double
    public let x2: Double
    public let y2: Double

    /// A curve, if its control points' x stay within 0...1, so time only runs forward.
    public init?(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        guard (0...1).contains(x1), (0...1).contains(x2) else { return nil }
        (self.x1, self.y1, self.x2, self.y2) = (x1, y1, x2, y2)
    }
    private init(always x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        (self.x1, self.y1, self.x2, self.y2) = (x1, y1, x2, y2)
    }

    public static var linear: Self { Bezier(always: 0, 0, 1, 1) }
    public static var slowIn: Self { Bezier(always: 0.42, 0, 1, 1) }
    public static var slowOut: Self { Bezier(always: 0, 0, 0.58, 1) }
    public static var slowInOut: Self { Bezier(always: 0.42, 0, 0.58, 1) }

    /// The x of each point where its height turns: where its slope up, a quadratic along it, is nothing.
    var turns: [Double] {
        let (a, b, c) = (1 + 3 * y1 - 3 * y2, 2 * y2 - 4 * y1, y1)
        let along: [Double]
        if Swift.abs(a) < 1e-12 {
            along = b == 0 ? [] : [-c / b]
        } else {
            let under = b * b - 4 * a * c
            along = under > 0 ? [-under.squareRoot(), under.squareRoot()].map { (-b + $0) / (2 * a) } : []
        }
        return along.filter { 0 < $0 && $0 < 1 }.map { Self.coordinate($0, x1, x2) }.sorted()
    }

    /// Across or up, a fraction of the way along it.
    private static func coordinate(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
        let s = 1 - t
        return 3 * s * s * t * p1 + 3 * s * t * t * p2 + t * t * t
    }

    /// The curve's height at the point it reaches `x`.
    func y(atX x: Double) -> Double {
        // A curve whose control points lie on the diagonal is the diagonal: exact, not solved.
        if x1 == y1, x2 == y2 { return x }
        func coordinate(_ t: Double, _ p1: Double, _ p2: Double) -> Double { Self.coordinate(t, p1, p2) }
        func slope(_ t: Double) -> Double {
            let s = 1 - t
            return 3 * s * s * x1 + 6 * s * t * (x2 - x1) + 3 * t * t * (1 - x2)
        }
        // Newton's method converges in a few steps on these curves; bisection catches the flat cases it can't.
        let newton = (0..<12).reduce(x) { t, _ in
            let d = slope(t)
            return Swift.abs(d) < 1e-9 ? t : min(1, max(0, t - (coordinate(t, x1, x2) - x) / d))
        }
        if Swift.abs(coordinate(newton, x1, x2) - x) < 1e-12 { return coordinate(newton, y1, y2) }
        let bracket = (0..<60).reduce((low: 0.0, high: 1.0)) { range, _ in
            let middle = (range.low + range.high) / 2
            return coordinate(middle, x1, x2) < x ? (middle, range.high) : (range.low, middle)
        }
        return coordinate((bracket.low + bracket.high) / 2, y1, y2)
    }
}

/// How much a spring overshoots before it settles: 0 not at all, up to 0.95 a lot.
public struct Bounce: Hashable, ExpressibleByFloatLiteral, Sendable {
    public let amount: Double

    public init(clamping amount: Double) { self.amount = amount.isFinite ? min(0.95, max(0, amount)) : 0 }
    public init(floatLiteral amount: Double) {
        precondition((0...0.95).contains(amount), "a bounce is between 0 and 0.95")
        self.amount = amount
    }
}

/// How a move goes from one value to the next. The names are the animators': ASAS (1982) used hold, linear, slowin,
/// slowout and slowio.
public enum Curve: Hashable {
    /// Keeps the value it starts with, and arrives at the next only as the move ends.
    case hold
    /// Along a Bézier: `.linear`, `.slowIn` (starts at rest), `.slowOut` (comes to rest), `.slowInOut`, or any other.
    case bezier(Bezier)
    /// Overshoots and settles by the end of the move.
    case spring(Bounce)
    /// A curve of your own: how far along the move is at each fraction of its time, under a name that stands for it,
    /// as two moves are the same only where their curves are. An output that can't run Swift samples it.
    case function(CurveFunction)

    public static var linear: Self { Curve.bezier(.linear) }
    /// A curve of your own, under a name that stands for it: how far along the move is at each fraction of its time, 0
    /// at the start and 1 at the end, and past them for one that overshoots.
    public static func function(_ name: String, _ progress: @escaping (Double) -> Double) -> Self {
        .function(CurveFunction(name: name, progress: progress))
    }
    public static var slowIn: Self { Curve.bezier(.slowIn) }
    public static var slowOut: Self { Curve.bezier(.slowOut) }
    public static var slowInOut: Self { Curve.bezier(.slowInOut) }

    /// How far along the move is, 0 at its start and 1 at its end, at a fraction of its time.
    public func progress(_ fraction: Double) -> Double {
        let u = min(1, max(0, fraction))
        switch self {
        case .hold: return u < 1 ? 0 : 1
        case .bezier(let curve): return curve.y(atX: u)
        case .spring(let bounce): return Self.spring(u, bounce: bounce)
        case .function(let function): return u >= 1 ? 1 : u <= 0 ? 0 : function.progress(u)
        }
    }

    /// How far it goes: from 0 to 1, further for one that overshoots; none when only running it would tell.
    var reach: ClosedRange<Double>? {
        switch self {
        case .hold: 0...1
        // A Bézier stays between its control points.
        case .bezier(let curve): min(0, curve.y1, curve.y2)...max(1, curve.y1, curve.y2)
        // Furthest at the first top of its swing.
        case .spring(let bounce):
            0...max(1, bounce.amount > 0 ? Self.spring(min(1, Self.firstTop(bounce)), bounce: bounce) : 1)
        case .function: nil
        }
    }

    /// Where it turns back on the way, as fractions of its move's time, so it goes one way between two of them: found
    /// exactly, except of a function of one's own, which only running would tell: none.
    package var turns: [Double]? {
        switch self {
        case .hold: []
        case .bezier(let curve): curve.turns
        // A spring's speed is a sine that dies away: it's nothing at each top and bottom of its swing.
        case .spring(let bounce):
            bounce.amount > 0 ? Array(stride(from: Self.firstTop(bounce), to: 1, by: Self.firstTop(bounce))) : []
        case .function: nil
        }
    }

    /// When a spring that bounces is first at the top of its swing, as a share of its move.
    private static func firstTop(_ bounce: Bounce) -> Double {
        let damping = max(0.05, 1 - bounce.amount)
        return Double.pi / (6.9 / damping * (1 - damping * damping).squareRoot())
    }

    /// A damped spring, scaled so it has settled exactly at the end.
    private static func spring(_ u: Double, bounce: Bounce) -> Double {
        let damping = max(0.05, 1 - bounce.amount)
        let natural = 6.9 / damping  // settles to a thousandth of its distance by the end
        func position(_ t: Double) -> Double {
            if damping >= 1 { return 1 - Math.exp(-natural * t) * (1 + natural * t) }
            let damped = natural * (1 - damping * damping).squareRoot()
            return 1 - Math.exp(-damping * natural * t)
                * (Math.cos(damped * t) + damping * natural / damped * Math.sin(damped * t))
        }
        return u >= 1 ? 1 : position(u) / position(1)
    }
}

/// A curve given as a function, known by its name.
public struct CurveFunction: Hashable {
    public let name: String
    let progress: (Double) -> Double

    public static func == (a: CurveFunction, b: CurveFunction) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// A value over time: where it starts, then a chain of moves. ASAS's "newton": an animated number that holds its future
/// as a chain of curves. Time starts at the start of what holds the track; after its last move it keeps its last value.
public struct Track<Value: Interpolatable> {
    /// One move: to a value, over a length of time, along a curve.
    public struct Move {
        public let to: Value
        public let length: Length
        /// How the move's time is shaped: slow in, slow out, a spring.
        public let curve: Curve
        /// Which way it goes between its values: straight, bent, or smoothly through its neighbours.
        public let route: Route

        @usableFromInline init(to: Value, length: Length, curve: Curve, route: Route) {
            (self.to, self.length, self.curve, self.route) = (to, length, curve, route)
        }
    }

    public let start: Value
    public let moves: [Move]

    public init(_ start: Value) { (self.start, self.moves) = (start, []) }
    @usableFromInline init(start: Value, moves: [Move]) { (self.start, self.moves) = (start, moves) }

    /// The value after the last move.
    @inlinable public var end: Value { moves.last?.to ?? start }
    /// How long all the moves take.
    public var length: Length { moves.reduce(.zero) { $0 + $1.length } }

    public func move(to value: Value, over length: Length, _ curve: Curve) -> Track {
        adding(Move(to: value, length: length, curve: curve, route: .straight))
    }
    /// Moves bent towards a control value, as a ball thrown through the air bends towards the top of its arc.
    public func move(to value: Value, through control: Value, over length: Length, _ curve: Curve = .linear) -> Track {
        adding(Move(to: value, length: length, curve: curve, route: .through(control)))
    }
    /// Moves smoothly through each stop in turn: a spline, so speed carries across each stop instead of jumping.
    public func smooth(through stops: [Stop]) -> Track {
        let values = [end] + stops.map({ $0.value })
        let lengths = stops.map({ $0.after })
        return stops.indices.reduce(self) { track, index in
            let before =
                index > 0
                ? Neighbour(value: values[index - 1], gap: lengths[index - 1])
                : Neighbour(value: values[index], gap: lengths[index])
            let after =
                index < stops.count - 1
                ? Neighbour(value: values[index + 2], gap: lengths[index + 1])
                : Neighbour(value: values[index + 1], gap: lengths[index])
            return track.adding(
                Move(
                    to: values[index + 1], length: lengths[index], curve: .linear,
                    route: .smooth(before: before, after: after)))
        }
    }

    /// Whether no limit stops its value on the way, so its values transformed are its course transformed.
    @usableFromInline var preservesInterpolation: Bool {
        var from = start
        for move in moves {
            // Bent, it's made of in-betweens of its three values, and as far as its curve goes when that doesn't
            // overshoot; smooth, of its neighbours' too, and past them. It's asked of each two that are next to
            // each other.
            let (values, reach): ([Value], ClosedRange<Double>?) =
                switch move.route {
                case .straight: ([from, move.to], move.curve.reach)
                case .through(let control): ([from, control, move.to, from], move.curve.reach == 0...1 ? 0...1 : nil)
                case .smooth(let before, let after): ([before.value, from, move.to, after.value], nil)
                }
            let isPreserved = zip(values, values.dropFirst()).allSatisfy {
                Value.preservesInterpolation($0, $1, within: reach)
            }
            guard isPreserved else { return false }
            from = move.to
        }
        return true
    }

    private func adding(_ move: Move) -> Track { Track(start: start, moves: moves + [move]) }
    public func hold(for length: Length) -> Track { move(to: end, over: length, .hold) }
    /// Holds until a cue. The cue can't come before the moves so far end: a track only runs forward.
    public func hold(until cue: Cue) -> Track {
        guard let gap = Length(cue.moment.since(.start + length)) else {
            preconditionFailure("\(cue) comes before this track's moves end, at \(length)")
        }
        return hold(for: gap)
    }
    /// A move that starts at a cue, what the track has held until then: a key at a moment, as a film's are set against
    /// its sound. The cue can't come before the moves so far end.
    public func move(to value: Value, at cue: Cue, over length: Length, _ curve: Curve) -> Track {
        hold(until: cue).move(to: value, over: length, curve)
    }
    public func linear(to value: Value, at cue: Cue, over length: Length) -> Track {
        move(to: value, at: cue, over: length, .linear)
    }
    public func slowIn(to value: Value, at cue: Cue, over length: Length) -> Track {
        move(to: value, at: cue, over: length, .slowIn)
    }
    public func slowOut(to value: Value, at cue: Cue, over length: Length) -> Track {
        move(to: value, at: cue, over: length, .slowOut)
    }
    public func slowInOut(to value: Value, at cue: Cue, over length: Length) -> Track {
        move(to: value, at: cue, over: length, .slowInOut)
    }
    public func spring(to value: Value, at cue: Cue, over length: Length, bounce: Bounce = 0.3) -> Track {
        move(to: value, at: cue, over: length, .spring(bounce))
    }
    public func linear(to value: Value, over length: Length) -> Track { move(to: value, over: length, .linear) }
    public func slowIn(to value: Value, over length: Length) -> Track { move(to: value, over: length, .slowIn) }
    public func slowOut(to value: Value, over length: Length) -> Track { move(to: value, over: length, .slowOut) }
    public func slowInOut(to value: Value, over length: Length) -> Track { move(to: value, over: length, .slowInOut) }
    public func spring(to value: Value, over length: Length, bounce: Bounce = 0.3) -> Track {
        move(to: value, over: length, .spring(bounce))
    }

    /// The value at a moment measured from the track's start: before it, what it starts with. Which move a moment
    /// is in is found exactly; only how far through that move it is is a share.
    @inlinable public func value(at moment: Moment) -> Value { value(at: moment) { progress, _, _ in progress } }

    /// The same, how far through each move is reshaped: from its curve's progress and the moments the move is between.
    @inlinable
    func value(at moment: Moment, _ reshaped: (_ progress: Double, _ begins: Moment, _ ends: Moment) -> Double) -> Value
    {
        guard moment > .start else { return start }
        // Only the move the moment is in is worked out: the ones before it are just their lengths.
        var begins = Moment.start
        for index in moves.indices {
            let ends = begins + moves[index].length
            guard moment < ends else {
                begins = ends
                continue
            }
            let fraction = moment.since(begins) / moves[index].length.duration
            let progress = reshaped(moves[index].curve.progress(fraction), begins, ends)
            return moves[index].value(from: index > 0 ? moves[index - 1].to : start, at: progress)
        }
        return end
    }
}

extension Track {
    /// A keyframe a smooth course passes through: a value, reached this long after the one before.
    public struct Stop {
        public let value: Value
        public let after: Length

        public init(_ value: Value, after: Length) { (self.value, self.after) = (value, after) }
    }

    /// The keyframe beyond one end of a smooth move, and how far in time it lies from that end.
    public struct Neighbour {
        public let value: Value
        public let gap: Length

        @usableFromInline init(value: Value, gap: Length) { (self.value, self.gap) = (value, gap) }
    }

    /// The way a move goes from one value to the next.
    public enum Route {
        /// Straight.
        case straight
        /// Bent towards a control value: a quadratic Bézier.
        case through(Value)
        /// Part of a spline: shaped by the keyframes either side, so speed carries across the joints.
        case smooth(before: Neighbour, after: Neighbour)
    }
}

extension Track {
    /// The same track with every value it holds transformed: its start, where each move goes, and the values that bend
    /// or smooth its route; its timing stays. The course between values is the transformed course when the transform
    /// keeps in-betweens, as scaling and shifting do, and no limit stops a value on the way: `Animated.mapLinearly` asks.
    @inlinable public func map<Other>(_ transform: (Value) -> Other) -> Track<Other> {
        Track<Other>(
            start: transform(start),
            moves: moves.map { move in
                let route: Track<Other>.Route =
                    switch move.route {
                    case .straight: .straight
                    case .through(let control): .through(transform(control))
                    case .smooth(let before, let after):
                        .smooth(
                            before: .init(value: transform(before.value), gap: before.gap),
                            after: .init(value: transform(after.value), gap: after.gap))
                    }
                return .init(to: transform(move.to), length: move.length, curve: move.curve, route: route)
            })
    }
}

extension Track.Move {
    /// The value a fraction of the way along this move from `from`; the curve has already shaped the fraction.
    @inlinable func value(from: Value, at progress: Double) -> Value {
        switch route {
        case .straight:
            return Value.interpolate(from, to, progress)
        case .through(let control):
            // De Casteljau: the in-between of two in-betweens is a point on the curve.
            return Value.interpolate(
                Value.interpolate(from, control, progress), Value.interpolate(control, to, progress), progress)
        case .smooth(let before, let after):
            // Catmull-Rom timed by its keyframes, in Barry and Goldman's form, which needs only in-betweens.
            let (t0, t1, t2, t3) = (-before.gap.seconds, 0.0, length.seconds, length.seconds + after.gap.seconds)
            guard t2 > t1, t1 > t0, t3 > t2 else { return Value.interpolate(from, to, progress) }
            let t = progress * t2
            func between(_ a: Value, _ b: Value, _ ta: Double, _ tb: Double) -> Value {
                Value.interpolate(a, b, (t - ta) / (tb - ta))
            }
            let a1 = between(before.value, from, t0, t1)
            let a2 = between(from, to, t1, t2)
            let a3 = between(to, after.value, t2, t3)
            return between(between(a1, a2, t0, t2), between(a2, a3, t1, t3), t1, t2)
        }
    }
}
