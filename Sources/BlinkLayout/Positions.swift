/// How a layer's own time is read from the scene's, as Core Animation's timing is of a layer's: every run it's in,
/// applied going down. It isn't a clock, a source of now: the moment is always given. A value is only ever read this way,
/// from the scene's to a layer's, never back, so a time that's held, eased or run back is read as one that's shifted.
/// Only where a course changes is found the other way, for an output to sample there too.
public struct Timing {
    /// When its time starts in the scene's, while every run it's in only shifts it; none once one does more.
    public let shift: Moment?
    /// Its own moment at a moment of the scene's; before its time starts, its first.
    public let own: (_ scene: Moment) -> Moment
    /// Its own moment at a moment of the scene's, while every run it's in shows; none while one doesn't.
    public let shown: (_ scene: Moment, Inputs) -> Moment?
    /// Where changes on its own time are on the scene's, up to a moment of the scene's.
    private let onScene: (_ own: Changes, _ end: Moment) -> Changes
    /// The latest its own time gets to by a moment of the scene's.
    private let latest: (_ end: Moment) -> Moment

    /// The scene's own time, read as it is.
    public static var scene: Timing {
        Timing(
            shift: .start, own: { $0 }, shown: { scene, _ in scene }, onScene: { own, _ in own }, latest: { $0 })
    }

    /// Where a course on its own time changes on the scene's, until a moment: each time its own time gets there, and
    /// where that starts again.
    public func onScene(_ own: Changes, until end: Moment) -> Changes { onScene(own, end) }

    /// The timing of what's in a run held by what has this timing.
    public func inside(_ window: Run.Window) -> Timing {
        let shown: (Moment, Inputs) -> Moment? = { [shown] scene, inputs in
            shown(scene, inputs).flatMap { window.moment(at: $0, inputs) }
        }
        let onScene: (Changes, Moment) -> Changes = { [onScene, latest] own, end in
            onScene(window.held(own, until: latest(end)), end)
        }
        let latest: (Moment) -> Moment = { [latest] end in window.latest(by: latest(end)) }
        if let shift, window.isShift {
            let start = shift.advanced(by: window.start.sinceStart)
            return Timing(
                shift: start, own: { Moment(sinceStart: $0.since(start)) }, shown: shown, onScene: onScene,
                latest: latest)
        }
        return Timing(
            shift: nil, own: { [own] scene in window.heldMoment(at: own(scene)) }, shown: shown, onScene: onScene,
            latest: latest)
    }

    /// The scene's moment as what follows other elements reads them: for a layer whose time is only shifted, never
    /// before its time starts, where nothing of it shows.
    func following(_ scene: Moment) -> Moment { shift.map { max(scene, $0) } ?? scene }
}

extension Run.Window {
    /// Where it starts and stops showing, on its holder's time.
    package var showing: Changes {
        let cut: [Moment] = if case .after(let length) = end { [start + length] } else { [] }
        return Changes(jumps: [start] + cut)
    }

    /// A step past where its time gets to a moment, for a jump there to have been made however that's rounded.
    private static var past: Duration { .microseconds(1) }

    /// The latest its own time gets to by a moment of its holder's.
    fileprivate func latest(by end: Moment) -> Moment {
        let latest = paced(until: end).map { $0.own }.max() ?? .start
        guard let loop, loop > .zero else { return latest }
        return min(latest, .start + loop)
    }

    /// Its time before it starts again, at moments since it started: enough of them for it to go one way between two.
    private func paced(until end: Moment) -> [(since: Moment, own: Moment)] {
        let last = max(.start, Moment(sinceStart: end.since(start)))
        switch pace {
        case .rate(let rate): return [(.start, .start), (last, Moment(sinceStart: last.sinceStart.scaled(by: rate)))]
        case .course(let course):
            let turns = [.start] + course.changes.moments.filter { .start < $0 && $0 < last } + [last]
            let between = zip(turns, turns.dropFirst()).flatMap { from, to in
                (0..<32).map { from.advanced(by: to.since(from) * $0 / 32) }
            }
            return (between + [last]).map { ($0, course.value(at: $0, .none)) }
        }
    }

    /// Where changes on its own time are on its holder's, up to a moment of the holder's: each time its time gets
    /// there, whichever way it runs, and where its pace changes or it starts again.
    fileprivate func held(_ own: Changes, until end: Moment) -> Changes {
        func onHolder(_ since: Changes) -> Changes { since.map { $0.advanced(by: start.sinceStart) } }
        guard !isShift else { return onHolder(own) }
        let paced = paced(until: end)
        let (first, last) = (paced.map { $0.own }.min() ?? .start, paced.map { $0.own }.max() ?? .start)
        var goals = own
        if let loop, loop > .zero {
            // Each time round, every change again, and a jump back to its first moment.
            func round(_ moment: Moment) -> Int { Int((moment.sinceStart / loop.duration).rounded(.down)) }
            let rounds = round(first)...round(last)
            let once = own.filter { !($0 < .start) && $0 < .start + loop }.union(Changes(jumps: [.start]))
            goals = rounds.reduce(.none) { all, round in
                all.union(once.map { $0.advanced(by: loop.duration * round) })
            }
        }
        /// Every moment since it started that its time gets to one, found between two where it's on either side.
        func reached(_ goal: Moment) -> [Moment] {
            zip(paced, paced.dropFirst()).compactMap { from, to in
                let isForward = from.own < goal && !(to.own < goal)
                guard isForward || to.own < goal && !(from.own < goal) else { return nil }
                switch pace {
                case .rate(let rate): return Moment(sinceStart: goal.sinceStart.scaled(by: 1 / rate))
                case .course(let course):
                    var (low, high) = (from.since, to.since)
                    while high.since(low) > .nanoseconds(1) {
                        let middle = low.advanced(by: high.since(low) / 2)
                        if (course.value(at: middle, .none) < goal) == isForward { low = middle } else { high = middle }
                    }
                    return high
                }
            }
        }
        let paces: Changes = if case .course(let course) = pace { course.changes } else { .none }
        return onHolder(
            paces.union(
                Changes(
                    moments: goals.moments.flatMap(reached),
                    jumps: goals.jumps.flatMap(reached).map { $0.advanced(by: Self.past) })))
    }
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
    /// When each run starts in the scene and is cut, and how what's in it comes and goes; only of runs whose time is
    /// the scene's, starting later.
    private(set) var runs: [Identity: (start: Moment, cut: Moment?, change: Run.Change?)] = [:]

    /// The scene's last moment.
    let end: Moment

    init(until end: Moment, moves: [Identity: MatchedMove] = [:]) { (self.end, self.moves) = (end, moves) }

    /// Notes what matching needs to know of an element.
    mutating func note(_ node: Node, _ identity: Identity, _ content: Layer.Content, timing: Timing) {
        if let matched = node.matched {
            matches.append((identity, matched))
            let place = place(of: identity)
            layers[place.index].content = content
        }
        guard case .run(let window, _) = node.content, let start = timing.shift else { return }
        let end: Length? = if case .after(let length) = window.end { length } else { nil }
        runs[identity] = (start, (node.change?.cut ?? end).map { start + $0 }, node.change)
    }

    /// The run nearest an element, holding it.
    func run(holding identity: Identity) -> (start: Moment, cut: Moment?, change: Run.Change?)? {
        places[identity].flatMap { layers[$0.index].parent }.flatMap { parent in
            ancestors(of: parent).lazy.compactMap { runs[layers[$0.index].identity] }.first
        }
    }

    /// When an element's own time starts in the scene's, while it's only that.
    func start(of identity: Identity) -> Moment? { places[identity].flatMap { layers[$0.index].timing.shift } }

    /// An element's frame as the scene sees it at a moment.
    mutating func frame(of identity: Identity, at moment: Moment) -> MatchedMove.Frame {
        let place = place(of: identity)
        let laid = layers[place.index]
        let size = laid.size.onScene(laid.timing, until: end).value(at: moment, .none)
        let scale = ancestors(of: place).reduce(1.0) { scale, holder in
            scale
                * layers[holder.index].scale.onScene(layers[holder.index].timing, until: end).value(at: moment, .none)
                .factor
        }
        func corner(_ x: Double, _ y: Double) -> Point {
            convert(
                .constant(Point(x: x * size.width.points, y: y * size.height.points)), from: place, to: nil
            ).value(at: moment, .none)
        }
        return MatchedMove.Frame(
            origin: corner(0, 0), across: corner(1, 0), down: corner(0, 1), size: size, scale: scale,
            outline: laid.content?.outline?.value(at: laid.timing.own(moment), .none),
            color: laid.content?.color?.value(at: laid.timing.own(moment), .none))
    }

    /// Which of the layers one is: its place among them, so what's known of it is read without going by its whole
    /// identity, a path, each time.
    struct Place: Hashable { fileprivate let index: Int }

    /// What layout knows of a layer.
    private struct Laid {
        let identity: Identity
        var parent: Place?
        var slot = Point.zero
        /// None until it's placed: what's in a layer can come before it.
        var placement: Animated<Placement>?
        var anchoring = Anchoring.frame(.center)
        var size: Animated<Size> = .constant(.zero)
        var scale: Animated<Scale> = 1
        var rotation: Animated<Angle> = .constant(.zero)
        /// Its own time as read from the scene's, through the runs it's in.
        var timing = Timing.scene
        /// What it is, of an element matched with others: for its outline and its colour.
        var content: Layer.Content?
        /// The text it draws, for where its characters are.
        var text: Layer.Text?
        /// Where it is, once worked out, and whether that's being worked out now.
        var position: Course<Point>?
        var anchor: Course<Point>?
        var isResolving = false
    }

    private var layers: [Laid] = []
    private var places: [Identity: Place] = [:]
    private var names: [String: Place] = [:]

    /// A layer's place, made when it's first asked for.
    mutating func place(of identity: Identity) -> Place {
        if let known = places[identity] { return known }
        let place = Place(index: layers.count)
        places[identity] = place
        layers.append(Laid(identity: identity))
        return place
    }

    /// A layer: in a parent's space, or the scene's; its slot's point at its anchor; and its placement.
    mutating func add(
        _ identity: Identity, in parent: Identity?, slot: Point, placement: Animated<Placement>, anchor: Anchoring,
        size: Animated<Size>, scale: Animated<Scale>, rotation: Animated<Angle>, timing: Timing,
        named name: String?
    ) {
        let (place, parent) = (place(of: identity), parent.map { self.place(of: $0) })
        layers[place.index].parent = parent
        layers[place.index].slot = slot
        layers[place.index].placement = placement
        layers[place.index].anchoring = anchor
        layers[place.index].size = size
        layers[place.index].scale = scale
        layers[place.index].rotation = rotation
        layers[place.index].timing = timing
        guard let name else { return }
        precondition(names[name] == nil, "two elements are named \"\(name)\"")
        names[name] = place
    }

    /// Where each character a layer draws is, in its own space.
    mutating func add(_ text: Layer.Text, of identity: Identity) { layers[place(of: identity).index].text = text }

    /// Where a layer's anchor is in its parent's space.
    mutating func position(of place: Place) -> Course<Point> {
        let layer = layers[place.index]
        if let known = layer.position { return known }
        guard let placement = layer.placement else { preconditionFailure("\(layer.identity) wasn't placed") }
        precondition(!layer.isResolving, "\(layer.identity) is placed relative to where it is itself")
        layers[place.index].isResolving = true
        let position = Self.course(
            placement, of: references(placement, slot: layer.slot, in: layer.parent, of: place), layer.timing,
            until: end)
        layers[place.index].isResolving = false
        layers[place.index].position = position
        return position
    }

    /// Where a layer's anchor is in its own space: a point of its frame, or the point it's on.
    mutating func anchor(of place: Place) -> Course<Point> {
        let layer = layers[place.index]
        if let known = layer.anchor { return known }
        precondition(layer.placement != nil, "\(layer.identity) wasn't placed")
        let anchor: Course<Point>
        switch layer.anchoring {
        case .frame(let fraction):
            anchor = .own(
                layer.size.mapLinearly { Point(x: fraction.x * $0.width.points, y: fraction.y * $0.height.points) })
        case .on(let placement):
            precondition(!layer.isResolving, "\(layer.identity) is anchored on where it is itself")
            layers[place.index].isResolving = true
            // In its own space: its slot is its middle.
            let middle = layer.size.value(at: .start, .none)
            anchor = Self.course(
                placement,
                of: references(
                    placement, slot: Point(x: middle.width.points / 2, y: middle.height.points / 2), in: place,
                    of: place),
                layer.timing, until: end)
            layers[place.index].isResolving = false
        }
        layers[place.index].anchor = anchor
        return anchor
    }

    /// A placement worked out in the space of what holds a layer: what a line's points are.
    mutating func resolve(_ placement: Placement, for place: Place) -> Course<Point> {
        let layer = layers[place.index]
        return Self.course(
            .constant(placement),
            of: references(.constant(placement), slot: .zero, in: layer.parent, of: place),
            layer.timing, until: end)
    }

    /// Where everything a placement refers to is, in a space: the scene's corner and a step across and down from it,
    /// which any point of the scene is worked out from, moving or not; and each point layout works out.
    private struct Known<At> {
        var scene: (corner: At, across: At, down: At)?
        var points: [Placement.Reference: At] = [:]

        func map<Other>(_ transform: (At) -> Other) -> Known<Other> {
            Known<Other>(
                scene: scene.map { (transform($0.corner), transform($0.across), transform($0.down)) },
                points: points.mapValues(transform))
        }
    }

    /// The points a placement over time refers to, in a space, over scene time.
    private mutating func references(
        _ placement: Animated<Placement>, slot: Point, in space: Place?, of place: Place
    ) -> Known<Animated<Point>> {
        var known = Known<Animated<Point>>()
        for value in Self.placements(of: placement) {
            if known.scene == nil, value.scene.weight != 0 || value.scene.sum != .zero {
                known.scene = (
                    convert(.constant(.zero), from: nil, to: space),
                    convert(.constant(Point(x: 1, y: 0)), from: nil, to: space),
                    convert(.constant(Point(x: 0, y: 1)), from: nil, to: space)
                )
            }
            for reference in value.weights.keys where known.points[reference] == nil {
                known.points[reference] = point(of: reference, slot: slot, in: space, own: place)
            }
        }
        // What a function says of the layer's own place it may say at any moment, and it's always known.
        if case .derived = placement {
            let own: [Placement.Reference] = layers[place.index].size.isConstant ? [.slot, .width, .height] : [.slot]
            for reference in own where known.points[reference] == nil {
                known.points[reference] = point(of: reference, slot: slot, in: space, own: place)
            }
        }
        return known
    }

    /// Placements that refer to all a course does: each a constant or a track says; and of any other, whatever it's
    /// made of, those it's at where it changes course and on the way between, so only what's ever there together.
    private static func placements(of course: Animated<Placement>) -> [Placement] {
        switch course {
        case .constant(let placement): return [placement]
        case .input(let key): return [key.fallback]
        case .track(let track):
            return track.moves.reduce(into: [track.start]) { all, move in
                all.append(move.to)
                switch move.route {
                case .straight: break
                case .through(let control): all.append(control)
                case .smooth(let before, let after): all += [before.value, after.value]
                }
            }
        case .derived(let derived):
            let moments = [.start] + derived.changes.moments
            let between = zip(moments, moments.dropFirst()).flatMap { from, to in
                (1...3).map { from.advanced(by: to.since(from) * $0 / 4) }
            }
            return (moments + between).map { derived.value(at: $0, .none) }
        }
    }

    /// A placement's course, from the points it refers to. While they all hold still it's on the layer's own time,
    /// and a track stays a track. When one moves, it follows them at the scene's moment, with the placement's own
    /// track read at the layer's moment then: the scene's timing is read, never worked back from the layer's.
    /// Before the layer's time starts, it's as at its start.
    private static func course(
        _ placement: Animated<Placement>, of known: Known<Animated<Point>>, _ timing: Timing, until end: Moment
    ) -> Course<Point> {
        let isStill =
            known.points.values.allSatisfy { $0.isConstant }
            && known.scene.map { $0.corner.isConstant && $0.across.isConstant && $0.down.isConstant } ?? true
        if isStill {
            let still = known.map { $0.value(at: .start, .none) }
            return .own(placement.mapLinearly { sum($0, still) })
        }
        let others =
            known.points.values.map { $0.changes }
            + (known.scene.map { [$0.corner.changes, $0.across.changes, $0.down.changes] } ?? [])
        return .following(
            .function(changing: others.reduce(timing.onScene(placement.changes, until: end)) { $0.union($1) }) {
                scene, _ in
                sum(
                    placement.value(at: timing.own(scene), .none),
                    known.map { $0.value(at: timing.following(scene), .none) })
            })
    }

    private static func sum(_ placement: Placement, _ known: Known<Point>) -> Point {
        var (x, y) = (placement.offset.x, placement.offset.y)
        if placement.scene.weight != 0 || placement.scene.sum != .zero {
            guard let (corner, across, down) = known.scene else { unknown("a point of the scene") }
            let (weight, sum) = (placement.scene.weight, placement.scene.sum)
            x += weight * corner.x + sum.x * (across.x - corner.x) + sum.y * (down.x - corner.x)
            y += weight * corner.y + sum.x * (across.y - corner.y) + sum.y * (down.y - corner.y)
        }
        for (reference, weight) in placement.weights {
            guard let point = known.points[reference] else { unknown(name(of: reference)) }
            x += weight * point.x
            y += weight * point.y
        }
        return Point(x: x, y: y)
    }

    /// What a placement refers to is known before it's drawn: one that says something else at a moment layout didn't
    /// read, or for the inputs of a frame, has nowhere to be.
    private static func unknown(_ what: String) -> Never {
        preconditionFailure(
            "a placement refers to \(what) only at some moment, or for some input: say when it does in its function's "
                + "`moments`, or refer to it from the start")
    }

    private static func name(of reference: Placement.Reference) -> String {
        switch reference {
        case .place(let name, _): "\"\(name)\""
        case .character(_, let name, _): "a character of \"\(name)\""
        case .slot, .width, .height: "its own place in the layout, or its size,"
        }
    }

    /// A point a placement of a layer refers to, in a space, over scene time.
    private mutating func point(
        of reference: Placement.Reference, slot: Point, in space: Place?, own place: Place
    ) -> Animated<Point> {
        let own = layers[place.index]
        switch reference {
        case .slot: return .constant(slot)
        case .width: return own.size.onScene(own.timing, until: end).mapLinearly { Point(x: $0.width.points, y: 0) }
        case .height: return own.size.onScene(own.timing, until: end).mapLinearly { Point(x: 0, y: $0.height.points) }
        case .place(let name, let at):
            guard let other = names[name] else { preconditionFailure("no element is named \"\(name)\"") }
            let named = layers[other.index]
            // Its position is its own anchor's point, in its parent's space; another point of its frame is in its own.
            guard let at else {
                return convert(position(of: other).onScene(named.timing, until: end), from: named.parent, to: space)
            }
            return convert(
                named.size.onScene(named.timing, until: end).map {
                    Point(x: at.x * $0.width.points, y: at.y * $0.height.points)
                }, from: other, to: space)
        case .character(let index, let name, let at):
            guard let other = names[name] else { preconditionFailure("no element is named \"\(name)\"") }
            // The text is drawn by the element's layer, or, with padding or a background, by the layer inside it.
            let inside = places[layers[other.index].identity.appending(.content)]
            guard let drawn = [other, inside].compactMap({ $0 }).first(where: { layers[$0.index].text != nil }),
                let text = layers[drawn.index].text, text.characters.indices.contains(index)
            else { preconditionFailure("\"\(name)\" has no character \(index)") }
            // Set along a path, a character moves as the text's start along it does: where it is is worked out at
            // each moment, since a path bends where a track of its points would cut straight across.
            guard let path = text.path else {
                return convert(.constant(text.characters[index].point(at: at)), from: drawn, to: space)
            }
            if case .constant(let start) = path.start {
                return convert(.constant(text.character(index, at: at, startingAt: start)), from: drawn, to: space)
            }
            let timing = layers[drawn.index].timing
            return convert(
                .function(changing: timing.onScene(path.start.changes, until: end)) { scene, _ in
                    text.character(index, at: at, startingAt: path.start.value(at: timing.own(scene), .none))
                }, from: drawn, to: space)
        }
    }

    /// A point over scene time in one layer's space as a point in another's; none is the scene's. It goes out through
    /// the layers holding it only as far as one that holds both, as Core Animation's `convert(_:from:)` does, so a
    /// layer can be anchored on a point inside itself.
    private mutating func convert(_ point: Animated<Point>, from source: Place?, to destination: Place?)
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
    private func ancestors(of place: Place?) -> [Place] {
        var chain: [Place] = []
        var current = place
        while let layer = current {
            chain.append(layer)
            current = layers[layer.index].parent
        }
        return chain
    }

    /// A point over scene time carried across a layer's transform: one point while both hold still.
    private mutating func through(
        _ place: Place, _ point: Animated<Point>, _ carry: @escaping (Transform, Point) -> Point
    ) -> Animated<Point> {
        let layer = layers[place.index]
        let (scale, rotation) = (
            layer.scale.onScene(layer.timing, until: end), layer.rotation.onScene(layer.timing, until: end)
        )
        let position = position(of: place).onScene(layer.timing, until: end)
        let anchor = anchor(of: place).onScene(layer.timing, until: end)
        if let point = point.constant, let at = position.constant, let anchor = anchor.constant,
            let scale = scale.constant, let rotation = rotation.constant
        {
            return .constant(carry(Transform(position: at, anchor: anchor, scale: scale, rotation: rotation), point))
        }
        let changes = [scale.changes, rotation.changes, position.changes, anchor.changes, point.changes]
        return .function(changing: changes.reduce(.none) { $0.union($1) }) { moment, _ in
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
    func onScene(_ timing: Timing, until end: Moment) -> Animated {
        if constant != nil || timing.shift == .start { return self }
        return .function(changing: timing.onScene(changes, until: end)) { scene, inputs in
            value(at: timing.own(scene), inputs)
        }
    }
}
