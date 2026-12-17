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
            let overlap = min(scenes[index].transition?.length.seconds ?? 0, before.length.seconds)
            starts.append(starts[index - 1] + (Length(seconds: before.length.seconds - overlap) ?? .zero))
        }
        let length = zip(scenes, starts).map { $1 + $0.length }.max() ?? .start
        let nodes = scenes.indices.map { index in
            Self.node(
                scenes[index], at: starts[index], in: size,
                removal: index + 1 < scenes.count ? scenes[index + 1].transition : nil)
        }
        scene = Scene(size: size, rate: rate, length: length.sinceStart, background: background, nodes: nodes)
    }

    /// A scene in the group: a run from its start for its length, holding its background and its elements in a frame
    /// as big as the scene, so an element bigger than the scene doesn't move its points. It comes in and goes out as its
    /// transitions say.
    static func node(_ scene: Scene, at start: Moment, in size: Size, removal: Scene.Transitioned?) -> Node {
        let insertion = scene.transition
        let held =
            Length(
                seconds: scene.length.seconds - (insertion?.length.seconds ?? 0) - (removal?.length.seconds ?? 0))
            ?? .zero
        func course<Value: Interpolatable & Equatable>(
            _ identity: Value, insertion insertionValue: (Transition) -> Value,
            removal removalValue: (Transition) -> Value
        ) -> Animated<Value> {
            let comesIn = insertion.map { insertionValue($0.transition) } ?? identity
            let goesOut = removal.map { removalValue($0.transition) } ?? identity
            guard comesIn != identity || goesOut != identity else { return .constant(identity) }
            var track = Track(comesIn)
            if let insertion { track = track.move(to: identity, over: insertion.length, insertion.curve) }
            track = track.hold(for: held)
            if let removal { track = track.move(to: goesOut, over: removal.length, removal.curve) }
            return .track(track)
        }
        // How far past an edge of the group a scene is: a whole width or height.
        func shift(_ edge: Edge?) -> Point {
            switch edge {
            case .none: .zero
            case .leading: Point(x: -size.width.points, y: 0)
            case .trailing: Point(x: size.width.points, y: 0)
            case .top: Point(x: 0, y: -size.height.points)
            case .bottom: Point(x: 0, y: size.height.points)
            }
        }
        let shifted = course(Point.zero, insertion: { shift($0.insertionEdge) }, removal: { shift($0.removalEdge) })
        let group = Node(
            .frame(
                width: scene.size.width, height: scene.size.height, alignment: .center,
                Box().fill(scene.background)._nodes + scene.nodes)
        )
        .changed {
            // In its place in the middle, shifted while it comes in or goes out.
            $0.placement = shifted.map { .inLayout + .offset(x: $0.x, y: $0.y) }
            $0.scale = course(Scale.none, insertion: { $0.insertionScale }, removal: { $0.removalScale })
            $0.opacity = course(Opacity.solid, insertion: { $0.insertionOpacity }, removal: { $0.removalOpacity })
        }
        return Node(.run(Run.Window(start: start, end: .after(scene.length)), [group]))
    }
}

/// How one scene gives way to the next, over the length of time they overlap: SwiftUI's transitions, for scenes. A
/// transition says how a scene looks off stage, faded, scaled or past an edge: on insertion the scene coming in comes
/// from that look, on removal the scene going out goes to it. It's given to the scene coming in, as SwiftUI gives one to
/// a view that appears.
public struct Transition: Hashable {
    let insertionOpacity: Opacity
    let insertionScale: Scale
    let insertionEdge: Edge?
    let removalOpacity: Opacity
    let removalScale: Scale
    let removalEdge: Edge?

    init(
        insertionOpacity: Opacity = .solid, insertionScale: Scale = .none, insertionEdge: Edge? = nil,
        removalOpacity: Opacity = .solid, removalScale: Scale = .none, removalEdge: Edge? = nil
    ) {
        (self.insertionOpacity, self.insertionScale, self.insertionEdge) = (
            insertionOpacity, insertionScale, insertionEdge
        )
        (self.removalOpacity, self.removalScale, self.removalEdge) = (removalOpacity, removalScale, removalEdge)
    }

    /// No change: a cut.
    public static var identity: Self { Transition() }
    /// A cross dissolve: the scene coming in fades in over the one going out.
    public static var opacity: Self { Transition(insertionOpacity: .unseen) }
    /// The scene coming in slides in from an edge, over the one going out.
    public static func move(edge: Edge) -> Transition { Transition(insertionEdge: edge) }
    /// The scene coming in slides in from an edge and pushes the one going out off the opposite edge.
    public static func push(from edge: Edge) -> Transition {
        Transition(insertionEdge: edge, removalEdge: edge.opposite)
    }
    /// The scene coming in grows from a scale, over the one going out.
    public static func scale(_ from: Scale = Scale(clamping: 0)) -> Transition { Transition(insertionScale: from) }

    /// One transition for the scene coming in, another for the one going out, which goes to the look the second
    /// would come in from.
    public static func asymmetric(insertion: Transition, removal: Transition) -> Transition {
        Transition(
            insertionOpacity: insertion.insertionOpacity, insertionScale: insertion.insertionScale,
            insertionEdge: insertion.insertionEdge, removalOpacity: removal.insertionOpacity,
            removalScale: removal.insertionScale, removalEdge: removal.insertionEdge)
    }

    /// Both at once: opacities and scales multiplied, the other's edge where this has none.
    public func combined(with other: Transition) -> Transition {
        Transition(
            insertionOpacity: insertionOpacity * other.insertionOpacity,
            insertionScale: insertionScale * other.insertionScale, insertionEdge: insertionEdge ?? other.insertionEdge,
            removalOpacity: removalOpacity * other.removalOpacity, removalScale: removalScale * other.removalScale,
            removalEdge: removalEdge ?? other.removalEdge)
    }
}

/// A side of a scene.
public enum Edge: Hashable {
    case top, leading, bottom, trailing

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
    /// A transition as a scene in a group comes in with it: what, for how long, along which curve.
    struct Transitioned {
        let transition: Transition
        let length: Length
        let curve: Curve
    }

    /// How the scene comes in, after the one before it in a group, or from the group's background when it's first.
    public func transition(_ transition: Transition, over length: Length, _ curve: Curve = .slowInOut) -> Scene {
        var scene = self
        scene.transition = Transitioned(transition: transition, length: length, curve: curve)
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
