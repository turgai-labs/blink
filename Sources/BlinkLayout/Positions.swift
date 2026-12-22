/// How a layer's own time is read from the scene's, as Core Animation's timing is of a layer's: every run it's in,
/// applied going down. It isn't a clock, a source of now: the moment is always given. Time is only ever read this way,
/// from the scene's to a layer's, never back, so a time that's held, eased or run back is read as one that's shifted.
public struct Timing {
    /// When its time starts in the scene's, while every run it's in only shifts it; none once one does more.
    public let shift: Moment?
    /// Its own moment at a moment of the scene's; before its time starts, its first.
    public let own: (_ scene: Moment) -> Moment
    /// Its own moment at a moment of the scene's, while every run it's in shows; none while one doesn't.
    public let shown: (_ scene: Moment, Inputs) -> Moment?

    /// The scene's own time, read as it is.
    public static var scene: Timing { Timing(shift: .start, own: { $0 }, shown: { scene, _ in scene }) }

    /// The timing of what's in a run held by what has this timing.
    public func inside(_ window: Run.Window) -> Timing {
        let shown: (Moment, Inputs) -> Moment? = { [shown] scene, inputs in
            shown(scene, inputs).flatMap { window.moment(at: $0, inputs) }
        }
        if let shift, window.isShift {
            let start = shift.advanced(by: window.start.sinceStart)
            return Timing(shift: start, own: { Moment(sinceStart: $0.since(start)) }, shown: shown)
        }
        return Timing(shift: nil, own: { [own] scene in window.heldMoment(at: own(scene)) }, shown: shown)
    }

    /// The scene's moment as what follows other elements reads them: for a layer whose time is only shifted, never
    /// before its time starts, where nothing of it shows.
    func following(_ scene: Moment) -> Moment { shift.map { max(scene, $0) } ?? scene }
}

/// How loud the sound in a layer is, read at a moment of the scene's: every volume given to it and to what holds it,
/// each over the time of the layer it was given to, all together. Read going down, as a layer's time is.
struct Loudness {
    let isMuted: Bool
    let volume: (_ scene: Moment, Inputs) -> Volume

    /// As recorded.
    static var full: Loudness { Loudness(isMuted: false, volume: { _, _ in .full }) }

    /// The loudness of what's held by what has this one, given volumes of its own over its own time.
    func given(_ volumes: [Animated<Volume>], muted: Bool, on timing: Timing) -> Loudness {
        guard muted || !volumes.isEmpty else { return self }
        return Loudness(isMuted: isMuted || muted) { [volume] scene, inputs in
            let own = timing.own(scene)
            return Volume(
                clamping: volumes.reduce(volume(scene, inputs).value) { $0 * $1.value(at: own, inputs).value })
        }
    }
}

/// The layers of a scene as Core Animation keeps its own: a tree, each layer knowing its parent. Positions are worked
/// out here once every layer is placed, since an element can be placed where one made after it is. A point in the scene
/// or another element's place is converted through the layers between, as Core Animation's `convert(_:from:)` does.
/// While those layers hold still a point is one point and a placement's track stays a track, exact; when one moves, the
/// point is followed moment by moment.
struct LayerTree {
    /// What a layer is anchored by, as After Effects' Anchor Point: a point of its own that it's placed by, scaled and
    /// turned around. Elements give a point of their frame, a fraction of it; a camera gives a placement layout works
    /// out, which can be inside what it holds and can move.
    enum Anchoring {
        case frame(Anchor)
        case on(Animated<Placement>)
    }

    /// The scene's sounds, as layout comes to them: they aren't layers, as a sound isn't a picture.
    var sounds: [Composition.Sound] = []

    /// How matched elements move between each other's frames, once those are known.
    let moves: [Identity: MatchedMove]
    /// The elements matched with others, in the order they're laid out.
    private(set) var matches: [(identity: Identity, matched: MatchedGeometry)] = []
    /// What each of them is, for its outline and its colour.
    private var contents: [Identity: Layer.Content] = [:]
    /// When each run starts in the scene and is cut, and how what's in it comes and goes; only of runs whose time is
    /// the scene's, starting later.
    private(set) var runs: [Identity: (start: Moment, cut: Moment?, change: Run.Change?)] = [:]

    init(moves: [Identity: MatchedMove] = [:]) { self.moves = moves }

    /// Notes what matching needs to know of an element.
    mutating func note(_ node: Node, _ identity: Identity, _ content: Layer.Content, timing: Timing) {
        if let matched = node.matched {
            matches.append((identity, matched))
            contents[identity] = content
        }
        guard case .run(let window, _) = node.content, let start = timing.shift else { return }
        let end: Length? = if case .after(let length) = window.end { length } else { nil }
        runs[identity] = (start, (node.change?.cut ?? end).map { start + $0 }, node.change)
    }

    /// The run nearest an element, holding it.
    func run(holding identity: Identity) -> (start: Moment, cut: Moment?, change: Run.Change?)? {
        ancestors(of: parents[identity]).first { runs[$0] != nil }.flatMap { runs[$0] }
    }

    /// When an element's own time starts in the scene's, while it's only that.
    func start(of identity: Identity) -> Moment? { timings[identity]?.shift }

    /// An element's frame as the scene sees it at a moment.
    mutating func frame(of identity: Identity, at moment: Moment) -> MatchedMove.Frame {
        let size = sizes[identity]!.onScene(timings[identity]!).value(at: moment, .none)
        let scale = ancestors(of: identity).reduce(1.0) { scale, layer in
            scale * scales[layer]!.onScene(timings[layer]!).value(at: moment, .none).factor
        }
        func corner(_ x: Double, _ y: Double) -> Point {
            convert(
                .constant(Point(x: x * size.width.points, y: y * size.height.points)), from: identity, to: nil
            ).value(at: moment, .none)
        }
        return MatchedMove.Frame(
            origin: corner(0, 0), across: corner(1, 0), down: corner(0, 1), size: size, scale: scale,
            outline: contents[identity]?.outline?.value(at: timings[identity]!.own(moment), .none),
            color: contents[identity]?.color?.value(at: timings[identity]!.own(moment), .none))
    }

    private var parents: [Identity: Identity] = [:]
    private var slots: [Identity: Point] = [:]
    private var placements: [Identity: Animated<Placement>] = [:]
    private var anchorings: [Identity: Anchoring] = [:]
    private var sizes: [Identity: Animated<Size>] = [:]
    private var scales: [Identity: Animated<Scale>] = [:]
    private var rotations: [Identity: Animated<Angle>] = [:]
    /// Each layer's own time as read from the scene's, through the runs it's in.
    private var timings: [Identity: Timing] = [:]
    private var names: [String: Identity] = [:]
    /// Where each character of a text is, in the space of the layer that draws it.
    /// Each text, by the layer that draws it, for where its characters are.
    private var texts: [Identity: Layer.Text] = [:]
    private var positions: [Identity: Course<Point>] = [:]
    private var anchors: [Identity: Course<Point>] = [:]
    private var resolving: Set<Identity> = []

    /// A layer: in a parent's space, or the scene's; its slot's point at its anchor; and its placement.
    mutating func add(
        _ identity: Identity, in parent: Identity?, slot: Point, placement: Animated<Placement>, anchor: Anchoring,
        size: Animated<Size>, scale: Animated<Scale>, rotation: Animated<Angle>, timing: Timing,
        named name: String?
    ) {
        parents[identity] = parent
        slots[identity] = slot
        placements[identity] = placement
        anchorings[identity] = anchor
        sizes[identity] = size
        scales[identity] = scale
        rotations[identity] = rotation
        timings[identity] = timing
        guard let name else { return }
        precondition(names[name] == nil, "two elements are named \"\(name)\"")
        names[name] = identity
    }

    /// Where each character a layer draws is, in its own space.
    mutating func add(_ text: Layer.Text, of identity: Identity) { texts[identity] = text }

    /// Where a layer's anchor is in its parent's space.
    mutating func position(of identity: Identity) -> Course<Point> {
        if let known = positions[identity] { return known }
        guard let placement = placements[identity], let slot = slots[identity], let timing = timings[identity]
        else { preconditionFailure("\(identity) wasn't placed") }
        precondition(resolving.insert(identity).inserted, "\(identity) is placed relative to where it is itself")
        defer { resolving.remove(identity) }
        let position = Self.course(
            placement, of: references(placement, slot: slot, in: parents[identity], of: identity), timing)
        positions[identity] = position
        return position
    }

    /// Where a layer's anchor is in its own space: a point of its frame, or the point it's on.
    mutating func anchor(of identity: Identity) -> Course<Point> {
        if let known = anchors[identity] { return known }
        guard let anchoring = anchorings[identity], let size = sizes[identity], let timing = timings[identity]
        else { preconditionFailure("\(identity) wasn't placed") }
        let anchor: Course<Point>
        switch anchoring {
        case .frame(let fraction):
            anchor = .own(size.mapLinearly { Point(x: fraction.x * $0.width.points, y: fraction.y * $0.height.points) })
        case .on(let placement):
            precondition(resolving.insert(identity).inserted, "\(identity) is anchored on where it is itself")
            defer { resolving.remove(identity) }
            // In its own space: its slot is its middle.
            let middle = size.value(at: .start, .none)
            anchor = Self.course(
                placement,
                of: references(
                    placement, slot: Point(x: middle.width.points / 2, y: middle.height.points / 2), in: identity,
                    of: identity),
                timing)
        }
        anchors[identity] = anchor
        return anchor
    }

    /// A placement worked out in the space of what holds a layer: what a line's points are.
    mutating func resolve(_ placement: Placement, for identity: Identity) -> Course<Point> {
        guard let timing = timings[identity] else { preconditionFailure("\(identity) wasn't placed") }
        return Self.course(
            .constant(placement),
            of: references(.constant(placement), slot: .zero, in: parents[identity], of: identity),
            timing)
    }

    /// The points a placement over time refers to, in a space, over scene time.
    private mutating func references(
        _ placement: Animated<Placement>, slot: Point, in space: Identity?, of identity: Identity
    ) -> [Placement.Reference: Animated<Point>] {
        let references = Set(placement.values.flatMap({ $0.weights.keys }))
        return Dictionary(
            uniqueKeysWithValues: references.map { ($0, point(of: $0, slot: slot, in: space, own: identity)) })
    }

    /// A placement's course, from the points it refers to. While they all hold still it's on the layer's own time,
    /// and a track stays a track. When one moves, it follows them at the scene's moment, with the placement's own
    /// track read at the layer's moment then: the scene's timing is read, never worked back from the layer's.
    /// Before the layer's time starts, it's as at its start.
    private static func course(
        _ placement: Animated<Placement>, of points: [Placement.Reference: Animated<Point>], _ timing: Timing
    ) -> Course<Point> {
        let still = points.compactMapValues({ $0.constant })
        if still.count == points.count { return .own(placement.mapLinearly { sum($0, still) }) }
        return .following { scene in
            sum(
                placement.value(at: timing.own(scene), .none),
                points.mapValues { $0.value(at: timing.following(scene), .none) })
        }
    }

    private static func sum(_ placement: Placement, _ points: [Placement.Reference: Point]) -> Point {
        placement.weights.reduce(Point.zero) { sum, term in
            let point = points[term.key] ?? .zero
            return Point(x: sum.x + term.value * point.x, y: sum.y + term.value * point.y)
        }
    }

    /// A point a placement of a layer refers to, in a space, over scene time.
    private mutating func point(
        of reference: Placement.Reference, slot: Point, in space: Identity?, own identity: Identity
    ) -> Animated<Point> {
        switch reference {
        case .slot: return .constant(slot)
        case .width: return sizes[identity]!.onScene(timings[identity]!).mapLinearly { Point(x: $0.width.points, y: 0) }
        case .height:
            return sizes[identity]!.onScene(timings[identity]!).mapLinearly { Point(x: 0, y: $0.height.points) }
        case .point(let point): return .constant(point)
        case .scene(let point): return convert(.constant(point), from: nil, to: space)
        case .place(let name, let at):
            guard let other = names[name] else { preconditionFailure("no element is named \"\(name)\"") }
            // Its position is its own anchor's point, in its parent's space; another point of its frame is in its own.
            guard let at else {
                return convert(
                    position(of: other).onScene(timings[other]!), from: parents[other], to: space)
            }
            return convert(
                sizes[other]!.onScene(timings[other]!).map {
                    Point(x: at.x * $0.width.points, y: at.y * $0.height.points)
                }, from: other, to: space)
        case .character(let index, let name, let at):
            guard let other = names[name] else { preconditionFailure("no element is named \"\(name)\"") }
            // The text is drawn by the element's layer, or, with padding or a background, by the layer inside it.
            guard let drawn = [other, other.appending(.content)].first(where: { texts[$0] != nil }),
                let text = texts[drawn], text.characters.indices.contains(index)
            else { preconditionFailure("\"\(name)\" has no character \(index)") }
            // Set along a path, a character moves as the text's start along it does: where it is is worked out at
            // each moment, since a path bends where a track of its points would cut straight across.
            guard let path = text.path else {
                return convert(.constant(text.characters[index].point(at: at)), from: drawn, to: space)
            }
            if case .constant(let start) = path.start {
                return convert(.constant(text.character(index, at: at, startingAt: start)), from: drawn, to: space)
            }
            let timing = timings[drawn]!
            return convert(
                .function { scene in
                    text.character(index, at: at, startingAt: path.start.value(at: timing.own(scene), .none))
                }, from: drawn, to: space)
        }
    }

    /// A point over scene time in one layer's space as a point in another's; none is the scene's. It goes out through
    /// the layers holding it only as far as one that holds both, as Core Animation's `convert(_:from:)` does, so a
    /// layer can be anchored on a point inside itself.
    private mutating func convert(_ point: Animated<Point>, from source: Identity?, to destination: Identity?)
        -> Animated<Point>
    {
        let (out, into) = (ancestors(of: source), ancestors(of: destination))
        let shared = Set(into)
        let common = out.first { shared.contains($0) }
        let outwards = out.prefix { $0 != common }.reduce(point) { point, layer in
            through(layer, point) { transform, point in transform.apply(to: point) }
        }
        return into.prefix { $0 != common }.reversed().reduce(outwards) { point, layer in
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
        guard let timing = timings[layer], let scale = scales[layer]?.onScene(timing),
            let rotation = rotations[layer]?.onScene(timing)
        else { preconditionFailure("\(layer) wasn't placed") }
        let position = position(of: layer).onScene(timing)
        let anchor = anchor(of: layer).onScene(timing)
        if let point = point.constant, let at = position.constant, let anchor = anchor.constant,
            let scale = scale.constant, let rotation = rotation.constant
        {
            return .constant(carry(Transform(position: at, anchor: anchor, scale: scale, rotation: rotation), point))
        }
        return .function { moment in
            carry(
                Transform(
                    position: position.value(at: moment, .none), anchor: anchor.value(at: moment, .none),
                    scale: scale.value(at: moment, .none), rotation: rotation.value(at: moment, .none)),
                point.value(at: moment, .none))
        }
    }
}

/// Where a layer's space sits in its parent's: its anchor's place there, and how much it's scaled and turned around
/// it. What Core Animation keeps as a layer's position, anchor point and transform, for the transforms layout has: a
/// scale and a turn.
struct Transform {
    let position: Point
    /// The anchor, in the layer's own space.
    let anchor: Point
    let scale: Double
    let cos: Double
    let sin: Double

    init(position: Point, anchor: Point, scale: Scale, rotation: Angle) {
        (self.position, self.anchor, self.scale) = (position, anchor, scale.factor)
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

    /// A layer's value on scene time, read through the layer's timing; before its time starts, as at its start.
    func onScene(_ timing: Timing) -> Animated {
        if constant != nil || timing.shift == .start { return self }
        return .function { scene, inputs in value(at: timing.own(scene), inputs) }
    }
}
