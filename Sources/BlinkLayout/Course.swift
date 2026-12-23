/// A value over time as layout works it out for a layer: where it is, where its anchor is, a line's point. Most are on
/// the layer's own time, as its tracks are. One that follows other elements is read at a moment of the scene's,
/// since that's the one moment every element shares: the others are wherever they are then, each by its own time.
/// So a value is asked for with both timings, the layer's own and the scene's, and neither is worked out from the
/// other.
public enum Course<Value: Interpolatable> {
    /// Over the layer's own time.
    case own(Animated<Value>)
    /// At a moment of the scene's: it follows things elsewhere in it.
    case following(_ scene: Animated<Value>)

    /// Its value when the layer's own time and the scene's are at these moments.
    @inlinable public func value(own: Moment, scene: Moment, _ inputs: Inputs) -> Value {
        switch self {
        case .own(let animated): animated.value(at: own, inputs)
        case .following(let followed): followed.value(at: scene, inputs)
        }
    }

    /// Its one value, when it has only one.
    @inlinable public var constant: Value? {
        if case .own(.constant(let value)) = self { value } else { nil }
    }

    /// Every value transformed, exactly, as `Animated.map` transforms them.
    @inlinable public func map<Other: Interpolatable>(_ transform: @escaping (Value) -> Other) -> Course<Other> {
        switch self {
        case .own(let animated): .own(animated.map(transform))
        case .following(let followed): .following(followed.map(transform))
        }
    }

    /// Every value transformed by a transform that keeps in-betweens in between, as `Animated.mapLinearly`: a track
    /// stays a track.
    @inlinable public func mapLinearly<Other: Interpolatable>(_ transform: @escaping (Value) -> Other) -> Course<Other>
    {
        switch self {
        case .own(let animated): .own(animated.mapLinearly(transform))
        case .following(let followed): .following(followed.map(transform))
        }
    }

    /// The course on scene time, read through its layer's timing.
    func onScene(_ timing: Timing, until end: Moment) -> Animated<Value> {
        switch self {
        case .own(let animated): animated.onScene(timing, until: end)
        case .following(let followed): followed
        }
    }

    /// Where it changes in the scene, until a moment, for a layer with a timing.
    public func changes(_ timing: Timing, until end: Moment) -> Changes {
        switch self {
        case .own(let animated): timing.onScene(animated.changes, until: end)
        case .following(let followed): followed.changes
        }
    }
}
