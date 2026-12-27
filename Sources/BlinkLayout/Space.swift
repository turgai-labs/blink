/// Where everything in a scene is: every layer as it was laid out, once all of them are, as an element can be placed
/// where one made after it is. It never changes. A placement says what it refers to only in its value, so that's
/// looked up here when the value's read, at that moment: what a function comes to refer to, or no longer does, needs
/// no telling ahead.
///
/// Where nothing a constant's or a track's values refer to ever moves, each value is looked up once, by the same
/// `Evaluation`, and a track stays a track, exact.
struct Space {
    let layers: [Laid]
    let places: [Identity: Place]
    let names: [String: Place]
    /// The scene's last moment.
    let end: Moment
    /// Whether each position and anchor worked out from others holds still.
    private var still: [Part: Bool] = [:]

    init(layers: [Laid], places: [Identity: Place], names: [String: Place], end: Moment) {
        (self.layers, self.places, self.names, self.end) = (layers, places, names, end)
        for index in layers.indices where layers[index].placement != nil {
            findStill(.position(Place(index: index)))
            findStill(.anchor(Place(index: index)))
        }
    }

    /// Which of the layers one is: its place among them, so what's known of it is read without going by its whole
    /// identity, a path, each time.
    struct Place: Hashable { let index: Int }

    /// What a layer is anchored by, as After Effects' Anchor Point: a point of its own that it's placed by, scaled and
    /// turned around. Elements give a point of their frame, a fraction of it; a camera gives a placement layout works
    /// out, which can be inside what it holds and can move.
    enum Anchoring {
        case frame(Anchor)
        case on(Animated<Placement>)
    }

    /// What layout knows of a layer.
    struct Laid {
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
    }

    /// A placement to be worked out, and what it's worked out by: the layer it's of, on whose time it is, that layer's
    /// place in layout, and the layer in whose space the point is wanted; none is the scene.
    struct Placing {
        let placement: Animated<Placement>
        let slot: Point
        let space: Place?
        let layer: Place
    }

    /// The layer of an identity.
    func place(of identity: Identity) -> Place {
        guard let place = places[identity] else { preconditionFailure("\(identity) wasn't laid out") }
        return place
    }

    // MARK: Courses

    /// Where a layer's anchor is in its parent's space.
    func position(of place: Place) -> Course<Point> {
        course(of: positioning(of: place)) { $0.position(of: place, at: $1) }
    }

    /// Where a layer's anchor is in its own space: a point of its frame, or the point it's on.
    func anchor(of place: Place) -> Course<Point> {
        switch layers[place.index].anchoring {
        case .frame(let anchor): .own(layers[place.index].size.mapLinearly { Self.point(anchor, of: $0) })
        case .on(let placement):
            course(of: anchoring(of: place, on: placement)) { $0.anchor(of: place, at: $1) }
        }
    }

    /// A placement in the space of what holds a layer: what a line's points are.
    func resolve(_ placement: Placement, for place: Place) -> Course<Point> {
        let placing = Placing(
            placement: .constant(placement), slot: .zero, space: layers[place.index].parent, layer: place)
        return course(of: placing) { $0.point(of: placing, at: $1) }
    }

    func positioning(of place: Place) -> Placing {
        guard let placement = layers[place.index].placement else {
            preconditionFailure("\(layers[place.index].identity) wasn't placed")
        }
        return Placing(
            placement: placement, slot: layers[place.index].slot, space: layers[place.index].parent, layer: place)
    }
    /// In its own space, its slot is its middle.
    func anchoring(of place: Place, on placement: Animated<Placement>) -> Placing {
        Placing(
            placement: placement, slot: Self.point(.center, of: layers[place.index].size.value(at: .start, .none)),
            space: place, layer: place)
    }

    /// A placement's course. While nothing it refers to moves it's on the layer's own time, and a track stays a track.
    /// Otherwise it's looked up at the scene's moment, the one every element shares.
    private func course(of placing: Placing, _ read: @escaping (inout Evaluation, Moment) -> Point) -> Course<Point> {
        guard refersToStill(placing) else {
            return .following(Followed(in: self, changes: { changes(of: placing, $0) }, read))
        }
        // Nothing it refers to moves, so where those are at one moment is where they always are.
        return .own(
            placing.placement.mapLinearly { value in
                var evaluation = Evaluation(in: self, .none)
                return evaluation.point(value, of: placing, at: .start)
            })
    }

    // MARK: What holds still

    /// Whether all a placement refers to is known ahead, and none of that ever moves.
    private func refersToStill(_ placing: Placing) -> Bool {
        switch placing.placement {
        case .constant, .track: parts(of: placing, .none).allSatisfy { isStill($0) }
        case .input, .derived: false
        }
    }

    private func isStill(_ part: Part) -> Bool {
        switch part {
        // One that isn't known yet is being found, for something it's placed by itself: constants placed by each
        // other, which stop as they're worked out.
        case .position, .anchor: still[part] ?? true
        case .size, .scale, .rotation, .start: read(part, .none).isConstant
        }
    }

    /// Finds whether a part holds still, after all it's worked out from: each once, however many are placed by it.
    private mutating func findStill(_ part: Part) {
        let placing: Placing
        switch part {
        case .position(let place): placing = positioning(of: place)
        case .anchor(let place):
            guard case .on(let placement) = layers[place.index].anchoring else {
                still[part] = layers[place.index].size.isConstant
                return
            }
            placing = anchoring(of: place, on: placement)
        case .size, .scale, .rotation, .start: return
        }
        guard still[part] == nil else { return }
        still[part] = placing.placement.isConstant
        guard placing.placement.isConstant else { return }
        for other in parts(of: placing, .none) {
            findStill(other)
            guard isStill(other) else {
                still[part] = false
                return
            }
        }
    }

    /// Where a placement worked out from others changes in the scene.
    private func changes(of placing: Placing, _ inputs: Inputs) -> Changes {
        .union(
            [layers[placing.layer.index].timing.onScene(placing.placement.changes, until: end, inputs)]
                + reads(of: placing, inputs).filter { !$0.changes.moments.isEmpty }.map {
                    layers[$0.layer.index].timing.onScene($0.changes, until: end, inputs)
                })
    }

    // MARK: What's read

    /// Something of a layer a point is worked out from.
    private enum Part: Hashable {
        case position(Place)
        case anchor(Place)
        case size(Place)
        case scale(Place)
        case rotation(Place)
        /// Where text set along a path starts on it.
        case start(Place)
    }

    /// What reading a part comes to: whether it's one value, where it changes on its layer's time, and the parts it's
    /// worked out from in turn.
    private struct Read {
        let layer: Place
        let isConstant: Bool
        let changes: Changes
        let from: [Part]

        init<Value>(_ course: Animated<Value>, of layer: Place, from: [Part] = []) {
            (self.layer, isConstant, changes, self.from) = (layer, course.isConstant, course.changes, from)
        }
    }

    private func read(_ part: Part, _ inputs: Inputs) -> Read {
        switch part {
        case .position(let place):
            let placing = positioning(of: place)
            return Read(placing.placement, of: place, from: parts(of: placing, inputs))
        case .anchor(let place):
            guard case .on(let placement) = layers[place.index].anchoring else {
                return Read(layers[place.index].size, of: place)
            }
            return Read(placement, of: place, from: parts(of: anchoring(of: place, on: placement), inputs))
        case .size(let place): return Read(layers[place.index].size, of: place)
        case .scale(let place): return Read(layers[place.index].scale, of: place)
        case .rotation(let place): return Read(layers[place.index].rotation, of: place)
        case .start(let place): return Read(layers[place.index].text?.path?.start ?? .constant(0), of: place)
        }
    }

    /// Everything a placement is worked out from, each once, however it's come to: all a constant or a track refers
    /// to, and of a function what's seen of it. That's only for where its course changes, for an output to sample it
    /// there too: where it is never goes by it.
    private func reads(of placing: Placing, _ inputs: Inputs) -> [Read] {
        var waiting = parts(of: placing, inputs)
        guard !waiting.isEmpty else { return [] }
        var (seen, reads) = (Set<Part>(), [Read]())
        while let part = waiting.popLast() {
            guard seen.insert(part).inserted else { continue }
            let read = read(part, inputs)
            reads.append(read)
            waiting += read.from
        }
        return reads
    }

    /// What a placement's values are worked out from directly.
    private func parts(of placing: Placing, _ inputs: Inputs) -> [Part] {
        let values: [Placement]
        switch placing.placement {
        case .constant(let placement): values = [placement]
        case .input(let key): values = [inputs[key]]
        case .track(let track):
            values = track.moves.reduce(into: [track.start]) { all, move in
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
            values = (moments + between).map { derived.value(at: $0, inputs) }
        }
        // A name nothing has is only wrong of an input or a function if it's what's read, which these may never be.
        let isSeen =
            switch placing.placement {
            case .constant, .track: false
            case .input, .derived: true
            }
        return values.flatMap { value in
            (Self.isInScene(value) ? carrying(from: nil, to: placing.space) : [])
                + value.weights.keys.filter { !isSeen || isKnown($0) }.flatMap { parts(of: $0, in: placing) }
        }
    }

    private func parts(of reference: Placement.Reference, in placing: Placing) -> [Part] {
        switch reference {
        case .slot: return []
        case .width, .height: return [.size(placing.layer)]
        case .place(let name, let anchor):
            let other = named(name)
            return anchor == nil
                ? [.position(other)] + carrying(from: layers[other.index].parent, to: placing.space)
                : [.size(other)] + carrying(from: other, to: placing.space)
        case .character(let index, let name, _):
            let place = text(of: name, character: index).place
            return [.start(place)] + carrying(from: place, to: placing.space)
        }
    }

    /// What carrying a point from one layer's space to another's reads.
    private func carrying(from source: Place?, to destination: Place?) -> [Part] {
        let (out, into) = way(from: source, to: destination)
        return (out + into).flatMap { [.position($0), .anchor($0), .scale($0), .rotation($0)] }
    }

    // MARK: Looking up

    static func isInScene(_ placement: Placement) -> Bool {
        placement.scene.weight != 0 || placement.scene.sum != .zero
    }

    /// A point of a frame of a size, in the frame's own space.
    static func point(_ anchor: Anchor, of size: Size) -> Point {
        Point(x: anchor.x * size.width.points, y: anchor.y * size.height.points)
    }

    func named(_ name: String) -> Place {
        guard let place = names[name] else { preconditionFailure("no element is named \"\(name)\"") }
        return place
    }

    /// The text an element draws, and the layer drawing it: the element's, or, with padding or a background, the one
    /// inside it.
    func text(of name: String, character index: Int) -> (place: Place, text: Layer.Text) {
        guard let found = drawn(named(name), character: index) else {
            preconditionFailure("\"\(name)\" has no character \(index)")
        }
        return found
    }
    private func drawn(_ element: Place, character index: Int) -> (place: Place, text: Layer.Text)? {
        let inside = places[layers[element.index].identity.appending(.content)]
        for place in [element, inside].compactMap({ $0 }) {
            guard let text = layers[place.index].text else { continue }
            return text.characters.indices.contains(index) ? (place, text) : nil
        }
        return nil
    }

    private func isKnown(_ reference: Placement.Reference) -> Bool {
        switch reference {
        case .slot, .width, .height: true
        case .place(let name, _): names[name] != nil
        case .character(let index, let name, _): names[name].map { drawn($0, character: index) != nil } ?? false
        }
    }

    /// The layers a point is carried through from one layer's space to another's, none being the scene's: out of those
    /// holding it, innermost first, only as far as one that holds both, as Core Animation's `convert(_:from:)` does, so
    /// a layer can be anchored on a point inside itself; then into those holding the other, outermost first.
    func way(from source: Place?, to destination: Place?) -> (out: [Place], into: [Place]) {
        if source == destination { return ([], []) }
        // Both end with the layers that hold both.
        let (out, into) = (layers.ancestors(of: source), layers.ancestors(of: destination))
        let shared = zip(out.reversed(), into.reversed()).prefix { $0 == $1 }.count
        return (Array(out.dropLast(shared)), into.dropLast(shared).reversed())
    }

    /// An element's frame as the scene sees it at a moment.
    func frame(of identity: Identity, at moment: Moment) -> MatchedMove.Frame {
        let place = place(of: identity)
        let laid = layers[place.index]
        let own = laid.timing.own(moment, .none)
        let size = laid.size.value(at: own, .none)
        var evaluation = Evaluation(in: self, .none)
        func corner(_ x: Double, _ y: Double) -> Point {
            evaluation.convert(Self.point(Anchor(x: x, y: y), of: size), from: place, to: nil, at: moment)
        }
        return MatchedMove.Frame(
            origin: corner(0, 0), across: corner(1, 0), down: corner(0, 1), size: size,
            scale: layers.ancestors(of: place).reduce(1.0) { scale, holder in
                scale
                    * layers[holder.index].scale.value(at: layers[holder.index].timing.own(moment, .none), .none).factor
            },
            outline: laid.content?.outline?.value(at: own, .none), color: laid.content?.color?.value(at: own, .none))
    }
}

extension [Space.Laid] {
    /// A layer and each layer holding it, innermost first.
    func ancestors(of place: Space.Place?) -> [Space.Place] {
        var chain: [Space.Place] = []
        var current = place
        while let layer = current {
            chain.append(layer)
            current = self[layer.index].parent
        }
        return chain
    }
}

/// Points of a space worked out for one picture, or for one value read alone. It's made to work something out and then gone:
/// the space keeps nothing of it.
struct Evaluation {
    private let space: Space
    let inputs: Inputs
    /// What's being worked out now, each for the one before it: come to again, it would never end.
    private var steps: [Step] = []
    /// What's been worked out, for all that's placed by the same thing: without it, each of a chain placed by the two
    /// before it would double the work.
    private var found: [Step: Point] = [:]
    /// Where each layer's space sits at a moment, for all that's carried through it.
    private var transforms: [Carried: Transform] = [:]

    /// A point of a layer at a moment of the scene's. The moment is part of what it is: what a layer that starts later
    /// refers to is read as it is at its start until then, so one picture can need a layer at two moments.
    private struct Step: Hashable {
        enum Point: Hashable { case position, anchor }
        let point: Point
        let layer: Space.Place
        let moment: Moment
    }

    private struct Carried: Hashable {
        let layer: Space.Place
        let moment: Moment
    }

    /// The layers that aren't in the picture at some time, for being behind something.
    let covered: Composition.Covered

    init(in space: Space, _ inputs: Inputs, less covered: Composition.Covered = .none) {
        (self.space, self.inputs, self.covered) = (space, inputs, covered)
    }

    /// A placement's point at a moment of the scene's: its value at the layer's own moment then, and what that refers
    /// to where it is at the scene's, never before the layer's time starts.
    mutating func point(of placing: Space.Placing, at scene: Moment) -> Point {
        let timing = space.layers[placing.layer.index].timing
        return point(
            placing.placement.value(at: timing.own(scene, inputs), inputs), of: placing, at: timing.following(scene))
    }

    /// The point a placement's value says, everything it refers to being where it is at a moment of the scene's.
    mutating func point(_ value: Placement, of placing: Space.Placing, at scene: Moment) -> Point {
        var (x, y) = (value.offset.x, value.offset.y)
        if Space.isInScene(value) {
            let (weight, sum) = (value.scene.weight, value.scene.sum)
            let point = convert(sum, from: nil, to: placing.space, at: scene)
            (x, y) = (x + point.x, y + point.y)
            // The sum was carried as one point of the scene, and it's this many.
            if weight != 1 {
                let corner = convert(.zero, from: nil, to: placing.space, at: scene)
                (x, y) = (x + (weight - 1) * corner.x, y + (weight - 1) * corner.y)
            }
        }
        for (reference, weight) in value.weights {
            let point = point(of: reference, in: placing, at: scene)
            (x, y) = (x + weight * point.x, y + weight * point.y)
        }
        return Point(x: x, y: y)
    }

    private mutating func point(of reference: Placement.Reference, in placing: Space.Placing, at scene: Moment)
        -> Point
    {
        switch reference {
        case .slot: return placing.slot
        case .width: return Point(x: size(of: placing.layer, at: scene).width.points, y: 0)
        case .height: return Point(x: 0, y: size(of: placing.layer, at: scene).height.points)
        case .place(let name, let anchor):
            let other = space.named(name)
            // Its position is its own anchor's point, in its parent's space; another point of its frame is in its own.
            guard let anchor else {
                return convert(
                    position(of: other, at: scene), from: space.layers[other.index].parent, to: placing.space,
                    at: scene)
            }
            return convert(
                Space.point(anchor, of: size(of: other, at: scene)), from: other, to: placing.space, at: scene)
        case .character(let index, let name, let anchor):
            let (place, text) = space.text(of: name, character: index)
            // Set along a path, a character moves as the text's start along it does.
            let point =
                text.path.map { path in
                    text.character(
                        index, at: anchor, startingAt: path.start.value(at: own(place, at: scene), inputs))
                } ?? text.characters[index].point(at: anchor)
            return convert(point, from: place, to: placing.space, at: scene)
        }
    }

    /// A point in one layer's space as a point in another's; none is the scene's.
    mutating func convert(_ point: Point, from source: Space.Place?, to destination: Space.Place?, at scene: Moment)
        -> Point
    {
        let (out, into) = space.way(from: source, to: destination)
        var point = point
        for layer in out { point = transform(of: layer, at: scene).apply(to: point) }
        for layer in into { point = transform(of: layer, at: scene).inverse(of: point) }
        return point
    }

    /// Where a layer's space sits in its parent's.
    private mutating func transform(of place: Space.Place, at scene: Moment) -> Transform {
        let carried = Carried(layer: place, moment: scene)
        if let known = transforms[carried] { return known }
        let own = own(place, at: scene)
        let transform = Transform(
            position: position(of: place, at: scene), anchor: anchor(of: place, at: scene),
            scale: space.layers[place.index].scale.value(at: own, inputs),
            rotation: space.layers[place.index].rotation.value(at: own, inputs))
        transforms[carried] = transform
        return transform
    }

    mutating func position(of place: Space.Place, at scene: Moment) -> Point {
        point(of: space.positioning(of: place), for: Step(point: .position, layer: place, moment: scene))
    }

    mutating func anchor(of place: Space.Place, at scene: Moment) -> Point {
        switch space.layers[place.index].anchoring {
        case .frame(let anchor): Space.point(anchor, of: size(of: place, at: scene))
        case .on(let placement):
            point(
                of: space.anchoring(of: place, on: placement),
                for: Step(point: .anchor, layer: place, moment: scene))
        }
    }

    private mutating func point(of placing: Space.Placing, for step: Step) -> Point {
        if let found = found[step] { return found }
        precondition(
            !steps.contains(step),
            "placed relative to where it is itself, at \(step.moment.seconds) s: "
                + (steps + [step]).map { "\(space.layers[$0.layer.index].identity)" }.joined(separator: " → "))
        steps.append(step)
        let point = point(of: placing, at: step.moment)
        steps.removeLast()
        found[step] = point
        return point
    }

    private func size(of place: Space.Place, at scene: Moment) -> Size {
        space.layers[place.index].size.value(at: own(place, at: scene), inputs)
    }

    private func own(_ place: Space.Place, at scene: Moment) -> Moment {
        space.layers[place.index].timing.own(scene, inputs)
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
