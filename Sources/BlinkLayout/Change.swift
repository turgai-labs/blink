/// What changes in a scene, and where, from one moment to another: known from its tracks, ahead of drawing it. An output
/// keeps what it drew of what doesn't. What can't be known ahead, a function or a value given with each frame, may
/// always change, so an answer can say too much, never too little.
extension Layer {
    /// What happens to a layer from one moment to another, in the space of what holds it.
    package enum Change: Hashable {
        /// It looks the same all through.
        case none
        /// The same drawing, somewhere else: its place, its turn, its scale or how opaque it is.
        case moved
        /// Its drawing isn't the same: its colour, outline, size or words, something it holds, or whether it's there.
        case redrawn
    }

    /// What happens to it in a stretch of the scene, given the timing of what holds it.
    package func change(during stretch: ClosedRange<Moment>, on timing: Timing = .scene) -> Change {
        let own = own(timing)
        // Unseen all through, nothing it does shows.
        if isUnseen(during: stretch, on: timing, own: own) { return .none }
        if comesOrGoes(during: stretch, on: timing) || drawingChanges(during: stretch, on: own) { return .redrawn }
        guard moves(during: stretch, on: own) else { return .none }
        // A filter is on its picture as it's scaled and turned.
        return filters.isEmpty ? .moved : .redrawn
    }

    /// Whether it holds all it holds the same way all through a stretch: it's there throughout, and nothing of its own
    /// moves, turns, scales, fades or resizes it. What it holds may change meanwhile.
    package func holdsStill(during stretch: ClosedRange<Moment>, on timing: Timing = .scene) -> Bool {
        let own = own(timing)
        return filters.isEmpty && !comesOrGoes(during: stretch, on: timing) && !own.changes(size, during: stretch)
            && !moves(during: stretch, on: own)
    }

    /// All it covers in a stretch of the scene, in the space of what holds it; none when that isn't known. It can be
    /// bigger than what shows.
    package func area(during stretch: ClosedRange<Moment>, on timing: Timing = .scene) -> Rect? {
        let own = own(timing)
        guard case .shape(let shape) = content, filters.isEmpty, case .constant(let outline) = shape.outline,
            case .constant(let size) = size, let places = own.values(of: position, during: stretch),
            let anchors = own.values(of: anchor, during: stretch), let scales = own.values(of: scale, during: stretch)
        else { return nil }
        var edge = 0.0
        for coat in shape.coats {
            guard let stroke = coat.stroke else { continue }
            guard let widths = own.values(of: stroke.width, during: stretch) else { return nil }
            edge = widths.reduce(edge) { max($0, $1.points) }
        }
        let points = Path(outline.path(in: size)).points
        let reach =
            anchors.flatMap { anchor in
                points.map { point -> Double in
                    let (x, y) = (point.x - anchor.x, point.y - anchor.y)
                    return (x * x + y * y).squareRoot()
                }
            }.max() ?? 0
        let scale = scales.map { abs($0.factor) }.max() ?? 0
        return places.map {
            Rect(origin: $0, size: Size(width: .zero, height: .zero)).grown(by: (reach + edge) * scale)
        }.reduce(nil) { whole, next in whole?.joined(next) ?? next }
    }

    /// Where its top left stays through a stretch, when all it does to what it holds is hold it there, as opaque as it
    /// may be; none when it does more.
    package func corner(during stretch: ClosedRange<Moment>, on timing: Timing = .scene) -> Point? {
        let own = own(timing)
        func one<Value: Equatable>(_ values: [Value]?) -> Value? {
            values.flatMap { all in all.allSatisfy { $0 == all[0] } ? all[0] : nil }
        }
        guard filters.isEmpty, one(own.values(of: rotation, during: stretch))?.radians == 0,
            one(own.values(of: scale, during: stretch))?.factor == 1,
            let place = one(own.values(of: position, during: stretch)),
            let anchor = one(own.values(of: anchor, during: stretch))
        else { return nil }
        return Point(x: place.x - anchor.x, y: place.y - anchor.y)
    }

    /// The timing of all it is and holds, given that of what holds it.
    package func own(_ timing: Timing) -> Timing { windows.reversed().reduce(timing) { $0.inside($1) } }

    /// Whether nothing of it shows at any moment of a stretch of the scene.
    package func isUnseen(during stretch: ClosedRange<Moment>, on timing: Timing = .scene) -> Bool {
        isUnseen(during: stretch, on: timing, own: own(timing))
    }

    /// The same on its own time: it's faded out or scaled to nothing, or all it holds or is painted with is.
    private func isUnseen(during stretch: ClosedRange<Moment>, on timing: Timing, own: Timing) -> Bool {
        func areUnseen(_ layers: [Layer]) -> Bool {
            layers.allSatisfy { $0.isUnseen(during: stretch, on: own) }
        }
        func isClear(_ paint: Paint) -> Bool {
            if case .color(let color) = paint {
                own.constant(of: color, during: stretch)?.alpha == .unseen
            } else {
                false
            }
        }
        if isAway(during: stretch, on: timing) || own.constant(of: opacity, during: stretch) == .unseen
            || own.constant(of: scale, during: stretch)?.factor == 0
        {
            return true
        }
        return switch content {
        case .group(let layers): areUnseen(layers)
        case .masked(let layers, let mask): areUnseen(layers) || areUnseen(mask)
        case .shape(let shape): shape.coats.allSatisfy { isClear($0.paint) }
        case .line(let line): isClear(line.coat.paint)
        case .text(let text): own.constant(of: text.color, during: stretch)?.alpha == .unseen
        }
    }

    private func moves(during stretch: ClosedRange<Moment>, on own: Timing) -> Bool {
        own.changes(position, during: stretch) || own.changes(anchor, during: stretch)
            || own.changes(scale, during: stretch) || own.changes(rotation, during: stretch)
            || own.changes(opacity, during: stretch)
    }

    /// Whether its time hasn't come yet all through a stretch, or is over.
    private func isAway(during stretch: ClosedRange<Moment>, on timing: Timing) -> Bool {
        var timing = timing
        for window in windows.reversed() {
            guard let shift = timing.shift else { return false }
            let start = shift.advanced(by: window.start.sinceStart)
            if stretch.upperBound < start { return true }
            if case .after(let length) = window.end, !(stretch.lowerBound < start + length) { return true }
            timing = timing.inside(window)
        }
        return false
    }

    /// Whether a window it's in opens or closes in a stretch.
    private func comesOrGoes(during stretch: ClosedRange<Moment>, on timing: Timing) -> Bool {
        var timing = timing
        for window in windows.reversed() {
            guard let shift = timing.shift else { return true }
            let turns = window.showing.jumps.map { $0.advanced(by: shift.sinceStart) }
            if turns.contains(where: { stretch.lowerBound < $0 && $0 <= stretch.upperBound }) { return true }
            timing = timing.inside(window)
        }
        return false
    }

    private func drawingChanges(during stretch: ClosedRange<Moment>, on own: Timing) -> Bool {
        func changes<Value: Equatable>(_ animated: Animated<Value>) -> Bool { own.changes(animated, during: stretch) }
        func changes(_ paint: Paint) -> Bool {
            switch paint {
            case .color(let color): changes(color)
            case .gradient(let gradient): gradient.stops.contains { changes($0.color) }
            case .picture(let picture): if case .video = picture.source { true } else { false }
            }
        }
        func changes(_ coat: Drawn.Coat) -> Bool {
            changes(coat.paint)
                || coat.stroke.map { changes($0.width) || changes($0.trim.from) || changes($0.trim.to) } ?? false
        }
        func changes(_ filter: Blink.Filter) -> Bool {
            switch filter {
            case .blur(let radius): changes(radius)
            case .shadow(let color, let radius, _): changes(color) || changes(radius)
            // It shows what's behind it, which it doesn't know of.
            case .glass: true
            case .whole: false
            }
        }
        if changes(size) || filters.contains(where: changes) { return true }
        return switch content {
        case .shape(let shape): own.mayChange(shape.outline, during: stretch) || shape.coats.contains(where: changes)
        case .line(let line):
            changes(line.coat) || line.arrows.map { changes($0.size) } ?? false
                || line.points.contains { own.changes($0, during: stretch) }
        case .text(let text):
            changes(text.color) || text.reveal.map { changes($0.fraction) } ?? false
                || text.path.map { changes($0.start) } ?? false
        case .group(let layers): layers.contains { $0.change(during: stretch, on: own) != .none }
        case .masked(let layers, let mask):
            (layers + mask).contains { $0.change(during: stretch, on: own) != .none }
        }
    }
}

extension Timing {
    /// Values that all a value on this time is in a stretch of the scene is between; none when that isn't known, as
    /// while its time does more than start later.
    func values<Value: Equatable>(of animated: Animated<Value>, during stretch: ClosedRange<Moment>)
        -> [Value]?
    {
        if case .constant(let value) = animated { return [value] }
        guard let shift else { return nil }
        return animated.values(
            from: Moment(sinceStart: stretch.lowerBound.since(shift)),
            to: Moment(sinceStart: stretch.upperBound.since(shift)))
    }
    func values<Value: Equatable>(of course: Course<Value>, during stretch: ClosedRange<Moment>)
        -> [Value]?
    {
        guard case .own(let animated) = course.storage else { return nil }
        return values(of: animated, during: stretch)
    }

    /// The one value a value on this time has all through a stretch of the scene; none when it has more, or may.
    func constant<Value: Equatable>(of animated: Animated<Value>, during stretch: ClosedRange<Moment>)
        -> Value?
    {
        if case .constant(let value) = animated { return value }
        guard let shift else { return nil }
        return animated.constant(
            from: Moment(sinceStart: stretch.lowerBound.since(shift)),
            to: Moment(sinceStart: stretch.upperBound.since(shift)))
    }

    func constant<Value: Equatable>(of course: Course<Value>, during stretch: ClosedRange<Moment>) -> Value? {
        guard case .own(let animated) = course.storage else { return nil }
        return constant(of: animated, during: stretch)
    }

    /// Whether it may change, for a value that can't be compared.
    func mayChange<Value>(_ animated: Animated<Value>, during stretch: ClosedRange<Moment>) -> Bool {
        guard !animated.isConstant else { return false }
        guard let shift else { return true }
        return animated.mayChange(
            from: Moment(sinceStart: stretch.lowerBound.since(shift)),
            to: Moment(sinceStart: stretch.upperBound.since(shift)))
    }

    func changes<Value: Equatable>(_ animated: Animated<Value>, during stretch: ClosedRange<Moment>)
        -> Bool
    {
        constant(of: animated, during: stretch) == nil
    }
    func changes<Value: Equatable>(_ course: Course<Value>, during stretch: ClosedRange<Moment>) -> Bool {
        guard case .own(let animated) = course.storage else { return true }
        return constant(of: animated, during: stretch) == nil
    }
}

extension Layer.Path {
    /// Its points and those that bend it: it never goes outside of them.
    package var points: [Point] {
        [start]
            + segments.flatMap { segment -> [Point] in
                switch segment {
                case .move(let to), .line(let to): [to]
                case .quadratic(let control, let to): [control, to]
                case .cubic(let control1, let control2, let to): [control1, control2, to]
                case .close: []
                }
            }
    }
}
