/// How often a spring or a function of time is sampled.
public struct SamplesPerSecond: Hashable, ExpressibleByIntegerLiteral {
    public let count: Int

    public init?(_ count: Int) {
        guard count > 0 else { return nil }
        self.count = count
    }
    public init(integerLiteral count: Int) {
        precondition(count > 0, "sampling takes at least one sample a second")
        self.count = count
    }
}

/// A value's course over the whole scene: moments from its start to its end, a value at each, and the curve into
/// each value after the first.
struct Keys<Value> {
    private(set) var moments: [Moment]
    private(set) var values: [Value]
    private(set) var curves: [Bezier]
    /// Whether its keys are evenly spaced over the whole scene and joined by straight lines, as SVG takes an
    /// animation's values to be when it's told no times.
    private(set) var isEven: Bool

    static func constant(_ value: Value) -> Keys {
        Keys(moments: [.start], values: [value], curves: [], isEven: false)
    }
    /// These values at evenly spaced moments, from the scene's start to its end.
    static func even(_ moments: [Moment], _ values: [Value]) -> Keys {
        Keys(
            moments: moments, values: values, curves: Array(repeating: .linear, count: moments.count - 1),
            isEven: true)
    }
    /// Other values at the same moments.
    func with<Other>(_ values: [Other]) -> Keys<Other> {
        Keys<Other>(moments: moments, values: values, curves: curves, isEven: isEven)
    }
    func map<Other>(_ transform: (Value) -> Other) -> Keys<Other> { with(values.map(transform)) }
    mutating func add(_ moment: Moment, _ value: Value, _ curve: Bezier) {
        moments.append(moment)
        values.append(value)
        curves.append(curve)
        isEven = false
    }
}

/// How courses are read as keys a page animates by: over how long, how finely what has no keys of its own is
/// sampled, and the inputs. It knows nothing of what's drawn.
struct Keying {
    let length: Length
    /// The one moment that's shown, of a still.
    var still: Moment? = nil
    let sampling: SamplesPerSecond
    let inputs: Inputs
    var end: Moment { .start + length }
    /// A step too short to see, to put two values at one moment: a jump.
    static var instant: Length { .microseconds(100) }

    /// A property's course over the scene, for a mark whose own time is read through `timing`. Where SVG can't draw
    /// a move as one curve it's sampled, from `drawn` when the same course has a form that's cheaper to read.
    func keys<Value>(_ animated: Animated<Value>, sampling drawn: Animated<Value>? = nil, timing: Timing) -> Keys<
        Value
    > {
        if let still { return .constant(animated.value(at: timing.own(still, inputs), inputs)) }
        switch animated {
        case .constant(let value): return .constant(value)
        case .input(let key): return .constant(inputs[key])
        case .derived(let derived):
            return sampled(at: timing.onScene(derived.changes, until: end, inputs)) {
                derived.value(at: timing.own($0, inputs), inputs)
            }
        case .track(let track):
            // A track is written as it is while its layer's time is only shifted; otherwise it's read moment by
            // moment through the timing.
            guard let start = timing.shift else {
                return sampled(at: timing.onScene(animated.changes, until: end, inputs)) {
                    (drawn ?? animated).value(at: timing.own($0, inputs), inputs)
                }
            }
            var keys = Keys.constant(track.start)
            if start > .start { keys.add(start, track.start, .linear) }
            var (from, at) = (track.start, start)
            for move in track.moves {
                if at < end { add(move, from: from, at: at, of: drawn ?? animated, start: start, to: &keys) }
                (from, at) = (move.to, at + move.length)
            }
            if keys.moments[keys.moments.count - 1] < end { keys.add(end, track.end, .linear) }
            return keys
        }
    }

    /// One move of a track added to its course: as one curve when SVG can draw it, in pieces when it can't.
    private func add<Value>(
        _ move: Track<Value>.Move, from: Value, at moment: Moment, of animated: Animated<Value>, start: Moment,
        to keys: inout Keys<Value>
    ) {
        let finish = moment + move.length
        let fits = !(end < finish)
        let straight: Bool =
            switch move.route {
            case .straight: true
            case .through, .smooth: false
            }
        switch move.curve {
        case _ where move.length == .zero:
            keys.add(moment + Self.instant, move.to, .linear)
        case .hold where fits:
            keys.add(moment + (move.length - Self.instant), from, .linear)
            keys.add(finish, move.to, .linear)
        case .bezier(let curve) where fits && straight:
            keys.add(finish, move.to, curve)
        default:
            // A spring, a bent or smooth move, which go beyond what one SVG timing curve can say, or a move the
            // scene ends in the middle of.
            let stop = fits ? finish : end
            for index in 1...pieces(from: moment, to: stop) {
                let at = sampledMoment(index, from: moment, to: stop)
                keys.add(at, animated.value(at: Moment(sinceStart: at.since(start)), inputs), .linear)
            }
        }
    }

    /// A value read moment by moment over the whole scene: as often as it's sampled, and where it changes besides; just
    /// before a jump too, unless nothing jumps there, as at the end of a hold that keeps its value.
    func sampled<Value>(at changes: Changes, _ value: (Moment) -> Value) -> Keys<Value> {
        if let still { return .constant(value(still)) }
        let evenly = (0...pieces(from: .start, to: end)).map { sampledMoment($0, from: .start, to: end) }
        let step = Self.instant.duration
        // One a sample is as good as at needs none of its own.
        let changes = changes.filter { .start < $0 && !(end < $0) }
        // Both are in order, so the sample that could be as good as one is never before the last one's.
        var nearest = 0
        let turns = changes.moments.filter { turn in
            while nearest < evenly.count, !(turn.since(evenly[nearest]) < step) { nearest += 1 }
            return nearest == evenly.count || !(evenly[nearest].since(turn) < step)
        }
        let kept = changes.jumps.filter { jump in
            !Self.isSame(value(jump.advanced(by: .zero - step)), value(jump))
        }
        guard !turns.isEmpty || !kept.isEmpty else { return .even(evenly, evenly.map(value)) }
        let before = kept.map { $0.advanced(by: .zero - step) }.filter { .start < $0 }
        let all = Changes.merged(Changes.merged(evenly, turns), Changes.merged(before, kept))
        var keys = Keys.constant(value(all[0]))
        for moment in all.dropFirst() { keys.add(moment, value(moment), .linear) }
        return keys
    }

    /// Whether two values are known to be the same.
    private static func isSame<Value>(_ a: Value, _ b: Value) -> Bool {
        func same<Known: Equatable>(_ a: Known) -> Bool { a == (b as? Known) }
        return (a as? any Equatable).map { same($0) } ?? false
    }

    private func pieces(from: Moment, to: Moment) -> Int {
        max(2, Int((Length(clamping: to.since(from)).seconds * Double(sampling.count)).rounded(.up)))
    }

    private func sampledMoment(_ index: Int, from: Moment, to: Moment) -> Moment {
        from.advanced(by: max(.zero, to.since(from)) * index / pieces(from: from, to: to))
    }
}

extension Keys<String> {
    /// Its one value, when it never changes.
    var collapsed: Self { Set(values).count == 1 ? .constant(values[0]) : self }
}
