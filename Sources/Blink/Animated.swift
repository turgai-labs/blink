/// What a property of an element is: a value over time. What it means is a function of a moment and the values given
/// with the frame; it's written as data, so each output reads it its own way, evaluated frame by frame or turned into
/// keyframes. It's an applicative functor: `constant` is pure, `map` and `combine` lift functions over it, and a value
/// made of others is an animated value too, as Fran's behaviours (Elliott and Hudak, 1997) are.
public enum Animated<Value: Interpolatable> {
    case constant(Value)
    case track(Track<Value>)
    /// A value given with each frame: from a simulation, or from events as they happen.
    case input(InputKey<Value>)
    /// Made from other values, or any function of time and the frame's inputs. An output that can't run Swift, as the
    /// web can't, samples it.
    case derived(Derived<Value>)

    @inlinable public func value(at moment: Moment, _ inputs: Inputs) -> Value {
        switch self {
        case .constant(let value): value
        case .track(let track): track.value(at: moment)
        case .input(let key): inputs[key]
        case .derived(let derived): derived.read(moment, inputs)
        }
    }

    /// Any value at all, from a moment measured from the start of what holds it and the values given with the frame.
    /// `moments` are where it changes course, if it knows: an output that samples it samples there.
    @inlinable public static func function(moments: [Moment] = [], _ read: @escaping (Moment, Inputs) -> Value)
        -> Animated
    {
        .derived(Derived(moments: moments, values: { [read(.start, .none)] }, read: read))
    }

    /// Any value at all, from a moment measured from the start of what holds it.
    @inlinable public static func function(_ read: @escaping (Moment) -> Value) -> Animated {
        function { moment, _ in read(moment) }
    }

    /// Whether it's the same at every moment.
    @inlinable public var isConstant: Bool {
        if case .constant = self { true } else { false }
    }

    /// Where its course changes, from its own start: a track's keys, and those of the values it's made of; none for a
    /// constant or an input.
    @inlinable public var moments: [Moment] {
        switch self {
        case .constant, .input: []
        case .track(let track): track.moves.reduce(into: [Moment.start]) { $0.append($0[$0.count - 1] + $1.length) }
        case .derived(let derived): derived.moments
        }
    }

    /// The values it says it takes: a constant's, a track's start, each stop and each value bending its route, those
    /// of the values it's made of; an input's fallback.
    @inlinable public var values: [Value] {
        switch self {
        case .constant(let value): [value]
        case .track(let track):
            [track.start]
                + track.moves.flatMap { move -> [Value] in
                    switch move.route {
                    case .straight: [move.to]
                    case .through(let control): [move.to, control]
                    case .smooth(let before, let after): [move.to, before.value, after.value]
                    }
                }
        case .input(let key): [key.fallback]
        case .derived(let derived): derived.values()
        }
    }

    // MARK: Functor and applicative

    /// Every value transformed, exactly: at every moment, what the transform makes of the value then. A track stays a
    /// track only where that's the same: use `mapLinearly` for a transform that keeps in-betweens in between.
    @inlinable public func map<Other>(_ transform: @escaping (Value) -> Other) -> Animated<Other> {
        switch self {
        case .constant(let value): .constant(transform(value))
        case .input(let key): .input(key.map(transform))
        case .track, .derived:
            .derived(
                Derived(
                    moments: moments, values: { values.map(transform) },
                    read: { transform(value(at: $0, $1)) }))
        }
    }

    /// Every value transformed by a transform that keeps in-betweens in between, as moving, scaling and adding do: a
    /// track stays a track, its every value transformed, so an output can write it as keyframes. One whose value a limit
    /// stops on the way, as a spring past an opacity of 1, is transformed as `map` does, after it's stopped.
    @inlinable public func mapLinearly<Other>(_ transform: @escaping (Value) -> Other) -> Animated<Other> {
        switch self {
        case .track(let track) where track.isFree: .track(track.map(transform))
        default: map(transform)
        }
    }

    /// Two values made one by a function of both: at every moment, what it makes of theirs then.
    @inlinable public static func combine<A, B>(
        _ a: Animated<A>, _ b: Animated<B>, _ combined: @escaping (A, B) -> Value
    ) -> Animated {
        if case .constant(let x) = a, case .constant(let y) = b { return .constant(combined(x, y)) }
        return .derived(
            Derived(
                moments: Derived<Value>.union(a.moments, b.moments),
                values: { a.values.flatMap { x in b.values.map { y in combined(x, y) } } },
                read: { combined(a.value(at: $0, $1), b.value(at: $0, $1)) }))
    }

    /// Two values made one by a function that keeps in-betweens of either in between, as adding and multiplying do: while
    /// one of them holds still, the other's track stays a track where `mapLinearly` keeps one. For Blink's own modules,
    /// as only who writes the function knows that it does.
    package static func combineLinearly<A, B>(
        _ a: Animated<A>, _ b: Animated<B>, _ combined: @escaping (A, B) -> Value
    ) -> Animated {
        switch (a, b) {
        case (.constant(let x), _): b.mapLinearly { combined(x, $0) }
        case (_, .constant(let y)): a.mapLinearly { combined($0, y) }
        default: combine(a, b, combined)
        }
    }

    /// Three values made one by a function of them all.
    @inlinable public static func combine<A, B, C>(
        _ a: Animated<A>, _ b: Animated<B>, _ c: Animated<C>, _ combined: @escaping (A, B, C) -> Value
    ) -> Animated {
        combine(Animated<Pair<A, B>>.combine(a, b) { Pair($0, $1) }, c) { pair, z in
            combined(pair.first, pair.second, z)
        }
    }

    // MARK: Time

    /// The same course, starting later: until then, its first value.
    @inlinable public func delayed(by length: Length) -> Animated {
        switch self {
        case .constant, .input: self
        case .track(let track):
            .track(
                Track(
                    start: track.start,
                    moves: [Track.Move(to: track.start, length: length, curve: .hold, route: .straight)] + track.moves))
        case .derived(let derived):
            .derived(
                Derived(
                    moments: [.start] + derived.moments.map { $0 + length }, values: derived.values,
                    read: { moment, inputs in
                        derived.read(moment < .start + length ? .start : moment - length, inputs)
                    }))
        }
    }

    /// This course until a moment, another's from then: a step.
    @inlinable public func switching(at moment: Moment, to other: Animated) -> Animated {
        .derived(
            Derived(
                moments: Derived<Value>.union(
                    moments.filter { $0 < moment } + [moment], other.moments.filter { moment < $0 }),
                values: { values + other.values },
                read: { $0 < moment ? value(at: $0, $1) : other.value(at: $0, $1) }))
    }

    /// Crossing from this course to another, as far as `progress` says at each moment, 0 all this and 1 all the other:
    /// what a transition does between what was and what is.
    @inlinable public func blending(to other: Animated, by progress: Animated<Double>) -> Animated {
        if case .constant(let from) = self, case .constant(let to) = other, case .track(let track) = progress {
            return .track(track.map { Value.interpolate(from, to, $0) })
        }
        return .derived(
            Derived(
                moments: Derived<Value>.union(Derived<Value>.union(moments, other.moments), progress.moments),
                values: { values + other.values },
                read: { Value.interpolate(value(at: $0, $1), other.value(at: $0, $1), progress.value(at: $0, $1)) }))
    }
}

extension Animated<Placement> {
    /// Moved by an offset, as it moves itself. An offset is only added, so what the placement refers to is all there is
    /// to know of it: its values are the placement's, not each of them with each of the offset's.
    func shifted(by offset: Animated<Point>) -> Animated {
        func shift(_ placement: Placement, _ point: Point) -> Placement { placement + .offset(x: point.x, y: point.y) }
        return switch (self, offset) {
        case (.constant(let still), _): offset.mapLinearly { shift(still, $0) }
        case (_, .constant(let still)): mapLinearly { shift($0, still) }
        default:
            .derived(
                Derived(
                    moments: Derived<Placement>.union(moments, offset.moments), values: { values },
                    read: { shift(value(at: $0, $1), offset.value(at: $0, $1)) }))
        }
    }
}

/// A value made from others, or any function of time: how to read it at a moment with the frame's inputs, where its
/// course changes, and the values it says it takes.
public struct Derived<Value> {
    public let moments: [Moment]
    @usableFromInline let values: () -> [Value]
    @usableFromInline let read: (Moment, Inputs) -> Value

    @usableFromInline
    init(moments: [Moment], values: @escaping () -> [Value], read: @escaping (Moment, Inputs) -> Value) {
        (self.moments, self.values, self.read) = (moments, values, read)
    }

    @inlinable public func value(at moment: Moment, _ inputs: Inputs) -> Value { read(moment, inputs) }

    /// Two lists of moments as one, in order, each once.
    @usableFromInline static func union(_ a: [Moment], _ b: [Moment]) -> [Moment] {
        (a + b).sorted(by: <).reduce(into: [Moment]()) { all, moment in
            if all.last.map({ $0 < moment }) ?? true { all.append(moment) }
        }
    }
}

/// Two values held together, so `combine` can make three of two: interpolated part by part.
@usableFromInline
struct Pair<A: Interpolatable, B: Interpolatable>: Interpolatable {
    @usableFromInline let first: A
    @usableFromInline let second: B

    @inlinable init(_ first: A, _ second: B) { (self.first, self.second) = (first, second) }

    @inlinable static func interpolate(_ from: Pair, _ to: Pair, _ progress: Double) -> Pair {
        Pair(A.interpolate(from.first, to.first, progress), B.interpolate(from.second, to.second, progress))
    }
}

extension Animated: ExpressibleByFloatLiteral where Value: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Value.FloatLiteralType) { self = .constant(Value(floatLiteral: value)) }
}
extension Animated: ExpressibleByIntegerLiteral where Value: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Value.IntegerLiteralType) { self = .constant(Value(integerLiteral: value)) }
}

/// Anything a property can be given: a plain value, a track, or `Animated` itself.
public protocol AnimatedConvertible<Value> {
    associatedtype Value: Interpolatable
    var animated: Animated<Value> { get }
}

extension Animated: AnimatedConvertible { public var animated: Animated<Value> { self } }
extension Track: AnimatedConvertible { public var animated: Animated<Value> { .track(self) } }
extension Point: AnimatedConvertible { public var animated: Animated<Point> { .constant(self) } }
extension Size: AnimatedConvertible { public var animated: Animated<Size> { .constant(self) } }
extension Distance: AnimatedConvertible { public var animated: Animated<Distance> { .constant(self) } }
extension Scale: AnimatedConvertible { public var animated: Animated<Scale> { .constant(self) } }
extension Opacity: AnimatedConvertible { public var animated: Animated<Opacity> { .constant(self) } }
extension Color: AnimatedConvertible { public var animated: Animated<Color> { .constant(self) } }
extension Angle: AnimatedConvertible { public var animated: Animated<Angle> { .constant(self) } }
extension Placement: AnimatedConvertible { public var animated: Animated<Placement> { .constant(self) } }
extension Extent: AnimatedConvertible { public var animated: Animated<Extent> { .constant(self) } }

/// The name of a value given with each frame, and what it is when none is given.
public struct InputKey<Value: Interpolatable>: Hashable {
    public let name: String
    public let fallback: Value
    /// How the value is read from what's given: as given, or transformed after.
    private let read: (Inputs) -> Value

    public init(_ name: String, fallback: Value) {
        (self.name, self.fallback) = (name, fallback)
        read = { inputs in inputs.values[name] as? Value ?? fallback }
    }
    private init(name: String, fallback: Value, read: @escaping (Inputs) -> Value) {
        (self.name, self.fallback, self.read) = (name, fallback, read)
    }

    /// The same input, its value transformed as it's read.
    @usableFromInline func map<Other>(_ transform: @escaping (Value) -> Other) -> InputKey<Other> {
        let read = read
        return InputKey<Other>(name: name, fallback: transform(fallback), read: { transform(read($0)) })
    }
    func value(in inputs: Inputs) -> Value { read(inputs) }
    public static func == (a: InputKey, b: InputKey) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// The values given for one frame, each under its key.
public struct Inputs {
    fileprivate let values: [String: Any]

    public static var none: Inputs { Inputs(values: [:]) }

    public subscript<Value>(key: InputKey<Value>) -> Value { key.value(in: self) }
    /// These inputs with one value given.
    public func with<Value>(_ key: InputKey<Value>, _ value: Value) -> Inputs {
        Inputs(values: values.merging([key.name: value]) { $1 })
    }
}
