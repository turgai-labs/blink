/// What its elements are seen through, as Motion Canvas' `Camera` holds the nodes it films: how close it is, and the
/// point it's on, which comes to its middle. It fills the room it's offered, the scene's at the top, and holds its
/// elements in the middle, as a layered stack does. The point is a placement, so the camera can be on an element, or
/// one letter of a text, and glide from one to another as placements blend; at a zoom of 1 on its middle, it shows
/// its elements as they're laid out. Gliding as it zooms, along the same curve, what it leaves and what it comes to
/// each cross the picture straight.
///
/// The point is a placement of the camera's own: `.inLayout` is its middle, where what it holds is, and a plain point is
/// measured from its top left, which is its middle too while nothing gives it room. To be on a point of what it
/// holds, say how far from the middle that is, with `offset:`.
public struct Camera: Element {
    let zoom: Animated<Scale>
    let point: Animated<Placement>
    let nodes: [Node]

    public init(
        zoom: some AnimatedConvertible<Scale>, on point: some AnimatedConvertible<Placement>,
        @ElementBuilder _ elements: () -> Elements
    ) {
        (self.zoom, self.point, nodes) = (zoom.animated, point.animated, elements().nodes)
    }

    /// On a point so far from its middle, where what it holds is laid out: across and down, in what it holds' own
    /// points. A track of points stays a track.
    public init(
        zoom: some AnimatedConvertible<Scale>, offset: some AnimatedConvertible<Point>,
        @ElementBuilder _ elements: () -> Elements
    ) {
        self.init(
            zoom: zoom, on: offset.animated.mapLinearly { .inLayout + .offset(x: $0.x, y: $0.y) }, elements)
    }

    /// On a point that holds still.
    public init(
        zoom: some AnimatedConvertible<Scale>, on point: Placement, @ElementBuilder _ elements: () -> Elements
    ) {
        self.init(zoom: zoom, on: Animated.constant(point), elements)
    }

    public var body: Elements { Elements(_nodes) }
    /// A camera is its layer turned into a view: anchored on the point it's on, in the middle of its frame, and
    /// scaled by its zoom, so a scale given after it wraps it.
    public var _nodes: [Node] {
        [Node(.camera(on: seen, nodes)).modified(.scale) { $0.scale = zoom }]
    }

    /// The point it's on, by how far it's gone in the picture. A zoom magnifies what's left of the way, so a move as far
    /// along among the elements would swing what it comes to away from the middle before it's there: each end counts as
    /// much as it's magnified, as points in perspective blend.
    private var seen: Animated<Placement> {
        guard case .track(let track) = point, !zoom.isConstant else { return point }
        return .derived(
            Derived(
                changes: point.changes.union(zoom.changes),
                read: { [zoom] moment, inputs in
                    track.value(at: moment) { progress, begins, ends in
                        // Past either end, as a spring goes, it's as far as it says.
                        guard progress > 0, progress < 1 else { return progress }
                        let from = (1 - progress) * zoom.value(at: begins, inputs).factor
                        let to = progress * zoom.value(at: ends, inputs).factor
                        return from + to > 0 ? to / (from + to) : progress
                    }
                }))
    }
}
