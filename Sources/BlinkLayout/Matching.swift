import Blink

/// How an element matched with others moves between their frames and its own, on its own time: from another's as it
/// comes in, to another's as it goes out.
struct MatchedMove {
    /// A frame in the scene: three of its corners, so a turned one is known too, and how big it is in its own space and
    /// how much that's scaled.
    struct Frame {
        let origin: Point
        let across: Point
        let down: Point
        let size: Size
        let scale: Double
        /// What it's the shape of, and its colour; none for what has none.
        let outline: Outline?
        let color: Color?

        func point(at anchor: Anchor) -> Point {
            Point(
                x: origin.x + anchor.x * (across.x - origin.x) + anchor.y * (down.x - origin.x),
                y: origin.y + anchor.x * (across.y - origin.y) + anchor.y * (down.y - origin.y))
        }
    }

    /// One change of frame: the other's, the element's own once it's settled, and when, how long and along which curve.
    struct Change {
        let other: Frame
        let own: Frame
        let start: Moment
        let length: Length
        let curve: Curve

        /// The other's size in the element's own space.
        var size: Size {
            guard own.scale > 0 else { return own.size }
            return Size(
                width: Distance(clamping: other.size.width.points * other.scale / own.scale),
                height: Distance(clamping: other.size.height.points * other.scale / own.scale))
        }

        /// The other's outline as the element's own space has it: as scaled in the scene as the other's is.
        var outline: Outline? { own.scale > 0 ? other.outline?.scaled(by: other.scale / own.scale) : other.outline }

        /// How much bigger the element is when it fits the other's frame, keeping its proportions.
        var fit: Scale {
            let (width, height) = (own.size.width.points, own.size.height.points)
            guard width > 0, height > 0 else { return .none }
            return Scale(clamping: min(size.width.points / width, size.height.points / height))
        }

        /// None of the change until it starts, all of it once it ends.
        var progress: Animated<Double> {
            .track(Track(0).hold(for: Length(clamping: start.sinceStart)).move(to: 1, over: length, curve))
        }
    }

    let properties: MatchedGeometryProperties
    let insertion: Change?
    let removal: Change?

    func placement(_ own: Animated<Placement>, at anchor: Anchor) -> Animated<Placement> {
        guard properties.contains(.position) else { return own }
        return course(own) {
            let point = $0.other.point(at: anchor)
            return .scene(x: point.x, y: point.y)
        }
    }

    /// How big what fills the frame is, inside its padding.
    func size(_ own: Animated<Size>, inside padding: Insets) -> Animated<Size> {
        guard properties.contains(.size) else { return own }
        return course(own) { $0.size.inset(padding) }
    }

    func scale(_ own: Animated<Scale>) -> Animated<Scale> {
        guard properties.contains(.size) else { return own }
        return course(own) { own.value(at: $0.start, .none) * $0.fit }
    }

    /// What the element is, its outline and its colour on the way between the others' and its own.
    func content(_ own: Layer.Content, in size: Size) -> Layer.Content {
        let content = properties.contains(.shape) ? shaped(own, in: size) : own
        return properties.contains(.color) ? colored(content) : content
    }

    private func shaped(_ own: Layer.Content, in size: Size) -> Layer.Content {
        guard insertion?.outline != nil || removal?.outline != nil else { return own }
        switch own {
        case .shape(let shape):
            return .shape(Layer.Shape(outline: course(shape.outline) { $0.outline }, paint: shape.paint))
        case .box(let box):
            if let paint = box.paint.path {
                return .shape(Layer.Shape(outline: course(box.outline) { $0.outline }, paint: paint))
            }
            // Only a box is filled with a gradient, so what's matched of an outline is its corners.
            let radius = box.radius.mapLinearly { corner(of: .rect(cornerRadius: $0), in: size) ?? $0 }
            return .box(
                Layer.Box(
                    radius: course(radius) { change in change.outline.flatMap { corner(of: $0, in: change.size) } },
                    paint: box.paint))
        default: return own
        }
    }
    private func corner(of outline: Outline, in size: Size) -> Distance? {
        if case .rect(_, _, let radius) = outline.geometry(in: size) { radius } else { nil }
    }

    private func colored(_ own: Layer.Content) -> Layer.Content {
        guard let color = own.color.map({ course($0) { $0.other.color } }) else { return own }
        switch own {
        case .shape(let shape): return .shape(Layer.Shape(outline: shape.outline, paint: shape.paint.colored(color)))
        case .box(let box):
            switch box.paint {
            case .fill: return .box(Layer.Box(radius: box.radius, paint: .fill(color)))
            case .stroke(_, let width): return .box(Layer.Box(radius: box.radius, paint: .stroke(color, width: width)))
            case .gradient: return own
            }
        case .text(let text):
            return .text(
                Layer.Text(
                    string: text.string, font: text.font, color: color, lines: text.lines, reveal: text.reveal,
                    path: text.path))
        default: return own
        }
    }

    /// A value from the other's as the element comes in, its own, then the other's as it goes out. While its own holds
    /// still, one track, which every output can write as it is. Where the other has none, its own.
    private func course<Value: Interpolatable>(_ own: Animated<Value>, _ other: (Change) -> Value?) -> Animated<Value> {
        let (first, last) = (insertion.flatMap(other), removal.flatMap(other))
        guard first != nil || last != nil else { return own }
        guard case .constant(let settled) = own else {
            var course = own
            if let insertion, let first { course = .constant(first).blending(to: course, by: insertion.progress) }
            if let removal, let last { course = course.blending(to: .constant(last), by: removal.progress) }
            return course
        }
        var track = Track(first ?? settled)
        if let insertion, first != nil {
            track = track.hold(for: Length(clamping: insertion.start.sinceStart))
                .move(to: settled, over: insertion.length, insertion.curve)
        }
        if let removal, let last {
            track = track.hold(for: Length(clamping: removal.start.sinceStart) - track.length)
                .move(to: last, over: removal.length, removal.curve)
        }
        return .track(track)
    }
}

extension LayerTree {
    /// How each matched element moves. One coming in with an animated run comes from the one of its id that was showing
    /// as the run started; one whose animated run is cut goes to the one of its id coming in then. Each is read as it
    /// is without matching: the one left as the change starts, the one arrived at once it's settled.
    mutating func matchedMoves() -> [Identity: MatchedMove] {
        let elements = matches.map { (identity: $0.identity, matched: $0.matched, run: run(holding: $0.identity)) }
        return elements.reduce(into: [Identity: MatchedMove]()) { moves, element in
            guard let run = element.run, let change = run.change, let shift = start(of: element.identity) else {
                return
            }
            let others = elements.filter {
                $0.matched.key == element.matched.key && $0.identity != element.identity
            }
            // Of those showing until now, the one that came last.
            let before = others.filter {
                ($0.run?.start ?? .start) < run.start && !($0.run?.cut.map { $0 < run.start } ?? false)
            }
            .reduce(nil as (identity: Identity, start: Moment)?) { last, other in
                let start = other.run?.start ?? .start
                return last.map { start < $0.start } ?? false ? last : (other.identity, start)
            }
            var (insertion, removal): (MatchedMove.Change?, MatchedMove.Change?) = (nil, nil)
            if let before, let start = Length(run.start.since(shift)) {
                insertion = MatchedMove.Change(
                    other: frame(of: before.identity, at: run.start),
                    own: frame(of: element.identity, at: run.start + change.insertion),
                    start: .start + start, length: change.insertion, curve: change.curve)
            }
            if let cut = run.cut, let after = others.last(where: { $0.run?.start == cut }),
                let start = Length(cut.since(shift))
            {
                removal = MatchedMove.Change(
                    other: frame(of: after.identity, at: cut + (after.run?.change?.insertion ?? .zero)),
                    own: frame(of: element.identity, at: cut),
                    start: .start + start, length: change.length, curve: change.curve)
            }
            guard insertion != nil || removal != nil else { return }
            moves[element.identity] = MatchedMove(
                properties: element.matched.properties, insertion: insertion, removal: removal)
        }
    }
}

extension Layer.Box {
    var outline: Animated<Outline> { radius.mapLinearly { .rect(cornerRadius: $0) } }
}

extension Layer.Content {
    /// The outline of what fills its frame; none of anything else.
    var outline: Animated<Outline>? {
        switch self {
        case .box(let box): box.outline
        case .shape(let shape): shape.outline
        default: nil
        }
    }
    /// The one colour it's painted in; none when it has none, or a gradient.
    var color: Animated<Color>? {
        switch self {
        case .box(let box): box.paint.path?.color
        case .shape(let shape): shape.paint.color
        case .text(let text): text.color
        default: nil
        }
    }
}
