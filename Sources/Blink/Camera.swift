/// What its elements are seen through, as Motion Canvas' `Camera` holds the nodes it films: how close it is, and the
/// point it's on, which comes to its middle. It fills the room it's offered, the scene's at the top, and holds its
/// elements in the middle, as a layered stack does. The point is a placement, so the camera can be on an element, or
/// one letter of a text, and glide from one to another as placements blend; at a zoom of 1 on its middle, it shows
/// its elements as they're laid out.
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
        [Node(.camera(on: point, nodes)).modified(.scale) { $0.scale = zoom }]
    }
}
