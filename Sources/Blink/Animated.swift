/// What a property of an element is: a fixed value, a track, a function of time, or an input given with each frame.
public enum Animated<Value: Interpolatable> {
    case constant(Value)
    case track(Track<Value>)
    /// Any value at all for a moment measured from the start of what holds the element. Renderers that can't run Swift,
    /// such as the web, sample it.
    case function((Moment) -> Value)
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

    /// The same course with every value transformed, as `Track.map` transforms a track's.
    public func map<Other>(_ transform: @escaping (Value) -> Other) -> Animated<Other> {
        switch self {
        case .constant(let value): .constant(transform(value))
        case .track(let track): .track(track.map(transform))
        case .function(let function): .function { transform(function($0)) }
        case .input(let key): .input(key.map(transform))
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
    func map<Other>(_ transform: @escaping (Value) -> Other) -> InputKey<Other> {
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
