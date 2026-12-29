public import Blink

/// When a thing in a scene can't be seen for what's in front of it, worked out ahead from the scene, as its lives are:
/// between two of the moments anything comes, goes, starts or stops changing at, everywhere a thing may draw is
/// compared with what a solid thing in front of it is sure to cover. Nothing is drawn for it, and no frame is gone
/// through: how long a scene is doesn't make it longer to work out.
///
/// It only ever says too little. Where a thing may be isn't known, or the thing in front moves in a way that leaves
/// nothing it surely covers, the thing behind stays. A thing behind several things that only cover it together stays
/// too.
extension Composition {
    package struct Covered {
        /// The stretches each layer can't be seen in, in order and apart: all it holds can't be either.
        fileprivate(set) var layers: [ObjectIdentifier: [ClosedRange<Moment>]] = [:]
        /// The same by what each is.
        package fileprivate(set) var things: [Identity: [ClosedRange<Moment>]] = [:]
        /// The layers that can't be seen at the scene's last moment, which is in no stretch: a stretch goes up to its
        /// end and not to it, and what covers up to the scene's end may have gone by then.
        fileprivate var last: Set<ObjectIdentifier> = []
        fileprivate let end: Moment

        var isEmpty: Bool { layers.isEmpty && last.isEmpty }
        /// Nothing behind anything.
        static var none: Self { Covered(end: .start) }

        /// Whether a layer is behind something at a moment: from the start of a stretch up to its end.
        func holds(_ layer: ObjectIdentifier, at moment: Moment) -> Bool {
            guard moment < end else { return last.contains(layer) }
            guard let stretches = layers[layer] else { return false }
            return stretches.contains { !(moment < $0.lowerBound) && moment < $0.upperBound }
        }

        fileprivate mutating func note(_ layer: Layer, _ stretch: ClosedRange<Moment>) {
            guard stretch.lowerBound < end else {
                last.insert(layer.key)
                return
            }
            var stretches = layers[layer.key] ?? []
            if let last = stretches.last, !(last.upperBound < stretch.lowerBound) {
                stretches[stretches.count - 1] = last.lowerBound...max(last.upperBound, stretch.upperBound)
            } else {
                stretches.append(stretch)
            }
            (layers[layer.key], things[layer.identity]) = (stretches, stretches)
        }
    }

    /// How many times a stretch is halved to find the part of it a thing is covered in, where it or what could cover
    /// it moves: so the shortest part looked at is a sixty-fourth of the stretch, and no shorter than a frame is.
    private static var mostHalvings: Int { 6 }

    /// A layer as the scene's list has it, back to front, each before what it holds.
    private struct Thing {
        let layer: Layer
        /// The timing of what holds it.
        let timing: Timing
        /// The layers that hold it, the outermost first, and those of them that are masks.
        let holders: [Int]
        let masks: [Int]
        /// The moments it or anything that holds it comes, goes, starts or stops changing at.
        let cuts: [Moment]
        /// The last of all it holds: itself when it holds nothing.
        var last: Int
        /// All it may draw in the whole scene, where that's known.
        var reach: Rect?
        /// Whether it's a shape filled with a colour, with nothing done to its picture: what could cover.
        var isFilled = false
    }

    /// Each thing against only the solid things in front of it that reach where it does, between only the moments one
    /// of them or the thing itself changes at: so what a scene costs goes by what happens in it and where, not by how
    /// many things it has times how many moments.
    static func covered(_ layers: [Layer], in room: Rect, during whole: ClosedRange<Moment>) -> Covered {
        var covered = Covered(end: whole.upperBound)
        var things: [Thing] = []
        func gather(_ layers: [Layer], on timing: Timing, held holders: [Int], _ masks: [Int], _ cuts: [Moment]) {
            for layer in layers {
                var own = cuts
                for life in layer.lives(during: whole, on: timing) {
                    own.append(life.from)
                    if let until = life.until { own.append(until) }
                    for change in life.changes { own.append(contentsOf: [change.from, change.until]) }
                }
                let index = things.count
                things.append(
                    Thing(layer: layer, timing: timing, holders: holders, masks: masks, cuts: own, last: index))
                switch layer.content {
                case .group(let held):
                    gather(held, on: layer.own(timing), held: holders + [index], masks, own)
                case .masked(let held, _):
                    gather(held, on: layer.own(timing), held: holders + [index], masks + [index], own)
                case .shape(let shape):
                    things[index].isFilled =
                        layer.filters.isEmpty
                        && shape.coats.contains { coat in
                            if coat.stroke == nil, case .color = coat.paint { true } else { false }
                        }
                case .text, .line: break
                }
                things[index].last = things.count - 1
            }
        }
        gather(layers, on: .scene, held: [], [], [])
        let all = Sight(room: room, stretch: whole)
        for index in things.indices {
            guard let chain = all.chain(of: things[index], among: things),
                let reach = things[index].layer.reach(during: whole, on: things[index].timing)
            else { continue }
            things[index].reach = Picture.box(around: Picture.corners(of: reach).map(chain.space.point))
        }
        let filled = things.indices.filter { things[$0].isFilled }
        // What's made from what's behind it shows that: while it shows, nothing in front of it hides what's behind it.
        let glass = things.indices.filter { things[$0].layer.readsBehind }
        guard !filled.isEmpty else { return covered }
        let instant = Duration(attoseconds: 1)

        // The filled things by where they reach, in squares the room is cut into: a thing is asked only of those that
        // reach into a square it does, and of those whose reach isn't known.
        let side = max(room.size.width.points, room.size.height.points, 1) / 32
        func squares(_ reach: Rect) -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
            func square(_ offset: Double) -> Int { max(0, min(31, Int((offset / side).rounded(.down)))) }
            let (left, top) = (square(reach.origin.x - room.origin.x), square(reach.origin.y - room.origin.y))
            let right = square(reach.origin.x + reach.size.width.points - room.origin.x)
            let bottom = square(reach.origin.y + reach.size.height.points - room.origin.y)
            return (left...max(left, right), top...max(top, bottom))
        }
        var (inSquare, anywhere): ([[Int]], [Int]) = (Array(repeating: [], count: 32 * 32), [])
        for index in filled {
            guard let reach = things[index].reach else {
                anywhere.append(index)
                continue
            }
            let (columns, rows) = squares(reach)
            for row in rows { for column in columns { inSquare[row * 32 + column].append(index) } }
        }
        func near(_ reach: Rect) -> [Int] {
            let (columns, rows) = squares(reach)
            var found = Set(anywhere)
            for row in rows { for column in columns { found.formUnion(inSquare[row * 32 + column]) } }
            return found.sorted()
        }
        // What each solid thing covers in each stretch it's been asked of, for all the things behind it.
        struct Stretch: Hashable {
            let front: Int
            let (from, until): (Moment, Moment)
        }
        var solids: [Stretch: Sight.Solid] = [:]
        // From the front: by the time a thing is looked at, it's known when each glass in front of it is covered.
        for thing in things.reversed() {
            // What could cover it: filled, in front of it, in no mask it isn't in too, and reaching where it does.
            let fronts = (thing.reach.map(near) ?? filled).filter { front in
                guard thing.last < front, things[front].masks.allSatisfy(thing.holders.contains) else { return false }
                guard let one = thing.reach, let other = things[front].reach else { return true }
                return one.meets(other)
            }
            // What's inside something with a filter on it isn't looked at by itself: the filter's picture is made from
            // it, and may show where it doesn't. All that has the filter on it is looked at as one thing.
            guard !fronts.isEmpty, !thing.holders.contains(where: { !things[$0].layer.filters.isEmpty }) else {
                continue
            }
            /// The glass between it and something in front of it, and whether one shows in a stretch: it's there, and
            /// not covered itself. Then what's in front of the glass hides nothing behind it.
            func between(_ front: Int) -> ArraySlice<Int> {
                glass[(glass.firstIndex { thing.last < $0 } ?? glass.count)...].prefix { $0 < front }
            }
            func shows(_ pane: Int, _ sight: Sight) -> Bool {
                sight.isThere(things[pane], among: things)
                    && !([pane] + things[pane].holders).contains {
                        covered.holds(things[$0].layer.key, at: sight.stretch.lowerBound)
                    }
            }
            /// Whether it's covered all through a stretch; where it or what could cover it moves, in the halves of
            /// the stretch, as far as that says more.
            func look(from: Moment, until: Moment, halved: Int, at fronts: [Int]) {
                // Read to the instant before the next, which is the next stretch's.
                let sight = Sight(room: room, stretch: from...max(from, until.advanced(by: .zero - instant)))
                guard sight.isThere(thing, among: things), let chain = sight.chain(of: thing, among: things),
                    let reach = thing.layer.reach(during: sight.stretch, on: thing.timing)
                else { return }
                let corners = Picture.corners(of: reach).map(chain.space.point)
                // Where it is as the stretch begins, when it moves in it: all it reaches is more than that.
                let first = thing.layer.reach(during: from...from, on: thing.timing)
                let begins = first == reach ? nil : first.map { Picture.corners(of: $0).map(chain.space.point) }
                // Those a shorter stretch could say more of: the rest are sure of nothing in any part of this one.
                var unsure: [Int] = []
                for front in fronts where !between(front).contains(where: { shows($0, sight) }) {
                    let key = Stretch(front: front, from: from, until: until)
                    let solid = solids[key] ?? sight.solid(of: things[front], among: things)
                    solids[key] = solid
                    switch sight.cover(solid, over: corners, beginning: begins) {
                    case .covers:
                        covered.note(thing.layer, from...until)
                        return
                    case .might: unsure.append(front)
                    case .cannot: break
                    }
                }
                guard !unsure.isEmpty, halved < mostHalvings, .milliseconds(30) < until.since(from) else { return }
                let middle = from.advanced(by: until.since(from) / 2)
                look(from: from, until: middle, halved: halved + 1, at: unsure)
                look(from: middle, until: until, halved: halved + 1, at: unsure)
            }
            var cuts = Set(thing.cuts)
            for front in fronts {
                cuts.formUnion(things[front].cuts)
                for pane in between(front) {
                    cuts.formUnion(things[pane].cuts)
                    for stretch in ([pane] + things[pane].holders).flatMap({
                        covered.layers[things[$0].layer.key] ?? []
                    }) {
                        cuts.formUnion([stretch.lowerBound, stretch.upperBound])
                    }
                }
            }
            cuts.formUnion([whole.lowerBound, whole.upperBound])
            let moments = cuts.filter { whole.contains($0) }.sorted()
            for (from, until) in zip(moments, moments.dropFirst()) {
                look(from: from, until: until, halved: 0, at: fronts)
            }
            // And the scene's last moment, by itself.
            look(from: whole.upperBound, until: whole.upperBound, halved: 0, at: fronts)
        }
        return covered
    }

    /// One stretch of the scene, and what's asked of things in it.
    private struct Sight {
        let room: Rect
        let stretch: ClosedRange<Moment>

        /// What holds a thing: where its space is in the scene, when it stays there all through the stretch, and
        /// whether all of it is fully opaque and as it's drawn, so that what it holds can cover.
        struct Chain {
            let space: Picture.Space
            let isOpaque: Bool
        }

        /// What a solid thing does to what's behind it in the stretch.
        enum Cover {
            /// All of it is behind the thing all through.
            case covers
            /// It isn't for sure, and a shorter stretch could say more: one of the two moves, and they reach into
            /// each other.
            case might
            case cannot
        }

        /// Whether a thing shows at some moment of the stretch: it does, and so does all that holds it.
        func isThere(_ thing: Thing, among things: [Thing]) -> Bool {
            !thing.layer.isUnseen(during: stretch, on: thing.timing)
                && !thing.holders.contains { things[$0].layer.isUnseen(during: stretch, on: things[$0].timing) }
        }

        func chain(of thing: Thing, among things: [Thing]) -> Chain? {
            var chain = Chain(space: .scene, isOpaque: true)
            for holder in thing.holders {
                let (layer, own) = (things[holder].layer, things[holder].layer.own(things[holder].timing))
                guard let place = own.constant(of: layer.position, during: stretch),
                    let anchor = own.constant(of: layer.anchor, during: stretch),
                    let scale = own.constant(of: layer.scale, during: stretch),
                    let rotation = own.constant(of: layer.rotation, during: stretch)
                else { return nil }
                let opacity = own.constant(of: layer.opacity, during: stretch)
                chain = Chain(
                    space: chain.space.inside(
                        at: place, anchor: anchor, scale: scale, rotation: rotation, opacity: opacity ?? .solid),
                    isOpaque: chain.isOpaque && opacity == .solid && layer.filters.isEmpty)
            }
            return chain
        }

        /// What a filled thing is sure to cover in the stretch, whatever is behind it: worked out once for a stretch,
        /// and asked of for each thing behind.
        enum Solid {
            /// It stays: its own outline, with no dent in it.
            case stays([Point])
            /// It only slides: the box all the places it's at share, when they share one; all it reaches meanwhile;
            /// and the box around it at the first of them.
            case slides(steady: Rect?, reach: Rect, first: Rect)
            /// It isn't there, isn't solid, or turns or scales: sure of nothing.
            case none
        }

        func solid(of front: Thing, among things: [Thing]) -> Solid {
            let (layer, own) = (front.layer, front.layer.own(front.timing))
            guard isThere(front, among: things), case .shape(let shape) = layer.content,
                Self.isSolid(shape, during: stretch, on: own), case .constant(let outline) = shape.outline,
                case .constant(let size) = layer.size, own.constant(of: layer.opacity, during: stretch) == .solid,
                let chain = chain(of: front, among: things), chain.isOpaque,
                let anchor = own.constant(of: layer.anchor, during: stretch),
                let scale = own.constant(of: layer.scale, during: stretch),
                let rotation = own.constant(of: layer.rotation, during: stretch)
            else { return .none }
            let path = Layer.Path(outline.path(in: size))
            if let place = own.constant(of: layer.position, during: stretch) {
                let space = chain.space.inside(
                    at: place, anchor: anchor, scale: scale, rotation: rotation, opacity: .solid)
                guard let shape = Picture.corners(of: path.map(space.point)), Self.hasNoDent(shape) else {
                    return .none
                }
                return .stays(shape)
            }
            guard let reach = layer.reach(during: stretch, on: front.timing),
                let swept = Picture.box(around: Picture.corners(of: reach).map(chain.space.point)),
                let first = Self.box(
                    of: path, at: own.values(of: layer.position, during: stretch)?.first, anchor, scale, rotation,
                    chain)
            else { return .none }
            return .slides(steady: steady(path, of: layer, in: chain, on: own), reach: swept, first: first)
        }

        /// What a solid thing in front does to an outline behind it. With where the thing behind is as the stretch
        /// begins, when it moves in it: then a shorter stretch could say more.
        func cover(_ solid: Solid, over corners: [Point], beginning: [Point]?) -> Cover {
            switch solid {
            case .none: return .cannot
            case .stays(let shape):
                if isHidden(corners, behind: shape) { return .covers }
                // It stays: a shorter stretch says more only of a thing behind it that moves, reaches under it, and
                // is small enough to be all under it at some moment.
                guard let beginning, let behind = Picture.box(around: corners), let over = Picture.box(around: shape),
                    behind.meets(over), let small = Picture.box(around: beginning), fits(small, in: over)
                else { return .cannot }
                return .might
            case .slides(let steady, let reach, let first):
                if let steady, isHidden(corners, behind: Picture.corners(of: steady)) { return .covers }
                // It slides: sure of more in a shorter stretch, when it reaches where the thing is and is big enough
                // to have the thing all under it at some moment.
                guard let behind = Picture.box(around: corners), reach.meets(behind),
                    fits(beginning.flatMap(Picture.box(around:)) ?? behind, in: first)
                else { return .cannot }
                return .might
            }
        }

        /// Whether as much of a box as is in the room is small enough to be all behind another, with a point to spare
        /// at each edge that isn't the room's.
        private func fits(_ box: Rect, in cover: Rect) -> Bool {
            guard let seen = box.shared(room) else { return false }
            let (right, bottom) = (seen.origin.x + seen.size.width.points, seen.origin.y + seen.size.height.points)
            let across =
                (seen.origin.x > room.origin.x ? 1.0 : 0) + (right < room.origin.x + room.size.width.points ? 1.0 : 0)
            let down =
                (seen.origin.y > room.origin.y ? 1.0 : 0)
                + (bottom < room.origin.y + room.size.height.points ? 1.0 : 0)
            return seen.size.width.points + across <= cover.size.width.points
                && seen.size.height.points + down <= cover.size.height.points
        }

        /// The box around a shape at one place.
        private static func box(
            of path: Layer.Path, at place: Point?, _ anchor: Point, _ scale: Scale, _ rotation: Angle, _ chain: Chain
        ) -> Rect? {
            guard let place else { return nil }
            let space = chain.space.inside(at: place, anchor: anchor, scale: scale, rotation: rotation, opacity: .solid)
            return Picture.box(around: path.points.map(space.point))
        }

        /// Whether a shape is filled all over with one colour that's nowhere see-through, all through the stretch.
        private static func isSolid(_ shape: Layer.Shape, during stretch: ClosedRange<Moment>, on own: Timing) -> Bool {
            shape.coats.contains { coat in
                guard coat.stroke == nil, case .color(let color) = coat.paint else { return false }
                return own.constant(of: color, during: stretch)?.alpha == .solid
            }
        }

        /// What a solid shape that only slides covers wherever it is in the stretch: the box inside it, where every
        /// place it's at has it. None when it turns or scales too, or slides further than it's wide.
        private func steady(_ path: Layer.Path, of layer: Layer, in chain: Chain, on own: Timing) -> Rect? {
            guard let anchor = own.constant(of: layer.anchor, during: stretch),
                let scale = own.constant(of: layer.scale, during: stretch),
                let rotation = own.constant(of: layer.rotation, during: stretch),
                let places = own.values(of: layer.position, during: stretch), let between = Picture.box(around: places)
            else { return nil }
            var shared: Rect?
            for place in Picture.corners(of: between) {
                let space = chain.space.inside(
                    at: place, anchor: anchor, scale: scale, rotation: rotation, opacity: .solid)
                guard let corners = Picture.corners(of: path.map(space.point)), Self.hasNoDent(corners),
                    let inside = Self.box(inside: corners)
                else { return nil }
                guard let both = shared.map({ $0.shared(inside) }) ?? inside else { return nil }
                shared = both
            }
            guard let shared, shared.size.width.points > 2, shared.size.height.points > 2 else { return nil }
            return shared
        }

        /// A box inside an outline with no dent in it: the box around it, drawn in until its corners are inside.
        private static func box(inside corners: [Point]) -> Rect? {
            guard let around = Picture.box(around: corners) else { return nil }
            let turn = turn(of: corners)
            func drawn(in part: Double) -> Rect {
                let (x, y) = (around.size.width.points * part, around.size.height.points * part)
                return Rect(
                    origin: Point(x: around.origin.x + x, y: around.origin.y + y),
                    size: Size(
                        width: Distance(clamping: around.size.width.points - 2 * x),
                        height: Distance(clamping: around.size.height.points - 2 * y)))
            }
            func fits(_ part: Double) -> Bool {
                Picture.corners(of: drawn(in: part)).allSatisfy { point in
                    sides(corners).allSatisfy { depth(of: point, behind: $0, turn) >= 0 }
                }
            }
            if fits(0) { return around }
            var (out, within) = (0.0, 0.5)
            guard fits(0.499) else { return nil }
            within = 0.499
            for _ in 0..<16 {
                let middle = (out + within) / 2
                if fits(middle) { within = middle } else { out = middle }
            }
            return drawn(in: within)
        }

        /// Whether all of an outline is behind a solid shape with no dent in it: a point in from the shape's edge, where a drawn edge
        /// is soft, unless that edge is at the room's or past it.
        private func isHidden(_ corners: [Point], behind shape: [Point]) -> Bool {
            guard let around = Picture.box(around: corners), let box = around.shared(room),
                let over = Picture.box(around: shape), Self.holds(over, box)
            else { return false }
            // Only what of it is in the room can be seen at all: where it goes past the room, the box around that.
            let corners = Self.holds(room, around) ? corners : Picture.corners(of: box)
            let turn = Self.turn(of: shape)
            return Self.sides(shape).allSatisfy { side in
                let least = isOutsideRoom(side) ? 0.0 : 1.0
                return corners.allSatisfy { Self.depth(of: $0, behind: side, turn) >= least }
            }
        }

        private func isOutsideRoom(_ side: (from: Point, to: Point)) -> Bool {
            let (right, bottom) = (room.origin.x + room.size.width.points, room.origin.y + room.size.height.points)
            return side.from.x <= room.origin.x && side.to.x <= room.origin.x
                || side.from.y <= room.origin.y && side.to.y <= room.origin.y
                || side.from.x >= right && side.to.x >= right || side.from.y >= bottom && side.to.y >= bottom
        }

        private static func holds(_ box: Rect, _ other: Rect) -> Bool {
            box.origin.x <= other.origin.x && box.origin.y <= other.origin.y
                && other.origin.x + other.size.width.points <= box.origin.x + box.size.width.points
                && other.origin.y + other.size.height.points <= box.origin.y + box.size.height.points
        }

        /// An outline's sides, those of no length left out.
        private static func sides(_ outline: [Point]) -> [(from: Point, to: Point)] {
            outline.indices.compactMap { index in
                let (from, to) = (outline[index], outline[(index + 1) % outline.count])
                return from == to ? nil : (from, to)
            }
        }

        /// Which way an outline goes round: one, or minus one.
        private static func turn(of outline: [Point]) -> Double {
            var twice = 0.0
            for side in sides(outline) { twice += side.from.x * side.to.y - side.to.x * side.from.y }
            return twice < 0 ? -1 : 1
        }

        /// How far inside a side a point is, for an outline that goes round the way given: less than nothing outside.
        private static func depth(of point: Point, behind side: (from: Point, to: Point), _ turn: Double) -> Double {
            let (x, y) = (side.to.x - side.from.x, side.to.y - side.from.y)
            return turn * (x * (point.y - side.from.y) - y * (point.x - side.from.x)) / (x * x + y * y).squareRoot()
        }

        /// Whether an outline has no dent in it: it turns the same way at every corner.
        private static func hasNoDent(_ outline: [Point]) -> Bool {
            let sides = sides(outline)
            guard sides.count > 2 else { return false }
            var (left, right) = (false, false)
            for index in sides.indices {
                let (one, next) = (sides[index], sides[(index + 1) % sides.count])
                let cross =
                    (one.to.x - one.from.x) * (next.to.y - next.from.y)
                    - (one.to.y - one.from.y) * (next.to.x - next.from.x)
                if cross > 1e-9 { left = true } else if cross < -1e-9 { right = true }
            }
            return !(left && right)
        }
    }
}

extension Layer {
    /// All it may draw in a stretch of the scene, in the space of what holds it: wherever it is in the stretch, however
    /// scaled and turned. It can be more than it draws, never less; none when that isn't known.
    func reach(during stretch: ClosedRange<Moment>, on timing: Timing) -> Rect? {
        let own = own(timing)
        guard let drawn = drawing(during: stretch, on: own), let places = own.values(of: position, during: stretch),
            let anchors = own.values(of: anchor, during: stretch), let scales = own.values(of: scale, during: stretch)
        else { return nil }
        let corners = Picture.corners(of: drawn)
        var reach: Rect?
        if anchors.count == 1, scales.count == 1, let turn = own.constant(of: rotation, during: stretch) {
            // It stays as it is, and where it is or only slides: the box around it at each place it's between.
            for place in places {
                let space = Picture.Space.scene.inside(
                    at: place, anchor: anchors[0], scale: scales[0], rotation: turn, opacity: .solid)
                guard let around = Picture.box(around: corners.map(space.point)) else { continue }
                reach = reach?.joined(around) ?? around
            }
        } else {
            // It turns or scales: as far from each place it's at as its furthest corner is from its anchor, however
            // it's turned.
            let far =
                anchors.flatMap { anchor in
                    corners.map { corner -> Double in
                        let (x, y) = (corner.x - anchor.x, corner.y - anchor.y)
                        return (x * x + y * y).squareRoot()
                    }
                }.max() ?? 0
            let scale = scales.map { abs($0.factor) }.max() ?? 0
            for place in places {
                let around = Rect(origin: place, size: Size(width: .zero, height: .zero)).grown(by: far * scale)
                reach = reach?.joined(around) ?? around
            }
        }
        guard var reach else { return nil }
        // A filter is as big as the space that holds the layer makes it, and goes past what it's on.
        for filter in filters {
            switch filter {
            case .blur(let radius):
                guard let most = own.values(of: radius, during: stretch)?.map({ $0.points }).max() else { return nil }
                reach = reach.grown(by: 3 * most)
            case .shadow(_, let radius, let offset):
                guard let most = own.values(of: radius, during: stretch)?.map({ $0.points }).max() else { return nil }
                reach = reach.joined(reach.grown(by: 3 * most).moved(x: offset.x, y: offset.y))
            case .glass(let glass):
                // As far as its shadow, the softening of what's behind it and its outline go.
                let optics = GlassOptics(glass.variant)
                let inner = min(reach.size.width.points, reach.size.height.points) / 2
                let softest = max(optics.softness(inner: inner), optics.halo(inner: inner).softness)
                let shadow: (softness: Double, drop: Double) =
                    optics.shadow.darkness > 0 ? (optics.shadow.softness, optics.shadow.drop) : (0, 0)
                reach = reach.grown(by: 3 * max(shadow.softness, softest) + shadow.drop + 1)
            // Its picture as it is goes no further than what it holds.
            case .whole: break
            }
        }
        return reach
    }

    /// All it may draw in a stretch, in its own space.
    private func drawing(during stretch: ClosedRange<Moment>, on own: Timing) -> Rect? {
        switch content {
        case .shape(let shape):
            guard case .constant(let outline) = shape.outline, case .constant(let size) = size else { return nil }
            var edge = 0.0
            for coat in shape.coats {
                guard let stroke = coat.stroke else { continue }
                guard let widths = own.values(of: stroke.width, during: stretch) else { return nil }
                edge = widths.reduce(edge) { max($0, $1.points) }
            }
            return Picture.box(around: Path(outline.path(in: size)).points)?.grown(by: edge)
        case .text:
            guard case .constant(let size) = size else { return nil }
            return Rect(origin: .zero, size: size).grown(by: size.height.points / 2)
        case .line: return nil
        case .group(let held), .masked(let held, _):
            var all: Rect?
            for layer in held where !layer.isUnseen(during: stretch, on: own) {
                guard let reach = layer.reach(during: stretch, on: own) else { return nil }
                all = all?.joined(reach) ?? reach
            }
            return all
        }
    }
}
