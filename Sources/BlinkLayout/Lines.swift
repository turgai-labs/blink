/// Lines laid out: their points worked out in the space of what holds them, and their path, trim, insets and
/// arrowheads worked out once here, so every renderer draws the same line.
extension Layer {
    /// A line laid out: its points in its own space, which is the space of what holds it unless it's moved.
    public struct Line {
        public let points: [Animated<Point>]
        /// Whether its three points are a start, a control the line bends towards, and an end.
        public let isBent: Bool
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
            case .points(let points): (placements, isBent) = (points, false)
            case .bent(let start, let control, let end): (placements, isBent) = ([start, control, end], true)
            }
            points = []
            (color, width, cap, insets, trim, arrows, radius) = (
                line.color, line.width, line.cap, line.insets, line.trim, line.arrows, line.radius
            )
        }

        private init(_ line: Line, points: [Animated<Point>]) {
            (self.points, isBent, placements) = (points, line.isBent, line.placements)
            (color, width, cap, insets, trim, arrows, radius) = (
                line.color, line.width, line.cap, line.insets, line.trim, line.arrows, line.radius
            )
        }

        /// The line with its points worked out.
        func resolved(_ points: [Animated<Point>]) -> Line { Line(self, points: points) }

        /// Its path and what of it shows at a moment, in the space its points are in, `scale` times as big.
        public func drawing(
            at moment: Moment, _ inputs: Inputs, scale: Double = 1, place: (Point) -> Point = { $0 }
        ) -> Drawing {
            func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
            let path = Path(points.map { place(value($0)) }, isBent: isBent, radius: radius.points * scale)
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

    /// A line's path: where it starts, then segments, straight or curved, one after another. A rounded corner is a
    /// short curve towards the corner. Every renderer draws these same segments.
    public struct Path {
        public enum Segment {
            case line(to: Point)
            /// A quadratic curve, bending towards its control.
            case curve(control: Point, to: Point)
        }

        public let start: Point
        public let segments: [Segment]

        init(_ points: [Point], isBent: Bool, radius: Double) {
            start = points.first ?? .zero
            if isBent, points.count == 3 {
                segments = [.curve(control: points[1], to: points[2])]
                return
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
                segments.append(.curve(control: corner, to: Self.towards(corner, after, by: cut)))
            }
            segments.append(.line(to: points[points.count - 1]))
            self.segments = segments
        }

        /// How long it is, along its curves.
        public var length: Double { pieces.reduce(0) { $0 + Self.distance($1.0, $1.1) } }

        /// The path as short straight pieces, finely enough to measure and follow its curves.
        var pieces: [(Point, Point)] {
            var current = start
            return segments.flatMap { segment -> [(Point, Point)] in
                switch segment {
                case .line(let end):
                    defer { current = end }
                    return [(current, end)]
                case .curve(let control, let end):
                    let from = current
                    defer { current = end }
                    let points = (0...16).map { step -> Point in
                        let t = Double(step) / 16
                        return Point(
                            x: (1 - t) * (1 - t) * from.x + 2 * (1 - t) * t * control.x + t * t * end.x,
                            y: (1 - t) * (1 - t) * from.y + 2 * (1 - t) * t * control.y + t * t * end.y)
                    }
                    return zip(points, points.dropFirst()).map { ($0, $1) }
                }
            }
        }

        /// An arrowhead whose tip is this far along the path, pointing along it (1) or back along it (-1).
        func arrowhead(at distance: Double, pointing direction: Double, size: Double) -> [Point] {
            var travelled = 0.0
            for (from, to) in pieces {
                let length = Self.distance(from, to)
                guard travelled + length >= distance || length == 0 else {
                    travelled += length
                    continue
                }
                guard length > 0 else { continue }
                let fraction = (distance - travelled) / length
                let tip = Point(x: from.x + (to.x - from.x) * fraction, y: from.y + (to.y - from.y) * fraction)
                let (dx, dy) = (direction * (to.x - from.x) / length, direction * (to.y - from.y) / length)
                let base = Point(x: tip.x - dx * size, y: tip.y - dy * size)
                let half = size * 0.5
                return [
                    tip, Point(x: base.x - dy * half, y: base.y + dx * half),
                    Point(x: base.x + dy * half, y: base.y - dx * half),
                ]
            }
            return []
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
