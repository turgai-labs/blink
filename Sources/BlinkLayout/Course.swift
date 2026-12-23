/// A value over time as layout works it out for a layer: where it is, where its anchor is, a line's point. Most are on
/// the layer's own time, as its tracks are. One that follows other elements is read at a moment of the scene's,
/// since that's the one moment every element shares: the others are wherever they are then, each by its own time.
/// So a value is asked for with both timings, the layer's own and the scene's, and neither is worked out from the
/// other.
public struct Course<Value: Interpolatable> {
    enum Storage {
        /// Over the layer's own time.
        case own(Animated<Value>)
        /// At a moment of the scene's: it follows things elsewhere in it.
        case following(Followed<Value>)
    }
    let storage: Storage

    init(_ storage: Storage) { self.storage = storage }

    static func own(_ animated: Animated<Value>) -> Course { Course(.own(animated)) }
    static func following(_ followed: Followed<Value>) -> Course { Course(.following(followed)) }

    /// Its animation, and the timing that's on, for a layer with a timing: a track on the layer's own time stays that
    /// track, and one that follows other elements is on the scene's. Where that one changes is found by these inputs, so
    /// the animation is to be read with the same ones.
    public func resolved(on timing: Timing, inputs: Inputs) -> (animation: Animated<Value>, timing: Timing) {
        switch storage {
        case .own(let animated): (animated, timing)
        case .following(let followed): (followed.onScene(inputs), .scene)
        }
    }

    /// Its value when the layer's own time and the scene's are at these moments.
    public func value(own: Moment, scene: Moment, _ inputs: Inputs) -> Value {
        switch storage {
        case .own(let animated): animated.value(at: own, inputs)
        case .following(let followed): followed.value(at: scene, inputs)
        }
    }

    /// The same in a picture, whose evaluation is shared by all of its layers.
    func value(own: Moment, scene: Moment, in picture: inout Evaluation) -> Value {
        switch storage {
        case .own(let animated): animated.value(at: own, picture.inputs)
        case .following(let followed): followed.value(at: scene, in: &picture)
        }
    }

    /// Its one value, when it has only one.
    public var constant: Value? {
        if case .own(.constant(let value)) = storage { value } else { nil }
    }

    /// Every value transformed, exactly, as `Animated.map` transforms them.
    public func map<Other: Interpolatable>(_ transform: @escaping (Value) -> Other) -> Course<Other> {
        switch storage {
        case .own(let animated): .own(animated.map(transform))
        case .following(let followed): .following(followed.map(transform))
        }
    }

    /// Every value transformed by a transform that keeps in-betweens in between, as `Animated.mapLinearly`: a track
    /// stays a track.
    public func mapLinearly<Other: Interpolatable>(_ transform: @escaping (Value) -> Other) -> Course<Other> {
        switch storage {
        case .own(let animated): .own(animated.mapLinearly(transform))
        case .following(let followed): .following(followed.map(transform))
        }
    }

    /// Where it changes in the scene, until a moment, for a layer with a timing.
    public func changes(_ timing: Timing, until end: Moment, _ inputs: Inputs) -> Changes {
        let (animation, timing) = resolved(on: timing, inputs: inputs)
        return timing.onScene(animation.changes, until: end, inputs)
    }
}

/// A value that follows things elsewhere in the scene: looked up in its space, at a moment of the scene's. In a picture
/// it's looked up with all the picture's others, so what they share is worked out once; read alone, on its own.
struct Followed<Value: Interpolatable> {
    private let space: Space
    private let read: (inout Evaluation, _ scene: Moment) -> Value
    /// Where it changes in the scene: worked out when it's asked for, as only an output that samples needs it.
    private let changes: (Inputs) -> Changes

    init(
        in space: Space, changes: @escaping (Inputs) -> Changes, _ read: @escaping (inout Evaluation, Moment) -> Value
    ) {
        (self.space, self.changes, self.read) = (space, changes, read)
    }

    func value(at scene: Moment, in picture: inout Evaluation) -> Value { read(&picture, scene) }

    func value(at scene: Moment, _ inputs: Inputs) -> Value {
        var evaluation = Evaluation(in: space, inputs)
        return read(&evaluation, scene)
    }

    /// Its course over the scene's time, for an output that writes one for these inputs: what it follows, and so where it
    /// changes, can be theirs to say.
    func onScene(_ inputs: Inputs) -> Animated<Value> {
        .function(changing: changes(inputs)) { value(at: $0, $1) }
    }

    func map<Other: Interpolatable>(_ transform: @escaping (Value) -> Other) -> Followed<Other> {
        Followed<Other>(in: space, changes: changes) { [read] in transform(read(&$0, $1)) }
    }
}
