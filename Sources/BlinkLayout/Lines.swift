/// Lines laid out: their points worked out in the space of what holds them, and their path, trim, insets and
/// arrowheads worked out once here, so every renderer draws the same line.
extension Layer {
    /// A line laid out: its points in its own space, which is the space of what holds it unless it's moved.
    public struct Line {
        /// The points layout worked out: the ones it was given, whatever its kind.
        public let points: [Course<Point>]
        public let kind: Kind
        public let color: Animated<Color>
        public let width: Animated<Distance>
        public let cap: Blink.Line.Cap
        public let insets: (start: Distance, end: Distance)
        public let trim: (from: Animated<Double>, to: Animated<Double>)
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
            (color, width, cap, insets, trim, arrows, radius) = (
                line.color, line.width, line.cap, line.insets, line.trim, line.arrows, line.radius
            )
        }

        private init(_ line: Line, points: [Course<Point>]) {
            (self.points, kind, placements) = (points, line.kind, line.placements)
            (color, width, cap, insets, trim, arrows, radius) = (
                line.color, line.width, line.cap, line.insets, line.trim, line.arrows, line.radius
            )
        }

        /// The line with its points worked out.
        func resolved(_ points: [Course<Point>]) -> Line { Line(self, points: points) }

        /// Its path and what of it shows at a moment of its own time, which is a moment of the scene's, in the space
        /// its points are in, `scale` times as big.
        public func drawing(
            at moment: Moment, scene: Moment, _ inputs: Inputs, scale: Double = 1, place: (Point) -> Point = { $0 }
        ) -> Drawing {
            func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
            let path = Path(
                points.map { place($0.value(own: moment, scene: scene, inputs)) }, kind: kind,
                radius: radius.points * scale)
            let length = path.length
            let usable = max(0, length - scale * (insets.start.points + insets.end.points))
            func clamped(_ fraction: Double) -> Double { fraction.isFinite ? min(1, max(0, fraction)) : 0 }
            var from = scale * insets.start.points + clamped(value(trim.from)) * usable
            var to = scale * insets.start.points + clamped(value(trim.to)) * usable
            if from > to { (from, to) = (to, from) }
            var (startHead, endHead): ([Point]?, [Point]?) = (nil, nil)
            if let arrows {
                let size = min(scale * value(arrows.size).points, to - from)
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
                startArrowhead: startHead, endArrowhead: endHead)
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

        public var arrowheads: [[Point]] { [startArrowhead, endArrowhead].compactMap { $0 } }
    }

    /// A path: where it starts, then segments, one after another: a line's, straight or curved, with its corners
    /// rounded by short curves, or a shape's, with moves to new subpaths. Every renderer draws these same segments.
    public struct Path: Hashable {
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

        /// Whether it's made of the same segments as another, in the same order: what SVG can blend.
        public func blends(with other: Path) -> Bool {
            segments.count == other.segments.count
                && zip(segments, other.segments).allSatisfy { pair in
                    switch pair {
                    case (.move, .move), (.line, .line), (.quadratic, .quadratic), (.cubic, .cubic), (.close, .close):
                        true
                    default: false
                    }
                }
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
            func sampled(_ point: (Double) -> Point) -> [(Point, Point)] {
                let points = (0...16).map { point(Double($0) / 16) }
                return zip(points, points.dropFirst()).map { ($0, $1) }
            }
            return segments.flatMap { segment -> [(Point, Point)] in
                let from = current
                switch segment {
                case .move(let to):
                    (current, subpathStart) = (to, to)
                    return []
                case .line(let end):
                    current = end
                    return [(from, end)]
                case .close:
                    current = subpathStart
                    return [(from, subpathStart)]
                case .quadratic(let control, let end):
                    current = end
                    return sampled { t in
                        Point(
                            x: (1 - t) * (1 - t) * from.x + 2 * (1 - t) * t * control.x + t * t * end.x,
                            y: (1 - t) * (1 - t) * from.y + 2 * (1 - t) * t * control.y + t * t * end.y)
                    }
                case .cubic(let control1, let control2, let end):
                    current = end
                    return sampled { t in
                        let u = 1 - t
                        return Point(
                            x: u * u * u * from.x + 3 * u * u * t * control1.x + 3 * u * t * t * control2.x + t * t * t
                                * end.x,
                            y: u * u * u * from.y + 3 * u * u * t * control1.y + 3 * u * t * t * control2.y + t * t * t
                                * end.y)
                    }
                }
            }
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
