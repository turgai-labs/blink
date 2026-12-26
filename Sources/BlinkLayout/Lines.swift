/// Lines laid out: their points worked out in the space of what holds them, and their path, trim, insets and
/// arrowheads worked out once here, so every renderer draws the same line.
extension Layer {
    /// A line laid out: its points in its own space, which is the space of what holds it unless it's moved.
    public struct Line {
        /// The points layout worked out: the ones it was given, whatever its kind.
        public let points: [Course<Point>]
        public let kind: Kind
        /// What it's painted with, and how.
        public let coat: Drawn.Coat
        public let insets: (start: Distance, end: Distance)
        public let arrows: (ends: Blink.Line.Ends, size: Animated<Distance>)?
        public let radius: Distance
        /// Its points as placements, until layout has worked out where every element is.
        let placements: [Placement]

        init(_ line: Blink.Line) {
            switch line.shape {
            case .points(let points): (placements, kind) = (points, .straight)
            case .bent(let start, let control, let end): (placements, kind) = ([start, control, end], .bent)
            case .elbow(let start, let end, let elbow): (placements, kind) = ([start, end], .elbow(elbow))
            }
            points = []
            (coat, insets, arrows, radius) = (line.coat, line.insets, line.arrows, line.radius)
        }

        private init(_ line: Line, points: [Course<Point>]) {
            (self.points, kind, placements) = (points, line.kind, line.placements)
            (coat, insets, arrows, radius) = (line.coat, line.insets, line.arrows, line.radius)
        }

        /// The fractions of it that show.
        public var trim: (from: Animated<Double>, to: Animated<Double>) { coat.stroke?.trim ?? (0, 1) }

        /// The line with its points worked out.
        func resolved(_ points: [Course<Point>]) -> Line { Line(self, points: points) }

        /// Where anything that makes its drawing changes in the scene, until a moment, for a layer with a timing.
        public func changes(_ timing: Timing, until end: Moment, _ inputs: Inputs) -> Changes {
            let own = [trim.from.changes, trim.to.changes, coat.stroke?.width.changes, arrows?.size.changes]
            return points.map { $0.changes(timing, until: end, inputs) }.reduce(
                timing.onScene(own.reduce(.none) { $0.union($1 ?? .none) }, until: end, inputs)
            ) { $0.union($1) }
        }

        /// Its path and what of it shows at a moment of its own time, which is a moment of the scene's, in the space
        /// its points are in.
        public func drawing(at moment: Moment, scene: Moment, _ inputs: Inputs) -> Drawing {
            drawing(through: points.map { $0.value(own: moment, scene: scene, inputs) }, at: moment, inputs)
        }
        /// The same in a picture, whose evaluation is shared by all of its layers.
        func drawing(at moment: Moment, scene: Moment, in picture: inout Evaluation) -> Drawing {
            var places: [Point] = []
            for point in points { places.append(point.value(own: moment, scene: scene, in: &picture)) }
            return drawing(through: places, at: moment, picture.inputs)
        }

        private func drawing(through points: [Point], at moment: Moment, _ inputs: Inputs) -> Drawing {
            func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
            let path = Path(points, kind: kind, radius: radius.points)
            let length = path.length
            let usable = max(0, length - insets.start.points - insets.end.points)
            func clamped(_ fraction: Double) -> Double { fraction.isFinite ? min(1, max(0, fraction)) : 0 }
            var from = insets.start.points + clamped(value(trim.from)) * usable
            var to = insets.start.points + clamped(value(trim.to)) * usable
            if from > to { (from, to) = (to, from) }
            var (startHead, endHead): ([Point]?, [Point]?) = (nil, nil)
            if let arrows {
                let size = min(value(arrows.size).points, to - from)
                if size > 0, arrows.ends != .start {
                    endHead = path.arrowhead(at: to, pointing: 1, size: size)
                    to -= size
                }
                if size > 0, arrows.ends != .end {
                    startHead = path.arrowhead(at: from, pointing: -1, size: size)
                    from += size
                }
            }
            return Drawing(
                path: path, from: length > 0 ? from / length : 0, to: length > 0 ? to / length : 0,
                startArrowhead: startHead, endArrowhead: endHead,
                area: path.bounds(width: coat.stroke.map { value($0.width).points } ?? 0))
        }
    }

    /// How a line goes through its points.
    public enum Kind: Hashable {
        /// Straight from each point to the next.
        case straight
        /// From its first point to its third, bending towards its second.
        case bent
        /// From its first point to its second along the axes, turning once.
        case elbow(Blink.Line.Elbow)
    }

    /// A line at a moment: its whole path, the fractions of it that show, and its arrowheads.
    public struct Drawing {
        public let path: Path
        public let from: Double
        public let to: Double
        /// Each arrowhead's corners, its tip then the two ends of its base; none where it has none, or none shows.
        public let startArrowhead: [Point]?
        public let endArrowhead: [Point]?
        /// The smallest rectangle around all of it as wide as it's drawn, however much of it shows: what its paint is
        /// across.
        public let area: Rect

        public var arrowheads: [[Point]] { [startArrowhead, endArrowhead].compactMap { $0 } }

        /// Its arrowheads as one path, to fill; none when none shows.
        public var heads: Path? {
            let heads = arrowheads.filter { $0.count > 2 }
            guard let first = heads.first else { return nil }
            return Path(
                start: first[0],
                segments: heads.enumerated().flatMap { index, head -> [Path.Segment] in
                    (index == 0 ? [] : [.move(to: head[0])]) + head.dropFirst().map { .line(to: $0) } + [.close]
                })
        }
    }

    /// A path: where it starts, then segments, one after another: a line's, straight or curved, with its corners
    /// rounded by short curves, or a shape's, with moves to new subpaths. Every renderer draws these same segments.
    public struct Path: Hashable, Sendable {
        public typealias Segment = Blink.Path.Segment

        public let start: Point
        public let segments: [Segment]

        public init(start: Point, segments: [Segment]) { (self.start, self.segments) = (start, segments) }

        /// A path element's segments fitted into the size it's drawn at: its view box scaled to fit, whole and in the
        /// middle.
        init(fitting path: Blink.Path) {
            let (box, size) = (path.viewBox, path.size)
            let scale =
                box.width > .zero && box.height > .zero
                ? min(size.width.points / box.width.points, size.height.points / box.height.points) : 0
            let (x, y) = (
                (size.width.points - scale * box.width.points) / 2, (size.height.points - scale * box.height.points) / 2
            )
            self = Path(start: path.start, segments: path.segments).map {
                Point(x: x + scale * $0.x, y: y + scale * $0.y)
            }
        }

        init(_ given: [Point], kind: Kind, radius: Double) {
            start = given.first ?? .zero
            let points: [Point]
            switch kind {
            case .bent where given.count == 3:
                segments = [.quadratic(control: given[1], to: given[2])]
                return
            case .elbow(let elbow) where given.count == 2:
                let (from, to) = (given[0], given[1])
                let corner =
                    switch elbow {
                    case .horizontalFirst: Point(x: to.x, y: from.y)
                    case .verticalFirst: Point(x: from.x, y: to.y)
                    }
                points = [from, corner, to]
            case .straight, .bent, .elbow: points = given
            }
            guard points.count > 2, radius > 0 else {
                segments = points.dropFirst().map { .line(to: $0) }
                return
            }
            // Each corner cut back along both its sides, by the radius or half the shorter side, and bent across.
            var segments: [Segment] = []
            for index in 1..<(points.count - 1) {
                let (before, corner, after) = (points[index - 1], points[index], points[index + 1])
                let cut = min(radius, Self.distance(before, corner) / 2, Self.distance(corner, after) / 2)
                segments.append(.line(to: Self.towards(corner, before, by: cut)))
                segments.append(.quadratic(control: corner, to: Self.towards(corner, after, by: cut)))
            }
            segments.append(.line(to: points[points.count - 1]))
            self.segments = segments
        }

        /// The same path with every point moved: the curves stay the same curves under any turn, scale or move.
        public func map(_ place: (Point) -> Point) -> Path {
            Path(
                start: place(start),
                segments: segments.map {
                    switch $0 {
                    case .move(let to): .move(to: place(to))
                    case .line(let to): .line(to: place(to))
                    case .quadratic(let control, let to): .quadratic(control: place(control), to: place(to))
                    case .cubic(let control1, let control2, let to):
                        .cubic(control1: place(control1), control2: place(control2), to: place(to))
                    case .close: .close
                    }
                })
        }

        /// The smallest rectangle around its curves, drawn as wide as given.
        func bounds(width: Double) -> Rect {
            let points = [start] + pieces.map { $0.1 }
            let (xs, ys) = (points.map { $0.x }, points.map { $0.y })
            let (left, top) = ((xs.min() ?? 0) - width / 2, (ys.min() ?? 0) - width / 2)
            return Rect(
                origin: Point(x: left, y: top),
                size: Size(
                    width: Distance(clamping: (xs.max() ?? 0) + width / 2 - left),
                    height: Distance(clamping: (ys.max() ?? 0) + width / 2 - top)))
        }

        /// Its subpaths, each starting at its own move, as paths of their own.
        public var subpaths: [Path] {
            var paths: [Path] = []
            var (start, segments) = (self.start, [Segment]())
            for segment in self.segments {
                if case .move(let to) = segment {
                    paths.append(Path(start: start, segments: segments))
                    (start, segments) = (to, [])
                } else {
                    segments.append(segment)
                }
            }
            return paths + [Path(start: start, segments: segments)]
        }

        /// How long it is, along its curves.
        public var length: Double { pieces.reduce(0) { $0 + Self.distance($1.0, $1.1) } }

        /// The path as short straight pieces, finely enough to measure and follow its curves. A move leaves a gap.
        var pieces: [(Point, Point)] {
            var (current, subpathStart) = (start, start)
            var pieces: [(Point, Point)] = []
            // As many as when every segment is a curve.
            pieces.reserveCapacity(segments.count * 16)
            func add(to end: Point) {
                pieces.append((current, end))
                current = end
            }
            for segment in segments {
                let from = current
                switch segment {
                case .move(let to): (current, subpathStart) = (to, to)
                case .line(let end): add(to: end)
                case .close: add(to: subpathStart)
                case .quadratic(let control, let end):
                    for step in 1...16 {
                        let t = Double(step) / 16
                        add(
                            to: Point(
                                x: (1 - t) * (1 - t) * from.x + 2 * (1 - t) * t * control.x + t * t * end.x,
                                y: (1 - t) * (1 - t) * from.y + 2 * (1 - t) * t * control.y + t * t * end.y))
                    }
                case .cubic(let control1, let control2, let end):
                    for step in 1...16 {
                        let t = Double(step) / 16
                        let u = 1 - t
                        add(
                            to: Point(
                                x: u * u * u * from.x + 3 * u * u * t * control1.x + 3 * u * t * t * control2.x + t * t
                                    * t * end.x,
                                y: u * u * u * from.y + 3 * u * u * t * control1.y + 3 * u * t * t * control2.y + t * t
                                    * t * end.y))
                    }
                }
            }
            return pieces
        }

        /// The part of it from one fraction of its length to another, its curves cut where they are, still curves: measured
        /// as its arrowheads are placed, so what's cut ends where they start. None when there's nothing between them.
        public func trimmed(from: Double, to: Double) -> Path? {
            let total = length
            let (first, last) = (from * total, to * total)
            guard last > first else { return nil }
            var (current, subpathStart, travelled) = (start, start, 0.0)
            var kept: (start: Point, segments: [Segment])?
            // Whether the last thing kept ends where the next segment starts.
            var isJoined = false
            for segment in segments {
                let begin = current
                if case .move(let to) = segment {
                    (current, subpathStart, isJoined) = (to, to, false)
                    continue
                }
                let steps = Path(start: begin, segments: [segment.closing(at: subpathStart)]).pieces.map {
                    Self.distance($0.0, $0.1)
                }
                let own = steps.reduce(0, +)
                current = segment.end ?? subpathStart
                defer { travelled += own }
                guard own > 0, travelled + own > first, travelled < last else { continue }
                /// How far through the segment's own curve a distance along it is.
                func fraction(_ distance: Double) -> Double {
                    guard distance > 0 else { return 0 }
                    var before = 0.0
                    for (index, step) in steps.enumerated() {
                        if step > 0, before + step >= distance {
                            return (Double(index) + (distance - before) / step) / Double(steps.count)
                        }
                        before += step
                    }
                    return 1
                }
                let (a, b) = (fraction(first - travelled), fraction(last - travelled))
                let part = segment.closing(at: subpathStart).part(from: a, to: b, startingAt: begin)
                if let so = kept {
                    kept = (so.start, so.segments + (isJoined ? [] : [.move(to: part.start)]) + [part.segment])
                } else {
                    kept = (part.start, [part.segment])
                }
                isJoined = b >= 1
            }
            return kept.map { Path(start: $0.start, segments: $0.segments) }
        }

        /// The point this far along the path, and the way it goes there, a step of one point; none before its start
        /// or past its end.
        public func place(at distance: Double) -> (point: Point, direction: Point)? {
            guard distance >= 0 else { return nil }
            var travelled = 0.0
            for (from, to) in pieces {
                let length = Self.distance(from, to)
                guard length > 0 else { continue }
                guard travelled + length >= distance else {
                    travelled += length
                    continue
                }
                let fraction = (distance - travelled) / length
                return (
                    Point(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction),
                    Point(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
                )
            }
            return nil
        }

        /// An arrowhead whose tip is this far along the path, pointing along it (1) or back along it (-1).
        func arrowhead(at distance: Double, pointing direction: Double, size: Double) -> [Point] {
            guard let (tip, way) = place(at: distance) else { return [] }
            let (dx, dy) = (direction * way.x, direction * way.y)
            let base = Point(x: tip.x - dx * size, y: tip.y - dy * size)
            let half = size * 0.5
            return [
                tip, Point(x: base.x - dy * half, y: base.y + dx * half),
                Point(x: base.x + dy * half, y: base.y - dx * half),
            ]
        }

        static func distance(_ a: Point, _ b: Point) -> Double {
            ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).squareRoot()
        }

        /// The point this far from one point towards another.
        static func towards(_ from: Point, _ to: Point, by distance: Double) -> Point {
            let length = Self.distance(from, to)
            guard length > 0 else { return from }
            return Point(
                x: from.x + (to.x - from.x) * distance / length, y: from.y + (to.y - from.y) * distance / length)
        }
    }
}

extension Blink.Path.Segment {
    /// Where it ends; none when it closes its subpath.
    fileprivate var end: Point? {
        switch self {
        case .move(let to), .line(let to), .quadratic(_, let to), .cubic(_, _, let to): to
        case .close: nil
        }
    }

    /// The same, a line back to its subpath's start where it closes it.
    fileprivate func closing(at start: Point) -> Self { if case .close = self { .line(to: start) } else { self } }

    /// The part of it between two fractions of its curve, starting from a point: the same curve, cut as de Casteljau
    /// cuts one.
    fileprivate func part(from a: Double, to b: Double, startingAt start: Point) -> (start: Point, segment: Self) {
        if a <= 0 && b >= 1 { return (start, self) }
        func mix(_ from: Point, _ to: Point, _ t: Double) -> Point {
            Point(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t)
        }
        switch self {
        case .move, .close: return (start, self)
        case .line(let end): return (mix(start, end, a), .line(to: mix(start, end, b)))
        case .quadratic(let control, let end):
            // Its point with each step along it at a fraction of its own.
            func blossom(_ s: Double, _ t: Double) -> Point {
                mix(mix(start, control, s), mix(control, end, s), t)
            }
            return (blossom(a, a), .quadratic(control: blossom(a, b), to: blossom(b, b)))
        case .cubic(let control1, let control2, let end):
            func blossom(_ r: Double, _ s: Double, _ t: Double) -> Point {
                let (p, q, w) = (mix(start, control1, r), mix(control1, control2, r), mix(control2, end, r))
                return mix(mix(p, q, s), mix(q, w, s), t)
            }
            return (
                blossom(a, a, a),
                .cubic(control1: blossom(a, a, b), control2: blossom(a, b, b), to: blossom(b, b, b))
            )
        }
    }
}
