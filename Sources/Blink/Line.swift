/// A line through points layout works out, stroked: straight, bent towards a point, or through several points, as
/// Motion Canvas' lines are. Its points are placements, so a line can run from one element to another, wherever layout
/// puts them, and follows them as they move. It takes no room in layout: its points are in the space of what holds it.
public struct Line: Element {
    /// The way a line goes from point to point.
    public enum Shape {
        /// Straight from each point to the next.
        case points([Placement])
        /// From one point to another, bent towards a third as a track's `move(through:)` bends: the third is the
        /// curve's control, which its middle lies halfway to.
        case bent(from: Placement, through: Placement, to: Placement)
        /// From one point to another along the two axes, turning once, as a diagram's elbowed connector does.
        case elbow(from: Placement, to: Placement, Elbow)
    }

    /// Which way an elbowed line goes first.
    public enum Elbow: Hashable {
        /// Across, then up or down: it turns level with its start, under or over its end.
        case horizontalFirst
        /// Up or down, then across: it turns under or over its start, level with its end.
        case verticalFirst
    }

    /// A line's ends, for arrowheads.
    public enum Ends: Hashable {
        case start, end, both
    }

    /// How a line's ends are drawn, as SwiftUI's `CGLineCap` draws them.
    public enum Cap: Hashable {
        /// Square, at the end.
        case butt
        /// Rounded, half the line's width past the end.
        case round
        /// Square, half the line's width past the end.
        case square
    }

    public let shape: Shape
    public private(set) var color: Animated<Color> = .constant(.white)
    public private(set) var width: Animated<Distance> = 2
    public private(set) var cap: Cap = .round
    /// How far short of each end it stops.
    public private(set) var insets: (start: Distance, end: Distance) = (.zero, .zero)
    /// The fractions of it that show, from 0 at its start to 1 at its end.
    public private(set) var trim: (from: Animated<Double>, to: Animated<Double>) = (0, 1)
    /// Its arrowheads, and how big they are; none when it has none.
    public private(set) var arrows: (ends: Ends, size: Animated<Distance>)?
    /// How round its corners are.
    public private(set) var radius: Distance = .zero

    /// Straight from one point to another.
    public init(from start: Placement, to end: Placement) { shape = .points([start, end]) }
    /// From one point to another, bent towards a third.
    public init(from start: Placement, through control: Placement, to end: Placement) {
        shape = .bent(from: start, through: control, to: end)
    }
    /// From one point to another along the two axes, turning once where they meet: rounded with `radius`.
    public init(from start: Placement, to end: Placement, elbow: Elbow) { shape = .elbow(from: start, to: end, elbow) }
    /// Straight through each point in turn. A line has two points at least.
    public init(points: [Placement]) {
        precondition(points.count >= 2, "a line goes through two points at least")
        shape = .points(points)
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.line(self))] }

    public func stroke(_ color: some AnimatedConvertible<Color>, width: Animated<Distance> = 2, cap: Cap = .round)
        -> Line
    {
        changed { ($0.color, $0.width, $0.cap) = (color.animated, width, cap) }
    }
    public func stroke(_ color: Color, width: Animated<Distance> = 2, cap: Cap = .round) -> Line {
        stroke(Animated.constant(color), width: width, cap: cap)
    }
    /// Stops short of its ends: a gap from what it joins.
    public func inset(start: Distance = .zero, end: Distance = .zero) -> Line { changed { $0.insets = (start, end) } }
    public func inset(_ both: Distance) -> Line { inset(start: both, end: both) }
    /// Shows only part of it, as SwiftUI's `trim` and After Effects' Trim Paths do: tracks from 0 to 1 draw it on.
    /// Fractions outside 0...1 are taken as their nearest end.
    public func trim(from start: Animated<Double> = 0, to end: Animated<Double> = 1) -> Line {
        changed { $0.trim = (start, end) }
    }
    public func trim(from start: Track<Double>, to end: Track<Double>) -> Line {
        trim(from: .track(start), to: .track(end))
    }
    public func trim(from start: Track<Double>) -> Line { trim(from: .track(start)) }
    public func trim(to end: Track<Double>) -> Line { trim(to: .track(end)) }
    /// Arrowheads at its ends, riding the ends of the part that shows.
    public func arrow(at ends: Ends = .end, size: Animated<Distance> = 24) -> Line {
        changed { $0.arrows = (ends, size) }
    }
    /// Rounded corners where its points meet.
    public func radius(_ radius: Distance) -> Line { changed { $0.radius = radius } }

    private func changed(_ change: (inout Line) -> Void) -> Line {
        var line = self
        change(&line)
        return line
    }
}
