/// Scenes one after another, as one scene: a scene starts as the one before it ends, or earlier, by the length of the
/// transition it comes in with, as Remotion's `TransitionSeries` overlaps its sequences. Each scene keeps its own time,
/// background and coordinates; one smaller or bigger than the group sits in its middle, as a precomp of another size
/// sits in an After Effects composition.
public struct SceneGroup {
    /// The whole group as one scene: what renderers take.
    public let scene: Scene

    public init(
        size: Size = .hd1080, rate: FrameRate = .fps60, background: Color = .black,
        @SceneBuilder _ scenes: () -> [Scene]
    ) {
        let scenes = scenes()
        // A scene starts as the one before ends, less the transition it comes in with, which can't overlap more than
        // the scene before lasts.
        let starts = scenes.indices.reduce(into: [Moment]()) { starts, index in
            guard index > 0 else { return starts.append(.start) }
            let before = scenes[index - 1]
            let overlap = min(scenes[index].transition?.length ?? .zero, before.length)
            starts.append(starts[index - 1] + (before.length - overlap))
        }
        let end = zip(scenes, starts).map { $1 + $0.length }.max() ?? .start
        let nodes = scenes.indices.map { index in
            Self.node(
                scenes[index], at: starts[index], in: size,
                removal: index + 1 < scenes.count ? scenes[index + 1].transition : nil)
        }
        scene = Scene(
            size: size, rate: rate, length: Length(clamping: end.sinceStart), background: background, nodes: nodes)
    }

    /// A scene in the group: a run from its start for its length, holding its background and its elements in a frame
    /// as big as the scene, so an element bigger than the scene doesn't move its points. It comes in and goes out as its
    /// transitions say.
    static func node(_ scene: Scene, at start: Moment, in size: Size, removal: Transitioning?) -> Node {
        func course<Value: Interpolatable & Equatable>(_ unchanged: Value, _ value: (Transition.Look) -> Value)
            -> Animated<Value>
        {
            Transition.course(
                unchanged, lasting: scene.length, insertion: scene.transition, removal: removal, value)
        }
        // How far past an edge of the group a scene is: a whole width or height.
        let shifted = course(Point.zero) { look in
            let outward = look.edge?.outward ?? .zero
            return Point(
                x: outward.x * size.width.points + look.offset.x, y: outward.y * size.height.points + look.offset.y)
        }
        let group = Node(
            .frame(
                width: scene.size.width, height: scene.size.height, alignment: .center,
                Rectangle().fill(scene.background)._nodes + scene.nodes)
        )
        .changed {
            // In its place in the middle, shifted while it comes in or goes out.
            $0.placement = shifted.mapLinearly { .inLayout + .offset(x: $0.x, y: $0.y) }
            $0.scale = course(Scale.none) { $0.scale }
            $0.opacity = course(Opacity.solid) { $0.opacity }
        }
        // A scene comes and goes as a run's elements do: in over its own transition, and out from when the next starts,
        // over the next one's. So what's matched in both, by its id, is carried from the one to the other.
        let coming = scene.transition.map { (curve: $0.curve, length: min($0.length, scene.length)) }
        let going = removal.map { (curve: $0.curve, length: min($0.length, scene.length)) }
        let change = Run.Change(
            curve: coming?.curve ?? .linear, length: coming?.length ?? .zero,
            removal: going ?? (coming?.curve ?? .linear, coming?.length ?? .zero),
            cut: going.map { scene.length - $0.length })
        return Node(.run(Run.Window(start: start, end: .after(scene.length)), [group])).changed { $0.change = change }
    }
}

/// How something comes in and goes out: SwiftUI's transitions. A transition says how it looks off stage, faded, scaled
/// or past an edge: it comes in from its insertion's look and goes out to its removal's. An element in a run comes in
/// as the run starts and goes out as it's cut, over the run's animation; a scene in a group comes in over the time it
/// overlaps the scene before, which goes out over the same time, as the transition the scene comes in with says.
public struct Transition: Hashable, Sendable {
    /// How something looks off stage.
    struct Look: Hashable, Sendable {
        var opacity: Opacity = .solid
        var scale: Scale = .none
        /// The edge it's past, by its whole width or height; none when it's in its place.
        var edge: Edge? = nil
        /// How far from its place it is, in points.
        var offset: Point = .zero

        /// Both at once: opacities and scales multiplied, the other's edge where this has none, as far from its place
        /// as both together.
        func combined(with other: Look) -> Look {
            Look(
                opacity: opacity * other.opacity, scale: scale * other.scale, edge: edge ?? other.edge,
                offset: Point(x: offset.x + other.offset.x, y: offset.y + other.offset.y))
        }
    }

    let insertion: Look
    let removal: Look

    init(insertion: Look, removal: Look) { (self.insertion, self.removal) = (insertion, removal) }
    /// The same look coming in and going out.
    init(_ look: Look) { self.init(insertion: look, removal: look) }

    /// No change: a cut.
    public static var identity: Self { Transition(Look()) }
    /// Fading in from unseen, and out to it.
    public static var opacity: Self { Transition(Look(opacity: .unseen)) }
    /// Coming in from past an edge, and going out past it.
    public static func move(edge: Edge) -> Transition { Transition(Look(edge: edge)) }
    /// Coming in from past an edge, and going out past the opposite one: what comes in pushes what goes out.
    public static func push(from edge: Edge) -> Transition {
        Transition(insertion: Look(edge: edge), removal: Look(edge: edge.opposite))
    }
    /// Coming in from so far off its place, and going out to there, as SwiftUI's `offset`: a set distance, where
    /// `move` goes by its own size.
    public static func offset(x: Double = 0, y: Double = 0) -> Transition {
        Transition(Look(offset: Point(x: x.isFinite ? x : 0, y: y.isFinite ? y : 0)))
    }
    /// Growing from a scale, and shrinking to it.
    public static func scale(_ from: Scale = Scale(clamping: 0)) -> Transition { Transition(Look(scale: from)) }

    /// Coming in as one transition does, going out as another does.
    public static func asymmetric(insertion: Transition, removal: Transition) -> Transition {
        Transition(insertion: insertion.insertion, removal: removal.removal)
    }

    /// Both at once.
    public func combined(with other: Transition) -> Transition {
        Transition(insertion: insertion.combined(with: other.insertion), removal: removal.combined(with: other.removal))
    }

    /// A look over something's time as it comes in and goes out: from its insertion's look to itself, held, then to
    /// its removal's, ending as its time does. Unchanged when neither changes it.
    static func course<Value: Interpolatable & Equatable>(
        _ unchanged: Value, lasting length: Length, insertion: Transitioning?, removal: Transitioning?,
        _ value: (Look) -> Value
    ) -> Animated<Value> {
        let from = insertion.map { value($0.transition.insertion) } ?? unchanged
        let to = removal.map { value($0.transition.removal) } ?? unchanged
        guard from != unchanged || to != unchanged else { return .constant(unchanged) }
        var track = Track(from)
        if let insertion { track = track.move(to: unchanged, over: insertion.length, insertion.curve) }
        track = track.hold(for: length - (insertion?.length ?? .zero) - (removal?.length ?? .zero))
        if let removal { track = track.move(to: to, over: removal.length, removal.curve) }
        return .track(track)
    }
}

/// A transition as something comes in or goes out with it: what, for how long, along which curve.
struct Transitioning {
    let transition: Transition
    let length: Length
    let curve: Curve
}

/// A side of a scene or an element.
public enum Edge: Hashable, Sendable {
    case top, leading, bottom, trailing

    /// The way out past it, as a share of a width across and a height down.
    var outward: Point {
        switch self {
        case .leading: Point(x: -1, y: 0)
        case .trailing: Point(x: 1, y: 0)
        case .top: Point(x: 0, y: -1)
        case .bottom: Point(x: 0, y: 1)
        }
    }

    public var opposite: Edge {
        switch self {
        case .top: .bottom
        case .leading: .trailing
        case .bottom: .top
        case .trailing: .leading
        }
    }
}

extension Scene {
    /// How the scene comes in, after the one before it in a group, or from the group's background when it's first.
    public func transition(_ transition: Transition, over length: Length, _ curve: Curve = .slowInOut) -> Scene {
        var scene = self
        scene.transition = Transitioning(transition: transition, length: length, curve: curve)
        return scene
    }
}

@resultBuilder
public enum SceneBuilder {
    public static func buildExpression(_ scene: Scene) -> [Scene] { [scene] }
    public static func buildBlock(_ parts: [Scene]...) -> [Scene] { parts.flatMap { $0 } }
    public static func buildOptional(_ scenes: [Scene]?) -> [Scene] { scenes ?? [] }
    public static func buildEither(first scenes: [Scene]) -> [Scene] { scenes }
    public static func buildEither(second scenes: [Scene]) -> [Scene] { scenes }
    public static func buildArray(_ parts: [[Scene]]) -> [Scene] { parts.flatMap { $0 } }
}
