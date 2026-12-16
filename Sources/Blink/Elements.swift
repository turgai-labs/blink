/// Anything in a scene, as an element is in a shot: a text, a box, a row, a run, or a part you make of elements. A part
/// is a struct whose `body` says what it's made of, as a SwiftUI view's does; its inputs are its stored properties.
/// Laid out, an element becomes a layer: what renderers read.
public protocol Element: Sendable {
    associatedtype Body: Element
    @ElementBuilder var body: Body { get }
    /// The element as data, which layout reads: a part you make is one node holding its body's; Blink's own elements
    /// are one node each. Written by Blink, not by parts.
    var _nodes: [Node] { get }
}

extension Element {
    public var _nodes: [Node] { [Node(.part(String(describing: Self.self), body._nodes))] }
}

/// Elements one after another, back to front: what a body or a container holds.
public struct Elements: Element {
    let nodes: [Node]

    init(_ nodes: [Node]) { self.nodes = nodes }
    public var body: Elements { self }
    public var _nodes: [Node] { nodes }
}

@resultBuilder
public enum ElementBuilder {
    public static func buildExpression(_ element: some Element) -> [Node] { element._nodes }
    public static func buildBlock(_ parts: [Node]...) -> [Node] { parts.flatMap { $0 } }
    public static func buildOptional(_ nodes: [Node]?) -> [Node] { nodes ?? [] }
    public static func buildEither(first nodes: [Node]) -> [Node] { nodes }
    public static func buildEither(second nodes: [Node]) -> [Node] { nodes }
    public static func buildArray(_ parts: [[Node]]) -> [Node] { parts.flatMap { $0 } }
    public static func buildFinalResult(_ nodes: [Node]) -> Elements { Elements(nodes) }
}

/// An element as data: what it is, and where, how big and how opaque it is, with what's around and behind it. What
/// layout reads, and turns into nodes.
public struct Node: Element {
    /// What a node holds.
    public enum Content: Sendable {
        case box(Box)
        case text(Text)
        /// Elements in a space of their own, moving together.
        case group([Node])
        /// Elements side by side.
        case row(Row.Arrangement, [Node])
        /// Elements showing for a stretch of time, on their own time.
        case run(Run.Window, [Node])
        /// A part made of elements, under its type's name.
        case part(String, [Node])
        /// Nodes in a frame of a size of its own, either side left to them, placed in it by an alignment.
        case frame(width: Distance?, height: Distance?, alignment: Anchor, [Node])
    }

    public let content: Content
    /// A name for the element, where structure can't tell it apart or something has to point at it: the exception.
    public internal(set) var name: String?
    public internal(set) var placement: Animated<Placement> = .constant(.inLayout)
    public internal(set) var anchor: Anchor = .center
    public internal(set) var scale: Animated<Scale> = 1
    public internal(set) var opacity: Animated<Opacity> = 1
    public internal(set) var padding: Insets = .zero
    /// What's drawn behind it, filling its frame; none when nothing is.
    public internal(set) var background: Box?
    /// The modifiers given so far, to know when another one has to wrap the node first.
    var given: Set<Modifier> = []

    /// What a modifier gives a node, innermost first: padding goes round what it is, a background behind that, and
    /// where it is, its scale and its opacity apply to all of it.
    enum Modifier: Int, Comparable {
        case padding, background, placement, scale, opacity

        static func < (a: Modifier, b: Modifier) -> Bool { a.rawValue < b.rawValue }
    }

    init(_ content: Content) { self.content = content }

    public var body: Elements { Elements([self]) }
    public var _nodes: [Node] { [self] }

    /// The kind of element, which with its place among its siblings identifies it.
    var kind: String {
        switch content {
        case .box: "box"
        case .text: "text"
        case .group: "group"
        case .row: "row"
        case .run: "run"
        case .part(let type, _): type
        case .frame: "frame"
        }
    }

    /// How the node is known among its siblings: its name if it has one, else its kind and place.
    public func step(at place: Int) -> Identity.Step {
        name.map(Identity.Step.named) ?? .placed(kind: kind, place: place)
    }

    func changed(_ change: (inout Node) -> Void) -> Node {
        var node = self
        change(&node)
        return node
    }

    /// The node given a modifier. As in SwiftUI, a modifier applies to everything before it: one that goes further in
    /// than a modifier already given, or the same one again, wraps the node in a group first, so a background added
    /// after an opacity isn't faded by it, and padding twice pads twice.
    func modified(_ modifier: Modifier, _ change: (inout Node) -> Void) -> Node {
        let wraps = given.contains { $0 >= modifier }
        var node = wraps ? Node(.group([self])) : self
        change(&node)
        node.given.insert(modifier)
        return node
    }
}

/// What every element can be given, after what's its own.
extension Element {
    /// The element as one node, to give it something: several are grouped first.
    var unit: Node {
        let nodes = _nodes
        return nodes.count == 1 ? nodes[0] : Node(.group(nodes))
    }

    /// Where the element is: by default, the place layout gives it.
    public func at(_ placement: some AnimatedConvertible<Placement>, anchor: Anchor = .center) -> some Element {
        unit.modified(.placement) { ($0.placement, $0.anchor) = (placement.animated, anchor) }
    }
    public func at(_ placement: Placement, anchor: Anchor = .center) -> some Element {
        at(Animated.constant(placement), anchor: anchor)
    }
    /// At a point, or moving from point to point: a point is a placement, so a track of points stays a track.
    public func at(_ point: some AnimatedConvertible<Point>, anchor: Anchor = .center) -> some Element {
        at(point.animated.map(Placement.init), anchor: anchor)
    }
    public func at(_ point: Point, anchor: Anchor = .center) -> some Element { at(Placement(point), anchor: anchor) }
    public func scale(_ scale: Animated<Scale>) -> some Element { unit.modified(.scale) { $0.scale = scale } }
    public func scale(_ scale: some AnimatedConvertible<Scale>) -> some Element { self.scale(scale.animated) }
    public func opacity(_ opacity: Animated<Opacity>) -> some Element {
        unit.modified(.opacity) { $0.opacity = opacity }
    }
    public func opacity(_ opacity: some AnimatedConvertible<Opacity>) -> some Element { self.opacity(opacity.animated) }
    /// Room around the element, inside its frame.
    public func padding(_ insets: Insets) -> some Element { unit.modified(.padding) { $0.padding = insets } }
    public func padding(_ all: Distance) -> some Element { padding(Insets(all)) }
    /// A frame of its own size, either side left to what it holds, as SwiftUI's frame: what it holds sits in it by the
    /// alignment, a box in it fills it, and nothing is clipped.
    public func frame(width: Distance? = nil, height: Distance? = nil, alignment: Anchor = .center) -> some Element {
        Node(.frame(width: width, height: height, alignment: alignment, _nodes))
    }
    /// A box drawn behind the element, filling its frame unless its size says otherwise.
    public func background(_ box: Box) -> some Element { unit.modified(.background) { $0.background = box } }
    /// Names the element: only where structure can't tell it apart, or something has to point at it.
    public func named(_ name: String) -> some Element { unit.changed { $0.name = name } }
}

/// A rounded rectangle; a circle is one whose radius is half its side.
public struct Box: Element {
    public private(set) var size: Animated<Extent> = .constant(.natural)
    public private(set) var radius: Animated<Distance> = 0
    public private(set) var paint: Paint = .fill(.constant(.white))
    /// Its glow; none when it has none.
    public private(set) var glow: Glow?

    /// A soft light around a box: its shape blurred, in a colour, behind it.
    public struct Glow: Sendable {
        public let color: Animated<Color>
        public let radius: Distance
        public let opacity: Animated<Opacity>
    }

    /// How a box is painted: filled, or outlined.
    public enum Paint: Sendable {
        case fill(Animated<Color>)
        case stroke(Animated<Color>, width: Animated<Distance>)
    }

    /// A box filling the frame it's given: as a background, the frame of what it's behind.
    public init() {}
    public init(size: Size) { self.size = .constant(Extent(size)) }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.box(self))] }

    public func size(_ size: some AnimatedConvertible<Extent>) -> Box { changed { $0.size = size.animated } }
    public func size(_ size: Size) -> Box { self.size(Extent(size)) }
    /// A size of its own, whatever room it's given.
    public func size(_ size: some AnimatedConvertible<Size>) -> Box { self.size(size.animated.map(Extent.init)) }
    /// The corners' radius; drawn never past half the shorter side.
    public func radius(_ radius: Animated<Distance>) -> Box { changed { $0.radius = radius } }
    public func radius(_ radius: some AnimatedConvertible<Distance>) -> Box { self.radius(radius.animated) }
    public func fill(_ color: some AnimatedConvertible<Color>) -> Box { changed { $0.paint = .fill(color.animated) } }
    public func fill(_ color: Color) -> Box { fill(Animated.constant(color)) }
    public func stroke(_ color: some AnimatedConvertible<Color>, width: Animated<Distance>) -> Box {
        changed { $0.paint = .stroke(color.animated, width: width) }
    }
    public func glow(_ color: some AnimatedConvertible<Color>, radius: Distance, opacity: Animated<Opacity> = 1) -> Box
    {
        changed { $0.glow = Glow(color: color.animated, radius: radius, opacity: opacity) }
    }
    public func glow(_ color: Color, radius: Distance, opacity: Animated<Opacity> = 1) -> Box {
        glow(Animated.constant(color), radius: radius, opacity: opacity)
    }
    public func stroke(_ color: Color, width: Animated<Distance>) -> Box {
        stroke(Animated.constant(color), width: width)
    }

    private func changed(_ change: (inout Box) -> Void) -> Box {
        var box = self
        change(&box)
        return box
    }
}

/// A line of text. Its frame is as big as a renderer's text engine lays the line out, plus any padding.
public struct Text: Element {
    public let string: String
    public let font: Font
    public private(set) var color: Animated<Color> = .constant(.white)

    public init(_ string: String, font: Font) { (self.string, self.font) = (string, font) }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.text(self))] }

    public func color(_ color: some AnimatedConvertible<Color>) -> Text {
        var text = self
        text.color = color.animated
        return text
    }
    public func color(_ color: Color) -> Text { self.color(Animated.constant(color)) }
}

/// Elements in a space of their own, moving, scaling and fading together. Their frame is what they cover.
public struct Group: Element {
    let nodes: [Node]

    public init(@ElementBuilder _ elements: () -> Elements) { nodes = elements().nodes }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.group(nodes))] }
}

/// Elements side by side, in order, a gap apart, lined up across. Each gets its place from the row.
public struct Row: Element {
    /// How a row places its elements.
    public struct Arrangement: Sendable, Hashable {
        public let gap: Distance
        public let alignment: Alignment
    }
    /// Where elements of different heights line up.
    public enum Alignment: Sendable, Hashable { case top, center, bottom }

    let arrangement: Arrangement
    let nodes: [Node]

    public init(gap: Distance = 0, alignment: Alignment = .center, @ElementBuilder _ elements: () -> Elements) {
        (arrangement, self.nodes) = (Arrangement(gap: gap, alignment: alignment), elements().nodes)
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.row(arrangement, nodes))] }
}

/// A stretch of a scene with its own time: its elements show from its start until its end, and the moments inside it are
/// measured from its start. ASAS (1982) called this an animate block, and a "run" what plays from a start to a set stop.
public struct Run: Element {
    /// When a run shows.
    public struct Window: Sendable, Hashable {
        public let start: Moment
        public let end: End

        /// The run's own moment at a moment of what holds it; none when it isn't showing then.
        public func moment(at holderMoment: Moment) -> Moment? {
            guard let since = holderMoment.since(start) else { return nil }
            switch end {
            case .withHolder: return since.fromStart
            case .after(let length): return since < length ? since.fromStart : nil
            }
        }
    }
    /// When a run stops showing.
    public enum End: Sendable, Hashable {
        /// It shows until what holds it ends.
        case withHolder
        /// It's cut this long after it starts.
        case after(Length)
    }

    let window: Window
    let nodes: [Node]

    public init(from start: Moment, end: End = .withHolder, @ElementBuilder _ elements: () -> Elements) {
        (window, self.nodes) = (Window(start: start, end: end), elements().nodes)
    }
    /// A run from one cue until another. The cut can't come before the start.
    public init(from start: Cue, until cut: Cue, @ElementBuilder _ elements: () -> Elements) {
        guard let length = cut.moment.since(start.moment) else { preconditionFailure("\(cut) comes before \(start)") }
        self.init(from: start.moment, end: .after(length), elements)
    }
    public init(from start: Cue, @ElementBuilder _ elements: () -> Elements) { self.init(from: start.moment, elements) }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.run(window, nodes))] }
}
