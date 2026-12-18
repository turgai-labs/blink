/// A moment, in seconds from the start of a scene or of what holds an element. Never before the start.
public struct Moment: Hashable, Comparable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral,
    CustomStringConvertible
{
    public let seconds: Double

    /// A moment, if `seconds` is a finite time not before the start.
    public init?(seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        self.seconds = seconds
    }
    init(clamping seconds: Double) { self.seconds = seconds.isFinite ? max(0, seconds) : 0 }
    public init(floatLiteral seconds: Double) {
        precondition(seconds >= 0, "a moment is never before the start")
        self.seconds = seconds
    }
    public init(integerLiteral seconds: Int) { self.init(floatLiteral: Double(seconds)) }

    public static var start: Self { Moment(clamping: 0) }

    public static func + (moment: Moment, length: Length) -> Moment {
        Moment(clamping: moment.seconds + length.seconds)
    }
    public static func < (a: Moment, b: Moment) -> Bool { a.seconds < b.seconds }
    /// How long after an earlier moment this one is; none if it comes before it.
    public func since(_ earlier: Moment) -> Length? { Length(seconds: seconds - earlier.seconds) }
    /// How long after the start this moment is.
    public var sinceStart: Length { Length(clamping: seconds) }
    public var description: String { "\(seconds)s" }
}

/// How long something takes, in seconds. Never negative.
public struct Length: Hashable, Comparable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral,
    CustomStringConvertible
{
    public let seconds: Double

    /// A length, if `seconds` is finite and not negative.
    public init?(seconds: Double) {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        self.seconds = seconds
    }
    init(clamping seconds: Double) { self.seconds = seconds.isFinite ? max(0, seconds) : 0 }
    public init(floatLiteral seconds: Double) {
        precondition(seconds >= 0, "a length is never negative")
        self.seconds = seconds
    }
    public init(integerLiteral seconds: Int) { self.init(floatLiteral: Double(seconds)) }

    public static var zero: Self { Length(clamping: 0) }

    public static func + (a: Length, b: Length) -> Length { Length(clamping: a.seconds + b.seconds) }
    public static func < (a: Length, b: Length) -> Bool { a.seconds < b.seconds }
    /// The moment this long after the start.
    public var fromStart: Moment { Moment(clamping: seconds) }
    public var description: String { "\(seconds)s" }
}

/// A named moment moves can start from: moving the cue moves everything that starts there. ASAS (1982) named cues so
/// that "it can be quite easy to move cues around".
public struct Cue: Hashable, CustomStringConvertible {
    public let name: String
    public let moment: Moment

    public init(_ name: String, at moment: Moment) { (self.name, self.moment) = (name, moment) }
    /// A cue a fixed time after another: when that one moves, this one moves with it.
    public init(_ name: String, after cue: Cue, by gap: Length) { self.init(name, at: cue.moment + gap) }

    public var description: String { "\(name) at \(moment)" }
}

/// How many frames make a second.
public struct FrameRate: Hashable {
    public let perSecond: Int

    /// A frame rate, if it shows at least one frame a second.
    public init?(perSecond: Int) {
        guard perSecond > 0 else { return nil }
        self.perSecond = perSecond
    }
    private init(always perSecond: Int) { self.perSecond = perSecond }

    public static var fps24: Self { FrameRate(always: 24) }
    public static var fps30: Self { FrameRate(always: 30) }
    public static var fps60: Self { FrameRate(always: 60) }
    public static var fps120: Self { FrameRate(always: 120) }

    /// The moment a frame shows.
    public func moment(of frame: Frame) -> Moment { Moment(clamping: Double(frame.index) / Double(perSecond)) }
}

/// One picture of a scene. Only a scene makes its frames, so a frame is always one the scene has.
public struct Frame: Hashable, Comparable, CustomStringConvertible {
    public let index: Int

    init(index: Int) { self.index = index }

    public static func < (a: Frame, b: Frame) -> Bool { a.index < b.index }
    public var description: String { "frame \(index)" }
}

/// A moment can be a value over time itself: where a thing's own time is, at each moment of what holds it.
extension Moment: Interpolatable {
    public static func interpolate(_ from: Moment, _ to: Moment, _ progress: Double) -> Moment {
        Moment(clamping: .interpolate(from.seconds, to.seconds, progress))
    }
}

extension Moment: AnimatedConvertible { public var animated: Animated<Moment> { .constant(self) } }
