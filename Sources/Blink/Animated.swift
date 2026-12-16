/// What a property of a mark is: a fixed value, a track, a function of time, or an input given with each frame.
public enum Animated<Value: Interpolatable>: Sendable {
    case constant(Value)
    case track(Track<Value>)
    /// Any value at all for a moment measured from the start of what holds the mark. Outputs that can't run Swift,
    /// such as the web, sample it.
    case function(@Sendable (Moment) -> Value)
    /// A value given with each frame: from a simulation, or from events as they happen.
    case input(InputKey<Value>)

    public func value(at moment: Moment, _ inputs: Inputs) -> Value {
        switch self {
        case .constant(let value): value
        case .track(let track): track.value(at: moment)
        case .function(let function): function(moment)
        case .input(let key): inputs[key]
        }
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

/// The name of a value given with each frame, and what it is when none is given.
public struct InputKey<Value: Interpolatable>: Sendable, Hashable {
    public let name: String
    public let fallback: Value

    public init(_ name: String, fallback: Value) { (self.name, self.fallback) = (name, fallback) }
    public static func == (a: InputKey, b: InputKey) -> Bool { a.name == b.name }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// The values given for one frame, each under its key.
public struct Inputs: Sendable {
    private let values: [String: any Sendable]

    public static let none = Inputs(values: [:])

    public subscript<Value>(key: InputKey<Value>) -> Value { values[key.name] as? Value ?? key.fallback }
    /// These inputs with one value given.
    public func with<Value>(_ key: InputKey<Value>, _ value: Value) -> Inputs {
        Inputs(values: values.merging([key.name: value]) { $1 })
    }
}
