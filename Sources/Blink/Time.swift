/// A point in a time: a scene's, or an element's own. It's kept as how long after that time's start it is, exactly,
/// as Swift's `Duration` is; before the start is a moment too. Moments are compared and moved exactly: a number of
/// seconds is read from one only for a share of something, or to hand to what takes seconds.
public struct Moment: Hashable, Comparable, CustomStringConvertible, Sendable {
    /// How long after the start it is; negative before it.
    public let sinceStart: Duration

    public init(sinceStart: Duration) { self.sinceStart = sinceStart }

    public static var start: Self { Moment(sinceStart: .zero) }
    public static func seconds(_ seconds: some BinaryInteger) -> Moment { Moment(sinceStart: .seconds(seconds)) }
    /// A moment written in seconds with a fraction, taken to the nearest nanosecond: 2.8 is 2800 milliseconds
    /// exactly, where the `Double` nearest 2.8 is a hair short of it and would fall in the frame before.
    public static func seconds(_ seconds: Double) -> Moment {
        Moment(sinceStart: .nanoseconds(Int64((seconds * 1_000_000_000).rounded())))
    }
    public static func milliseconds(_ milliseconds: some BinaryInteger) -> Moment {
        Moment(sinceStart: .milliseconds(milliseconds))
    }

    public static func + (moment: Moment, length: Length) -> Moment { moment.advanced(by: length.duration) }
    public static func - (moment: Moment, length: Length) -> Moment { moment.advanced(by: .zero - length.duration) }
    /// The moment so long after this one; before it when that's negative.
    public func advanced(by duration: Duration) -> Moment { Moment(sinceStart: sinceStart + duration) }
    /// How long after another moment this one is; negative when it comes before it.
    public func since(_ other: Moment) -> Duration { sinceStart - other.sinceStart }
    public static func < (a: Moment, b: Moment) -> Bool { a.sinceStart < b.sinceStart }

    /// Seconds since the start, to the nearest a `Double` holds.
    public var seconds: Double { sinceStart.seconds }
    public var description: String { "\(seconds)s" }
}

/// How long something takes: a move, a scene, a clip. Never negative, which the gap between two moments can be and
/// this can't. Kept exactly, as a moment is.
public struct Length: Hashable, Comparable, CustomStringConvertible, Sendable {
    /// As Swift's `Duration`; never negative.
    public let duration: Duration

    /// A length, if `duration` isn't negative.
    public init?(_ duration: Duration) {
        guard duration >= .zero else { return nil }
        self.duration = duration
    }
    /// As long as `duration`, or no time when that's negative.
    package init(clamping duration: Duration) { self.duration = max(.zero, duration) }

    public static var zero: Self { Length(clamping: .zero) }
    public static func seconds(_ seconds: some BinaryInteger) -> Length { Length(always: .seconds(seconds)) }
    /// A length written in seconds with a fraction, taken to the nearest nanosecond, as a moment is.
    public static func seconds(_ seconds: Double) -> Length {
        Length(always: .nanoseconds(Int64((seconds * 1_000_000_000).rounded())))
    }
    public static func milliseconds(_ milliseconds: some BinaryInteger) -> Length {
        Length(always: .milliseconds(milliseconds))
    }
    public static func microseconds(_ microseconds: some BinaryInteger) -> Length {
        Length(always: .microseconds(microseconds))
    }
    private init(always duration: Duration) {
        precondition(duration >= .zero, "a length is never negative")
        self.duration = duration
    }

    public static func + (a: Length, b: Length) -> Length { Length(clamping: a.duration + b.duration) }
    /// What's left of one length after another; no time when the other is longer.
    public static func - (a: Length, b: Length) -> Length { Length(clamping: a.duration - b.duration) }
    public static func < (a: Length, b: Length) -> Bool { a.duration < b.duration }

    /// In seconds, to the nearest a `Double` holds.
    public var seconds: Double { duration.seconds }
    public var description: String { "\(seconds)s" }
}

extension Duration {
    /// In seconds, to the nearest a `Double` holds: for a share of something, never to compare times by.
    var seconds: Double { self / .seconds(1) }

    /// This long, a number of times over: worked out in whole attoseconds, to the one below, so half of an instant
    /// short of four seconds is short of two. A `Double` is a whole number times a power of two, and that's what it's
    /// multiplied by; only a time too long for that, hours at an odd rate, goes through a `Double`.
    package func scaled(by factor: Double) -> Duration {
        guard factor.isFinite, factor != 0 else { return .zero }
        guard factor.isNormal else { return self * factor }
        let whole = Int128(factor.significandBitPattern | (1 << 52)) * (factor < 0 ? -1 : 1)
        let power = Int(factor.exponent) - 52
        let (product, overflowed) = attoseconds.multipliedReportingOverflow(by: whole)
        guard !overflowed else { return self * factor }
        if power >= 0 {
            guard power < 64, product.magnitude.leadingZeroBitCount > power + 1 else { return self * factor }
            return Duration(attoseconds: product << Int128(power))
        }
        return Duration(attoseconds: -power >= 127 ? (product < 0 ? -1 : 0) : product >> Int128(-power))
    }

    /// What's left of it after as many whole lengths as fit, counted from zero going either way: never negative.
    package func remainder(dividingBy length: Length) -> Duration {
        let left = attoseconds % length.duration.attoseconds
        return Duration(attoseconds: left < 0 ? left + length.duration.attoseconds : left)
    }
}

public struct Cue: Hashable, CustomStringConvertible, Sendable {
    public let name: String
    public let moment: Moment

    public init(_ name: String, at moment: Moment) { (self.name, self.moment) = (name, moment) }
    /// A cue a fixed time after another: when that one moves, this one moves with it.
    public init(_ name: String, after cue: Cue, by gap: Length) { self.init(name, at: cue.moment + gap) }

    public var description: String { "\(name) at \(moment)" }
}

/// A beat's pace, for a scene cut to music: so many beats a minute, the first at a moment of the scene. It names a
/// moment by its beat, as a score does by its bar, so what's cued on a beat is still on it when the tempo's another.
public struct Tempo: Hashable, Sendable {
    public let beatsPerMinute: Double
    /// When beat 0 is.
    public let first: Moment

    /// A tempo, if it has a pace: more than no beats a minute.
    public init?(beatsPerMinute: Double, first: Moment = .start) {
        guard beatsPerMinute.isFinite, beatsPerMinute > 0 else { return nil }
        (self.beatsPerMinute, self.first) = (beatsPerMinute, first)
    }

    /// How long so many beats last.
    public func length(beats: Double) -> Length { .seconds((beats.isFinite ? max(0, beats) : 0) * 60 / beatsPerMinute) }
    /// When a beat is, counted from 0: a fraction is between two.
    public func moment(ofBeat beat: Double) -> Moment { first + length(beats: beat) }
    /// A cue on a beat.
    public func cue(_ name: String, onBeat beat: Double) -> Cue { Cue(name, at: moment(ofBeat: beat)) }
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
    /// When a frame is: exactly, to the attosecond before.
    public func moment(of frame: Frame) -> Moment { Moment(sinceStart: .seconds(frame.index) / perSecond) }
    /// Which frame a moment is in: the last one that isn't after it. Counted in whole numbers, so a frame's own
    /// moment is in that frame.
    public func index(at moment: Moment) -> Int {
        let second = Duration.seconds(1).attoseconds
        let scaled = (moment.sinceStart.attoseconds + 1) * Int128(perSecond) - 1
        return Int(scaled >= 0 ? scaled / second : (scaled - second + 1) / second)
    }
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
        progress == 0 ? from : progress == 1 ? to : from.advanced(by: to.since(from).scaled(by: progress))
    }
    public static func preservesInterpolation(_ from: Moment, _ to: Moment, within reach: ClosedRange<Double>?) -> Bool
    {
        true
    }
}

extension Moment: AnimatedConvertible { public var animated: Animated<Moment> { .constant(self) } }
