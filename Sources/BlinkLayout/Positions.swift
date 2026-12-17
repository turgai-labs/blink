/// The layers of a scene as Core Animation keeps its own: a tree, each layer knowing its parent. Positions are worked
/// out here once every layer is placed, since an element can be placed where one made after it is. A point in the scene
/// or another element's place is converted through the layers between, as Core Animation's `convert(_:from:)` does.
/// While those layers hold still a point is one point and a placement's track stays a track, exact; when one moves, the
/// point is followed moment by moment.
struct LayerTree {
    private var parents: [Identity: Identity] = [:]
    private var slots: [Identity: Point] = [:]
    private var placements: [Identity: Animated<Placement>] = [:]
    private var anchors: [Identity: Anchor] = [:]
    private var sizes: [Identity: Animated<Size>] = [:]
    private var scales: [Identity: Animated<Scale>] = [:]
    private var rotations: [Identity: Animated<Angle>] = [:]
    /// When each layer's time starts, in scene time: After Effects' Start Time, set by the runs it's in.
    private var startTimes: [Identity: Moment] = [:]
    private var names: [String: Identity] = [:]
    private var positions: [Identity: Animated<Point>] = [:]
    private var resolving: Set<Identity> = []

    /// A layer: in a parent's space, or the scene's; its slot's point at its anchor; and its placement.
    mutating func add(
        _ identity: Identity, in parent: Identity?, slot: Point, placement: Animated<Placement>, anchor: Anchor,
        size: Animated<Size>, scale: Animated<Scale>, rotation: Animated<Angle>, startTime: Moment,
        named name: String?
    ) {
        parents[identity] = parent
        slots[identity] = slot
        placements[identity] = placement
        anchors[identity] = anchor
        sizes[identity] = size
        scales[identity] = scale
        rotations[identity] = rotation
        startTimes[identity] = startTime
        guard let name else { return }
        precondition(names[name] == nil, "two elements are named \"\(name)\"")
        names[name] = identity
    }

    /// Where a layer's anchor is in its parent's space, over its own time.
    mutating func position(of identity: Identity) -> Animated<Point> {
        if let known = positions[identity] { return known }
        guard let placement = placements[identity], let slot = slots[identity], let startTime = startTimes[identity]
        else { preconditionFailure("\(identity) wasn't placed") }
        precondition(resolving.insert(identity).inserted, "\(identity) is placed relative to where it is itself")
        defer { resolving.remove(identity) }

        let parent = parents[identity]
        let references = Set(placement.values.flatMap(\.weights.keys))
        let points = Dictionary(uniqueKeysWithValues: references.map { ($0, point(of: $0, slot: slot, in: parent)) })
        let still = points.compactMapValues(\.constant)
        let position: Animated<Point> =
            if still.count == points.count {
                placement.map { Self.sum($0, still) }
            } else {
                .function { moment in
                    Self.sum(
                        placement.value(at: moment, .none),
                        points.mapValues { $0.value(at: moment + startTime.sinceStart, .none) })
                }
            }
        positions[identity] = position
        return position
    }

    /// A placement worked out in the space of what holds a layer, over the layer's own time: what a line's points are.
    mutating func resolve(_ placement: Placement, for identity: Identity) -> Animated<Point> {
        guard let startTime = startTimes[identity] else { preconditionFailure("\(identity) wasn't placed") }
        let parent = parents[identity]
        let points = Dictionary(
            uniqueKeysWithValues: placement.weights.keys.map { ($0, point(of: $0, slot: .zero, in: parent)) })
        let still = points.compactMapValues(\.constant)
        if still.count == points.count { return .constant(Self.sum(placement, still)) }
        return .function { moment in
            Self.sum(placement, points.mapValues { $0.value(at: moment + startTime.sinceStart, .none) })
        }
    }

    private static func sum(_ placement: Placement, _ points: [Placement.Reference: Point]) -> Point {
        placement.weights.reduce(Point.zero) { sum, term in
            let point = points[term.key] ?? .zero
            return Point(x: sum.x + term.value * point.x, y: sum.y + term.value * point.y)
        }
    }

    /// A point a placement refers to, in its parent's space, over scene time.
    private mutating func point(of reference: Placement.Reference, slot: Point, in parent: Identity?) -> Animated<Point>
    {
        switch reference {
        case .slot: return .constant(slot)
        case .point(let point): return .constant(point)
        case .scene(let point): return convert(.constant(point), from: nil, to: parent)
        case .place(let name, let at):
            guard let other = names[name], let startTime = startTimes[other], let anchor = anchors[other],
                let size = sizes[other]?.onSceneTime(from: startTime),
                let scale = scales[other]?.onSceneTime(from: startTime),
                let rotation = rotations[other]?.onSceneTime(from: startTime)
            else { preconditionFailure("no element is named \"\(name)\"") }
            let position = position(of: other).onSceneTime(from: startTime)
            // Its position is its own anchor's point; another point of its frame is found from its frame.
            let point: Animated<Point>
            if let at {
                point = Self.framePoint(
                    at, position: position, anchor: anchor, size: size, scale: scale, rotation: rotation)
            } else {
                point = position
            }
            return convert(point, from: parents[other], to: parent)
        }
    }

    /// A point of a frame, from where its anchor is, how big it is, how much it's scaled and turned.
    private static func framePoint(
        _ point: Anchor, position: Animated<Point>, anchor: Anchor, size: Animated<Size>, scale: Animated<Scale>,
        rotation: Animated<Angle>
    ) -> Animated<Point> {
        func at(_ position: Point, _ size: Size, _ scale: Scale, _ rotation: Angle) -> Point {
            Transform(position: position, anchor: anchor, size: size, scale: scale, rotation: rotation)
                .apply(to: Point(x: point.x * size.width.points, y: point.y * size.height.points))
        }
        if let position = position.constant, let size = size.constant, let scale = scale.constant,
            let rotation = rotation.constant
        {
            return .constant(at(position, size, scale, rotation))
        }
        return .function { moment in
            at(
                position.value(at: moment, .none), size.value(at: moment, .none), scale.value(at: moment, .none),
                rotation.value(at: moment, .none))
        }
    }

    /// A point over scene time in one layer's space as a point in another's; none is the scene's.
    private mutating func convert(_ point: Animated<Point>, from source: Identity?, to destination: Identity?)
        -> Animated<Point>
    {
        let inScene = ancestors(of: source).reduce(point) { point, layer in
            through(layer, point) { transform, point in transform.apply(to: point) }
        }
        return ancestors(of: destination).reversed().reduce(inScene) { point, layer in
            through(layer, point) { transform, point in transform.inverse(of: point) }
        }
    }

    /// A layer and each layer holding it, innermost first.
    private func ancestors(of identity: Identity?) -> [Identity] {
        var chain: [Identity] = []
        var current = identity
        while let layer = current {
            chain.append(layer)
            current = parents[layer]
        }
        return chain
    }

    /// A point over scene time carried across a layer's transform: one point while both hold still.
    private mutating func through(
        _ layer: Identity, _ point: Animated<Point>, _ carry: @escaping (Transform, Point) -> Point
    ) -> Animated<Point> {
        guard let anchor = anchors[layer], let startTime = startTimes[layer],
            let size = sizes[layer]?.onSceneTime(from: startTime),
            let scale = scales[layer]?.onSceneTime(from: startTime),
            let rotation = rotations[layer]?.onSceneTime(from: startTime)
        else { preconditionFailure("\(layer) wasn't placed") }
        let position = position(of: layer).onSceneTime(from: startTime)
        if let point = point.constant, let at = position.constant, let size = size.constant, let scale = scale.constant,
            let rotation = rotation.constant
        {
            return .constant(
                carry(Transform(position: at, anchor: anchor, size: size, scale: scale, rotation: rotation), point))
        }
        return .function { moment in
            carry(
                Transform(
                    position: position.value(at: moment, .none), anchor: anchor, size: size.value(at: moment, .none),
                    scale: scale.value(at: moment, .none), rotation: rotation.value(at: moment, .none)),
                point.value(at: moment, .none))
        }
    }
}

/// Where a layer's space sits in its parent's: its anchor's place there, and how much it's scaled and turned around
/// it. What Core Animation keeps as a layer's position, anchor point, bounds and transform, for the transforms layout
/// has: a scale and a turn.
struct Transform {
    let position: Point
    /// The anchor, in the layer's own space.
    let anchor: Point
    let scale: Double
    let cos: Double
    let sin: Double

    init(position: Point, anchor: Anchor, size: Size, scale: Scale, rotation: Angle) {
        self.position = position
        self.anchor = Point(x: anchor.x * size.width.points, y: anchor.y * size.height.points)
        self.scale = scale.factor
        (cos, sin) = (rotation.cosine, rotation.sine)
    }

    func apply(to point: Point) -> Point {
        let (x, y) = (scale * (point.x - anchor.x), scale * (point.y - anchor.y))
        return Point(x: position.x + cos * x - sin * y, y: position.y + sin * x + cos * y)
    }
    /// A space scaled to nothing has no inside: every point in it is its anchor.
    func inverse(of point: Point) -> Point {
        guard scale > 0 else { return anchor }
        let (x, y) = (point.x - position.x, point.y - position.y)
        return Point(x: anchor.x + (cos * x + sin * y) / scale, y: anchor.y + (-sin * x + cos * y) / scale)
    }
}

extension Animated {
    /// Its one value, when it has only one.
    var constant: Value? {
        if case .constant(let value) = self { value } else { nil }
    }

    /// The course of a layer whose time starts at a moment of the scene's, on scene time; before it starts, its start.
    func onSceneTime(from start: Moment) -> Animated {
        if constant != nil || start == .start { return self }
        return .function { moment in value(at: moment.since(start)?.fromStart ?? .start, .none) }
    }

    /// The values it says it takes: a constant's, a track's start, each stop and each value bending its route; a
    /// function's or an input's at the start.
    var values: [Value] {
        switch self {
        case .constant(let value): return [value]
        case .track(let track):
            return [track.start]
                + track.moves.flatMap { move -> [Value] in
                    switch move.route {
                    case .straight: [move.to]
                    case .through(let control): [move.to, control]
                    case .smooth(let before, let after): [move.to, before.value, after.value]
                    }
                }
        case .function, .input: return [value(at: .start, .none)]
        }
    }
}
