/// How a layer's own time is read from the scene's, as Core Animation's timing is of a layer's: every run it's in,
/// applied going down. It isn't a clock, a source of now: the moment is always given. A value is only ever read this way,
/// from the scene's to a layer's, never back, so a time that's held, eased or run back is read as one that's shifted.
/// Only where a course changes is found the other way, for an output to sample there too.
public struct Timing {
    /// When its time starts in the scene's, while every run it's in only shifts it; none once one does more.
    public let shift: Moment?
    /// Its own moment at a moment of the scene's; before its time starts, its first.
    public let own: (_ scene: Moment, Inputs) -> Moment
    /// Its own moment at a moment of the scene's, while every run it's in shows; none while one doesn't.
    public let shown: (_ scene: Moment, Inputs) -> Moment?
    /// Where changes on its own time are on the scene's, up to a moment of the scene's.
    private let onScene: (_ own: Changes, _ end: Moment, Inputs) -> Changes
    /// The latest its own time gets to by a moment of the scene's.
    private let latest: (_ end: Moment, Inputs) -> Moment

    /// The scene's own time, read as it is.
    public static var scene: Timing {
        Timing(
            shift: .start, own: { scene, _ in scene }, shown: { scene, _ in scene }, onScene: { own, _, _ in own },
            latest: { end, _ in end })
    }

    /// Where a course on its own time changes on the scene's, until a moment: each time its own time gets there, and
    /// where that starts again.
    public func onScene(_ own: Changes, until end: Moment, _ inputs: Inputs) -> Changes { onScene(own, end, inputs) }

    /// The timing of what's in a run held by what has this timing.
    public func inside(_ window: Run.Window) -> Timing {
        let shown: (Moment, Inputs) -> Moment? = { [shown] scene, inputs in
            shown(scene, inputs).flatMap { window.moment(at: $0, inputs) }
        }
        let onScene: (Changes, Moment, Inputs) -> Changes = { [onScene, latest] own, end, inputs in
            onScene(window.held(own, until: latest(end, inputs), inputs), end, inputs)
        }
        let latest: (Moment, Inputs) -> Moment = { [latest] end, inputs in
            window.latest(by: latest(end, inputs), inputs)
        }
        if let shift, window.isShift {
            let start = shift.advanced(by: window.start.sinceStart)
            return Timing(
                shift: start, own: { scene, _ in Moment(sinceStart: scene.since(start)) }, shown: shown,
                onScene: onScene,
                latest: latest)
        }
        return Timing(
            shift: nil, own: { [own] in window.heldMoment(at: own($0, $1), $1) }, shown: shown, onScene: onScene,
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
    fileprivate func latest(by end: Moment, _ inputs: Inputs) -> Moment {
        let latest = paced(until: end, inputs).map { $0.own }.max() ?? .start
        guard let loop, loop > .zero else { return latest }
        return min(latest, .start + loop)
    }

    /// Its time before it starts again, at moments since it started, so that it goes one way between two: at each turn
    /// of a rate or a track of Blink's own curves, exactly; of a function of one's own, which could turn anywhere, at
    /// steps, so one that turns twice inside a step is taken to go one way through it.
    private func paced(until end: Moment, _ inputs: Inputs) -> [(since: Moment, own: Moment)] {
        let last = max(.start, Moment(sinceStart: end.since(start)))
        switch pace {
        case .rate(let rate): return [(.start, .start), (last, Moment(sinceStart: last.sinceStart.scaled(by: rate)))]
        case .course(let course):
            var turns: [Moment]
            if case .track(let track) = course {
                turns = track.moves.reduce(into: [.start]) { turns, move in
                    let from = turns[turns.count - 1]
                    if case .straight = move.route, let inside = move.curve.turns {
                        turns += inside.map { from.advanced(by: move.length.duration.scaled(by: $0)) }
                    } else {
                        turns += Self.steps(from: from, to: from + move.length)
                    }
                    turns.append(from + move.length)
                }
            } else {
                let changes = [.start] + course.changes.moments.filter { .start < $0 && $0 < last } + [last]
                turns = zip(changes, changes.dropFirst()).flatMap { [$0] + Self.steps(from: $0, to: $1) }
            }
            turns = turns.filter { $0 < last } + [last]
            return turns.map { ($0, course.value(at: $0, inputs)) }
        }
    }

    /// Moments between two, evenly spaced.
    private static func steps(from: Moment, to: Moment) -> [Moment] {
        (1..<32).map { from.advanced(by: to.since(from) * $0 / 32) }
    }

    /// Where changes on its own time are on its holder's, up to a moment of the holder's: each time its time gets
    /// there, whichever way it runs, and where its pace changes or it starts again.
    fileprivate func held(_ own: Changes, until end: Moment, _ inputs: Inputs) -> Changes {
        func onHolder(_ since: Changes) -> Changes { since.advanced(by: start.sinceStart) }
        guard !isShift else { return onHolder(own) }
        let paced = paced(until: end, inputs)
        let (first, last) = (paced.map { $0.own }.min() ?? .start, paced.map { $0.own }.max() ?? .start)
        var goals = own
        if let loop, loop > .zero {
            // Each time round, every change again, and a jump back to its first moment.
            func round(_ moment: Moment) -> Int { Int((moment.sinceStart / loop.duration).rounded(.down)) }
            let rounds = round(first)...round(last)
            let once = own.filter { !($0 < .start) && $0 < .start + loop }.union(Changes(jumps: [.start]))
            goals = .union(rounds.map { once.advanced(by: loop.duration * $0) })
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
                        if (course.value(at: middle, inputs) < goal) == isForward {
                            low = middle
                        } else {
                            high = middle
                        }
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
            let own = timing.own(scene, inputs)
            return Volume(
                clamping: volumes.reduce(volume(scene, inputs).value) { $0 * $1.value(at: own, inputs).value })
        }
    }
}

/// The layers of a scene as Core Animation keeps its own: a tree, each layer knowing its parent. Layout adds them as it
/// comes to them; where they are is worked out by the `Space` they make, once every one is there.
struct LayerTree {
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
            layers.ancestors(of: parent).lazy.compactMap { runs[layers[$0.index].identity] }.first
        }
    }

    /// When an element's own time starts in the scene's, while it's only that.
    func start(of identity: Identity) -> Moment? { places[identity].flatMap { layers[$0.index].timing.shift } }

    private var layers: [Space.Laid] = []
    private var places: [Identity: Space.Place] = [:]
    private var names: [String: Space.Place] = [:]

    /// Where everything is, once every layer is added.
    var space: Space { Space(layers: layers, places: places, names: names, end: end) }

    /// A layer's place, made when it's first asked for.
    mutating func place(of identity: Identity) -> Space.Place {
        if let known = places[identity] { return known }
        let place = Space.Place(index: layers.count)
        places[identity] = place
        layers.append(Space.Laid(identity: identity))
        return place
    }

    /// A layer: in a parent's space, or the scene's; its slot's point at its anchor; and its placement.
    mutating func add(
        _ identity: Identity, in parent: Identity?, slot: Point, placement: Animated<Placement>,
        anchor: Space.Anchoring,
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
}
