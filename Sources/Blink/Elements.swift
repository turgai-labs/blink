/// Anything in a scene, as an element is in a shot: a text, a box, a stack, a run, or a part you make of elements. A part
/// is a struct whose `body` says what it's made of, as a SwiftUI view's does; its inputs are its stored properties.
/// A part holds its body, in a space of its own: a place given inside its body is a place in the part, and not in what
/// holds the part. So a part is placed from outside, `Chip().at(point)`, as it's scaled and faded from there.
/// Laid out, an element becomes a layer: what renderers read.
public protocol Element: Movable {
    associatedtype Moved: Element = Elements
    associatedtype Body: Element
    @ElementBuilder var body: Body { get }
    /// The element as data, which layout reads: a part you make is one node holding its body's; Blink's own elements
    /// are one node each. Written by Blink, not by parts.
    var _nodes: [Node] { get }
}

extension Element {
    public var _nodes: [Node] { [Node(.part(ObjectIdentifier(Self.self), body._nodes))] }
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
    public indirect enum Content {
        case line(Line)
        /// A shape, painted, and how big it is: what a `Shape` is drawn as.
        case shape(Drawn)
        /// A sound: nothing to draw, and no room taken.
        case audio(Audio)
        /// Elements seen through a camera on a point.
        case camera(on: Animated<Placement>, [Node])
        /// Elements in a space of their own, moving together.
        case group([Node])
        /// Elements one after another, one under another or side by side.
        case stack(Stack.Direction, spacing: Distance, [Node])
        /// Elements showing for a stretch of time, on their own time.
        case run(Run.Window, [Node])
        /// A part made of elements, under its type's name.
        case part(ObjectIdentifier, [Node])
        /// Nodes in a frame of a size of its own, either side left to them, placed in it by an alignment.
        case frame(width: Distance?, height: Distance?, alignment: Anchor, [Node])
    }

    public private(set) var content: Content
    /// A name for the element, where structure can't tell it apart or something has to point at it: the exception.
    public internal(set) var name: String?
    public internal(set) var placement: Animated<Placement> = .constant(.inLayout)
    public internal(set) var anchor: Anchor = .center
    public internal(set) var scale: Animated<Scale> = 1
    public internal(set) var rotation: Animated<Angle> = .constant(.zero)
    public internal(set) var opacity: Animated<Opacity> = 1
    public internal(set) var padding: Insets = .zero
    /// What's drawn behind it, filling its frame; none when nothing is.
    public internal(set) var background: Drawn?
    /// What's done to its background's picture; none when nothing is.
    public internal(set) var backgroundFilters: [Filter] = []
    /// What it shows through, laid out in its frame: it shows where they're opaque. None when it all shows.
    public internal(set) var mask: [Node]?
    /// How its own time is read from the time of what holds it, each one read through the next: the first is
    /// nearest it. None when its time is its holder's.
    public internal(set) var windows: [Run.Window] = []
    /// How loud the sound in it is, each over its own time; as loud as all together. None when it's as recorded.
    public internal(set) var volumes: [Animated<Volume>] = []
    /// The video whose sound plays while it's drawn; none for what has none.
    public internal(set) var sound: VideoAsset?
    /// Whether the sound in it isn't played.
    public internal(set) var isMuted = false
    /// What's done to its picture once it's drawn, in order; none when nothing is.
    public internal(set) var filters: [Filter] = []
    /// The font for the text in it that has none of its own; none when it takes the one around it.
    public internal(set) var font: Font?
    /// The weight for that font; none when it keeps the font's own.
    public internal(set) var fontWeight: Font.Weight?
    /// How it comes in as the run it's in starts and goes out as it's cut, when the run animates them; none when it's
    /// just there. A modifier wrapping it carries it out, as SwiftUI's carry a view's transition.
    public internal(set) var transition: Transition?
    /// What it's matched with elsewhere, taking its frame as it comes in or goes out; none when it isn't.
    public internal(set) var matched: MatchedGeometry?
    /// How what's in it comes and goes, when it's a run that animates it.
    public internal(set) var change: Run.Change?
    /// How what holds a run lines up what's in it: a run is a time and not a space, so what it holds is placed as it
    /// would be with no run around it. None for what isn't a run, or is held in the middle.
    package var alignment: Anchor?
    /// The modifiers given so far, to know when another one has to wrap the node first.
    var given: Set<Modifier> = []

    /// What a modifier gives a node, innermost first: padding goes round what it is, a background behind that, a mask
    /// over both, where it is, its scale, turn and opacity apply to all of it, filters are on the picture all of that
    /// makes, and a time of its own is the time all of it is on.
    enum Modifier: Int, Comparable {
        case padding, background, mask, placement, scale, rotation, opacity, filters, timing

        static func < (a: Modifier, b: Modifier) -> Bool { a.rawValue < b.rawValue }
    }

    init(_ content: Content) { self.content = content }

    public var body: Elements { Elements([self]) }
    public var _nodes: [Node] { [self] }

    /// The kind of element, which with its place among its siblings identifies it.
    var kind: String {
        switch content {
        case .line: "line"
        case .shape: "shape"
        case .audio: "audio"
        case .camera: "camera"
        case .group: "group"
        case .stack: "stack"
        case .run: "run"
        case .part: "part"
        case .frame: "frame"
        }
    }

    /// How the node is known among its siblings: its name if it has one, else its kind and place.
    public func step(at place: Int) -> Identity.Step {
        if let name { return .named(name) }
        if case .part(let type, _) = content { return .part(type, place: place) }
        return .placed(kind: kind, place: place)
    }

    /// The node as a frame holds it: a shape as big as the frame says.
    func framed(width: Distance?, height: Distance?) -> Node {
        guard case .shape(let drawn) = content else { return self }
        return replacing(
            .shape(drawn.sized(drawn.size.framed(width: width, height: height))))
    }

    /// The node, everything it was given kept, holding something else.
    func replacing(_ content: Content) -> Node { changed { $0.content = content } }

    /// The node given something, or each thing a run holds given it, a run inside a run's too.
    func each(_ give: (Node) -> Node) -> Node {
        guard case .run(let window, let held) = content else { return give(self) }
        return replacing(.run(window, held.map { $0.each(give) }))
    }

    /// A run that's one of a line of things, holding its own in a line like it: as far apart, lined up the same way.
    /// Anything else is itself.
    package func inLine(_ direction: Stack.Direction, spacing: Distance) -> Node {
        guard case .run(let window, let held) = content else { return self }
        // On top of each other there's no line: a run there is as big as the room, as anywhere.
        if case .layered = direction { return self }
        return replacing(.run(window, [Node(.stack(direction, spacing: spacing, held))]))
    }

    func changed(_ change: (inout Node) -> Void) -> Node {
        var node = self
        change(&node)
        return node
    }

    /// The node given a modifier. As in SwiftUI, a modifier applies to everything before it: one that goes further in
    /// than a modifier already given, or the same one again, wraps the node in a group first, so a background added
    /// after an opacity isn't faded by it, padding twice pads twice, and two opacities are one inside the other. A
    /// wrapper is where the node was: it takes over where the node was placed, and the node fills it; but a placement
    /// given again is the wrapper's own, the node's first placement still its own inside it, as a parent moving under
    /// what follows a place.
    func modified(_ modifier: Modifier, _ change: (inout Node) -> Void) -> Node {
        let wraps = given.contains { $0 >= modifier }
        var node = !wraps ? self : modifier == .placement ? Node(.group([self])) : wrapped()
        node.transition = transition
        change(&node)
        node.given.insert(modifier)
        return node
    }

    /// The node in a group of its own, the group where it was placed and the node in its middle, as big as it.
    func wrapped() -> Node {
        var inner = self
        inner.transition = nil
        if given.contains(.placement) { inner.placement = .constant(.inLayout) }
        var group = Node(.group([inner]))
        if given.contains(.placement) {
            (group.placement, group.anchor) = (placement, anchor)
            group.given.insert(.placement)
        }
        group.transition = transition
        return group
    }

    /// The node moved from where it is, everything given before with it.
    func shifted(by offset: Animated<Point>) -> Node {
        guard !given.contains(where: { $0 > .placement }) else { return wrapped().shifted(by: offset) }
        return changed {
            $0.placement = .combineLinearly(placement, offset) { $0 + .offset(x: $1.x, y: $1.y) }
            $0.given.insert(.placement)
        }
    }

    /// Whether it's still there after the run it's in is cut, going out as its transition says.
    var goesOut: Bool { transition.map { $0.removal != Transition.Look() } ?? false }

    /// The node over the time of a run that animates how its elements come and go: coming in as the run starts and
    /// going out once it's cut, as its transition says, or gone at the cut when it doesn't go out. It's wrapped where
    /// it was placed, faded and scaled as a whole, and moved by its own size.
    func changing(_ change: Run.Change) -> Node {
        var node = transitioned(change)
        if let cut = change.cut, !goesOut {
            node.windows.append(Run.Window(start: .start, end: .after(cut)))
            node.given.insert(.timing)
        }
        return node
    }

    private func transitioned(_ change: Run.Change) -> Node {
        guard let transition else { return self }
        let insertion = Transitioning(transition: transition, length: change.insertion, curve: change.curve)
        let removal = Transitioning(transition: transition, length: change.removal.length, curve: change.removal.curve)
        func course<Value: Interpolatable & Equatable>(_ unchanged: Value, _ value: (Transition.Look) -> Value)
            -> Animated<Value>
        {
            Transition.course(
                unchanged, lasting: change.cut.map { $0 + change.removal.length } ?? change.insertion, insertion: insertion,
                removal: change.cut.map { _ in removal }, value)
        }
        var inner = self
        inner.transition = nil
        if given.contains(.placement) { inner.placement = .constant(.inLayout) }
        // How far off its place it is: past an edge by its own size, and by a set distance.
        let shift = course(Pair(Point.zero, Point.zero)) { Pair($0.edge?.outward ?? .zero, $0.offset) }
        if !shift.isConstant {
            inner.placement = shift.mapLinearly {
                .inLayout + .offset(widths: $0.first.x, heights: $0.first.y) + .offset(x: $0.second.x, y: $0.second.y)
            }
            inner.given.insert(.placement)
        }
        var wrapper = Node(.group([inner]))
        if given.contains(.placement) { (wrapper.placement, wrapper.anchor) = (placement, anchor) }
        wrapper.scale = course(Scale.none) { $0.scale }
        wrapper.opacity = course(Opacity.solid) { $0.opacity }
        wrapper.given = [.placement, .scale, .opacity]
        return wrapper
    }

    /// Whether it takes room where it's laid out: a sound alone doesn't.
    public var takesRoom: Bool {
        switch content {
        case .audio: padding != .zero || background != nil
        // A sound given a volume after a time of its own is held in a group, which is no more than it is.
        case .group(let nodes) where !nodes.isEmpty && !nodes.contains(where: { $0.takesRoom }):
            padding != .zero || background != nil
        default: true
        }
    }

    /// The node on a time of its own, read through a window from the time of what holds it: everything given before
    /// is on it. Given again, its time is read through both.
    func timed(_ window: Run.Window) -> Node {
        var node = self
        node.windows.append(window)
        node.given.insert(.timing)
        return node
    }

    /// The node with its sound changed, over the time it has here: once it has a time of its own, that's the time of
    /// what holds it, so the change is on a node around it.
    func sounding(_ change: (inout Node) -> Void) -> Node {
        var node = given.contains(.timing) ? Node(.group([self])) : self
        change(&node)
        return node
    }

    /// The node given a filter, after those it has, on the picture of everything given before it. Only a time of
    /// its own goes further out: a filter given after one wraps the node, so the filter isn't on that time.
    func filtered(_ filter: Filter) -> Node {
        // One picture is of the node as it was faded, each thing of it by itself, as SwiftUI's is: an opacity given
        // before stays inside it, and only one given after is the whole's.
        let isWhole = if case .whole = filter { true } else { false }
        var node = given.contains(.timing) || (isWhole && given.contains(.opacity)) ? wrapped() : self
        node.filters.append(filter)
        node.given.insert(.filters)
        return node
    }
}

/// What every element can be given, after what's its own. Each applies to every node the element is: one for most
/// elements, each of a group's, as SwiftUI's modifiers on a group apply to each view in it.
extension Element {
    /// The element with something given to each of its nodes. A run is a time and not a thing in space, so what it's
    /// given goes to each thing it holds, as what a group is given does.
    func eachNode(_ give: (Node) -> Node) -> Elements { Elements(_nodes.map { $0.each(give) }) }

    /// Where the element is: by default, the place layout gives it.
    public func at(_ placement: some AnimatedConvertible<Placement>, anchor: Anchor = .center) -> some Element {
        eachNode { $0.modified(.placement) { ($0.placement, $0.anchor) = (placement.animated, anchor) } }
    }
    public func at(_ placement: Placement, anchor: Anchor = .center) -> some Element {
        at(Animated.constant(placement), anchor: anchor)
    }
    /// At a point, or moving from point to point: a point is a placement, so a track of points stays a track.
    public func at(_ point: some AnimatedConvertible<Point>, anchor: Anchor = .center) -> some Element {
        at(point.animated.mapLinearly(Placement.init), anchor: anchor)
    }
    public func at(_ point: Point, anchor: Anchor = .center) -> some Element { at(Placement(point), anchor: anchor) }
    public func offset(_ offset: Animated<Point>) -> Elements { eachNode { $0.shifted(by: offset) } }
    public func scale(_ scale: Animated<Scale>) -> Elements {
        eachNode { $0.modified(.scale) { $0.scale = scale } }
    }
    public func rotation(_ angle: Animated<Angle>) -> Elements {
        eachNode { $0.modified(.rotation) { $0.rotation = angle } }
    }
    public func opacity(_ opacity: Animated<Opacity>) -> Elements {
        eachNode { $0.modified(.opacity) { $0.opacity = opacity } }
    }
    /// How it comes in as the run it's in starts and goes out once it's cut, when the run animates them: SwiftUI's
    /// `transition`.
    public func transition(_ transition: Transition) -> some Element {
        eachNode { $0.changed { $0.transition = transition } }
    }
    /// The element on a time of its own, read from the time of what holds it: everything given before this is on
    /// it, where it is and how it moves included. Given again, its time is read through both.
    private func timed(_ pace: Run.Pace, loop: Length? = nil) -> some Element {
        let window = Run.Window(start: .start, end: .withHolder, pace: pace, loop: loop)
        return eachNode { $0.timed(window) }
    }

    /// Everything in the element this many times as fast: its tracks, its clips and their sound together. 2 is
    /// twice as fast, 0.5 half.
    public func playbackRate(_ rate: Double) -> some Element { timed(.rate(rate.isFinite ? max(0, rate) : 1)) }
    /// The element's own moment, over the time of what holds it: a track holds it, eases it or runs it back, and
    /// everything in it follows, as After Effects' time remapping moves everything in a composition.
    public func currentTime(_ time: Animated<Moment>) -> some Element { timed(.course(time)) }
    public func currentTime(_ time: some AnimatedConvertible<Moment>) -> some Element { currentTime(time.animated) }
    /// The element's time starting again from its first moment every so long.
    public func loop(every length: Length) -> some Element { timed(.rate(1), loop: length) }

    /// Room around the element, inside its frame.
    public func padding(_ insets: Insets) -> some Element {
        eachNode { $0.modified(.padding) { $0.padding = insets } }
    }
    public func padding(_ all: Distance) -> some Element { padding(Insets(all)) }
    /// A frame of its own size, either side left to what it holds, as SwiftUI's frame: what it holds sits in it by the
    /// alignment, a box or a shape in it fills it, and nothing is clipped.
    public func frame(width: Distance? = nil, height: Distance? = nil, alignment: Anchor = .center) -> some Element {
        eachNode {
            Node(.frame(width: width, height: height, alignment: alignment, [$0.framed(width: width, height: height)]))
        }
    }
    /// A shape drawn behind the element, filling its frame unless its size says otherwise.
    public func background(_ shape: some Drawable) -> some Element {
        let drawn = shape._drawn
        return eachNode { $0.modified(.background) { ($0.background, $0.backgroundFilters) = (drawn, []) } }
    }
    /// Shows only where the mask's elements are opaque, and as opaque as they are, as SwiftUI's `mask` and Core
    /// Animation's mask layer do. They're laid out in the element's frame, in its middle, and can move as any element
    /// does: a box growing across it wipes it on.
    public func mask(@ElementBuilder _ mask: () -> Elements) -> some Element {
        let nodes = mask()._nodes
        return eachNode { $0.modified(.mask) { $0.mask = nodes } }
    }
    /// Shows only what's inside its frame, as SwiftUI's `clipped` does.
    public func clipped() -> some Element { mask { Rectangle() } }
    /// The font for every text in the element that has none of its own, as SwiftUI's `.font` sets its environment: a
    /// font closer to a text wins.
    public func font(_ font: Font) -> some Element {
        eachNode { node in (node.font == nil ? node : Node(.group([node]))).changed { $0.font = font } }
    }
    /// The weight of the font around every text in the element that has none of its own, as SwiftUI's `.fontWeight`.
    public func fontWeight(_ weight: Font.Weight) -> some Element {
        eachNode { node in
            (node.fontWeight == nil ? node : Node(.group([node]))).changed { $0.fontWeight = weight }
        }
    }
    /// Names the element: only where structure can't tell it apart, or something has to point at it.
    public func named(_ name: String) -> some Element { eachNode { $0.changed { $0.name = name } } }
}

/// Text: one line, or more where it breaks at `\n` or wraps to the width it's offered, as SwiftUI's does. Its frame is
/// as big as a renderer's text engine lays its lines out, plus any padding.
///
/// Its letters are a shape, as any other: filled and stroked with any paint, drawn on, morphed, put behind things. In one
/// colour it's drawn as text; painted any other way, as its letters' outlines. SVG has it as text either way, to select
/// and read aloud.
public struct Text: Shape {
    public let string: String
    /// Its own font; none when it takes the one around it, as SwiftUI's text takes its environment's.
    public private(set) var font: Font?
    /// Its colour; white, and not painted yet, when it's none.
    public private(set) var color: Animated<Color>?
    /// How its lines line up, when it has more than one: along their leading edges, unless said, as SwiftUI's do.
    public private(set) var alignment: HorizontalAlignment = .leading
    /// Room between its lines.
    public private(set) var lineSpacing: Distance = .zero
    /// The most lines it's set in; any number when it's none.
    public private(set) var lineLimit: Int?
    /// How small it may be set to fit the width it's offered and its line limit, as a share of its font's size: 1 is
    /// never smaller.
    public private(set) var minimumScaleFactor: Double = 1
    /// How it shows, piece by piece, and how much of it shows; all of it when it isn't revealed.
    public private(set) var reveal: (unit: Unit, fraction: Animated<Double>)?
    /// The path it's set along, and how far along it it starts; none when it's set in lines.
    public private(set) var path: (path: Path, start: Animated<Double>)?

    /// The pieces text shows in when it's revealed.
    public enum Unit: Hashable {
        case characters, words, lines
    }

    public init(_ string: String) { self.string = string }

    /// Its letters in a frame. Only a scene laid out has a text engine to know them, so asking for them yourself stops
    /// the program: give the text to what draws it.
    public func path(in size: Size) -> Path { _outline.value(at: .start, .none).path(in: size) }
    public var _outline: Animated<Outline> {
        path.map { $0.start.map { .letters(of: self, startingAt: $0) } } ?? .constant(.letters(of: self, startingAt: 0))
    }
    public var _size: ShapeSize { .text(self) }
    public var _drawn: Drawn {
        Drawn(outline: _outline, coats: [.init(.color(color ?? .constant(.white)))], size: _size)
    }
    public var _under: [Drawn.Coat] { color.map { [.init(.color($0))] } ?? [] }

    public func color(_ color: some AnimatedConvertible<Color>) -> Text {
        var text = self
        text.color = color.animated
        return text
    }
    public func color(_ color: Color) -> Text { self.color(Animated.constant(color)) }
    /// Its own font, whatever font is around it.
    public func font(_ font: Font) -> Text {
        var text = self
        text.font = font
        return text
    }
    public func multilineTextAlignment(_ alignment: HorizontalAlignment) -> Text {
        var text = self
        text.alignment = alignment
        return text
    }
    /// Shows a fraction of it, as After Effects' text animators' range selector does: its characters, words or lines
    /// fade in one after another as the fraction goes from 0, none of it, to 1, all of it. Its layout stays the same.
    public func reveal(by unit: Unit, _ fraction: Animated<Double>) -> Text {
        var text = self
        text.reveal = (unit, fraction)
        return text
    }
    public func reveal(by unit: Unit, _ fraction: Track<Double>) -> Text { reveal(by: unit, .track(fraction)) }
    /// Set along a path, as SVG's `textPath` and After Effects' Path Options set it: each character at its place
    /// along the path, its baseline on it, turned the way it goes there. It starts this fraction of the way along, from
    /// 0 at the path's start to 1 at its end, which can move; a character beyond either end isn't drawn. Its frame is
    /// the path's, and it's one line: where it breaks, a space.
    public func on(_ path: Path, from start: Animated<Double> = 0) -> Text {
        var text = self
        text.path = (path, start)
        return text
    }
    public func on(_ path: Path, from start: Track<Double>) -> Text { on(path, from: .track(start)) }
    /// The most lines it's set in, as SwiftUI's `lineLimit`: one or more, or none for as many as it takes. What
    /// doesn't fit them isn't set, unless it may be set smaller.
    public func lineLimit(_ limit: Int?) -> Text {
        var text = self
        text.lineLimit = limit.map { max(1, $0) }
        return text
    }
    /// How small it may be set to fit, as SwiftUI's `minimumScaleFactor`: where its lines don't fit the width it's
    /// offered within its line limit at its font's size, it's set smaller, as little as it takes, and never smaller
    /// than this share of that size. Its font's size is the one it's meant to have: this only says how far it may give.
    public func minimumScaleFactor(_ factor: Double) -> Text {
        var text = self
        text.minimumScaleFactor = factor.isFinite ? min(1, max(0.01, factor)) : 1
        return text
    }
    public func lineSpacing(_ spacing: Distance) -> Text {
        var text = self
        text.lineSpacing = spacing
        return text
    }
}

/// Elements grouped, with no layout of their own, as SwiftUI's group: they're laid out by what holds the group, as if
/// it weren't there, and what the group is given applies to each of them. To move, scale or fade elements as one, stack
/// them: `Stack(.layered)`.
public struct Group: Element {
    let nodes: [Node]

    public init(@ElementBuilder _ elements: () -> Elements) { nodes = elements().nodes }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { nodes }
}

/// Ground of a size, with elements placed on it by its points, from its top left: a space of its own, as big as it's
/// said to be whatever it holds. What isn't placed sits in its middle, and what's bigger than it hangs over its edges
/// and moves nothing. A frame, holding all it's given as one.
public struct Ground: Element {
    let size: Size
    let nodes: [Node]

    public init(size: Size, @ElementBuilder _ elements: () -> Elements) {
        (self.size, nodes) = (size, elements().nodes)
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] {
        [Node(.frame(width: size.width, height: size.height, alignment: .center, nodes))]
    }
}

/// Elements one after another, side by side, one under another or on top of each other, `spacing` points apart along
/// the way they stack, as Mosaic's and SwiftUI's stacks are. Each gets its place from the stack.
public struct Stack: Element {
    /// Which way it stacks, and how its elements line up across it.
    public enum Direction: Hashable {
        /// One under another, lined up across by their leading edges, centres or trailing edges.
        case vertical(alignment: HorizontalAlignment)
        /// Side by side, lined up down by their tops, centres or bottoms.
        case horizontal(alignment: VerticalAlignment)
        /// On top of each other in a space of their own, later ones in front, each placed by an alignment: in its
        /// middle, at its top leading corner. Its spacing is their distance in depth, which without a camera only
        /// orders them.
        case layered(alignment: Anchor)

        /// One under another, centred.
        public static var vertical: Direction { .vertical(alignment: .center) }
        /// Side by side, centred.
        public static var horizontal: Direction { .horizontal(alignment: .center) }
        /// On top of each other, centred.
        public static var layered: Direction { .layered(alignment: .center) }
    }

    let direction: Direction
    let spacing: Distance
    let nodes: [Node]

    public init(_ direction: Direction, spacing: Distance = 0, @ElementBuilder _ elements: () -> Elements) {
        (self.direction, self.spacing, nodes) = (direction, spacing, elements().nodes)
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.stack(direction, spacing: spacing, nodes))] }
}

/// How elements one under another line up, across: along their leading edges, centres or trailing edges.
public enum HorizontalAlignment: Hashable {
    case leading, center, trailing
}

/// How elements side by side line up, down: along their tops, centres or bottoms.
public enum VerticalAlignment: Hashable {
    case top, center, bottom
}

/// A stretch of a scene with its own time: its elements show from its start until its end, and the moments inside it are
/// measured from its start. ASAS (1982) called this an animate block, and a "run" what plays from a start to a set stop.
public struct Run: Element {
    /// How a run's own time is read from the time of what holds it, as Core Animation's timing is of a layer's and
    /// After Effects' time remapping of a composition's: when it starts and ends there, and how its time runs from
    /// then. Everything in the run is on that time, its tracks, its clips and the runs inside it, so they keep
    /// together whatever it does. Time is only ever read this way, from what holds a thing down to the thing, so a
    /// time that's held or runs back is no harder than one that's shifted.
    public struct Window {
        public let start: Moment
        public let end: End
        public let pace: Pace
        /// How long its time runs before starting again from its first moment; none when it runs on.
        public let loop: Length?

        public init(start: Moment, end: End, pace: Pace = .rate(1), loop: Length? = nil) {
            (self.start, self.end, self.pace, self.loop) = (start, end, pace, loop)
        }

        /// Whether its time is the holder's, only starting later: the one kind of time that can be worked back.
        public var isShift: Bool {
            if case .rate(1) = pace { loop == nil } else { false }
        }

        /// The run's own moment at a moment of what holds it; none when it isn't showing then.
        public func moment(at holderMoment: Moment, _ inputs: Inputs = .none) -> Moment? {
            let since = holderMoment.since(start)
            guard since >= .zero else { return nil }
            if case .after(let length) = end, !(since < length.duration) { return nil }
            return own(since, inputs)
        }

        /// The run's own moment at a moment of what holds it, shown or not: before it starts, a moment before its
        /// first.
        public func heldMoment(at holderMoment: Moment, _ inputs: Inputs) -> Moment {
            own(holderMoment.since(start), inputs)
        }

        /// Its own moment so long after it started.
        private func own(_ since: Duration, _ inputs: Inputs) -> Moment {
            let own: Duration =
                switch pace {
                case .rate(let rate): since.scaled(by: rate)
                case .course(let course): course.value(at: Moment(sinceStart: since), inputs).sinceStart
                }
            guard let loop, loop > .zero else { return Moment(sinceStart: own) }
            return Moment(sinceStart: own.remainder(dividingBy: loop))
        }
    }
    /// How a run's time runs once it has started.
    public enum Pace {
        /// So many of its seconds to each second of what holds it: 2 is twice as fast, 0.5 half.
        case rate(Double)
        /// Wherever a course says, over the time since it started: held, eased, run back.
        case course(Animated<Moment>)
    }
    /// When a run stops showing.
    public enum End: Hashable {
        /// It shows until what holds it ends.
        case withHolder
        /// It's cut this long after it starts.
        case after(Length)
    }

    /// How a run's elements come in as it starts and go out once it's cut: along a curve, for a length.
    public struct Change {
        /// Coming in.
        public let curve: Curve
        public let length: Length
        /// Going out once it's cut: as coming in, unless the run says otherwise.
        public let removal: (curve: Curve, length: Length)
        /// How long after its start the run is cut; none when it never is.
        public let cut: Length?

        /// How long coming in takes: no longer than the run.
        public var insertion: Length { cut.map { min(length, $0) } ?? length }
    }

    let window: Window
    let nodes: [Node]
    /// How its elements come and go. None when they're just there, as SwiftUI's views are when nothing animates the
    /// change.
    var animation: (curve: Curve, length: Length)?
    /// How they go out, when that's another way than they come in.
    var removal: (curve: Curve, length: Length)?

    public init(from start: Moment, end: End = .withHolder, @ElementBuilder _ elements: () -> Elements) {
        (window, self.nodes) = (Window(start: start, end: end), elements().nodes)
    }
    /// A run from one cue until another. The cut can't come before the start.
    public init(from start: Cue, until cut: Cue, @ElementBuilder _ elements: () -> Elements) {
        guard let length = Length(cut.moment.since(start.moment)) else {
            preconditionFailure("\(cut) comes before \(start)")
        }
        self.init(from: start.moment, end: .after(length), elements)
    }
    public init(from start: Cue, @ElementBuilder _ elements: () -> Elements) { self.init(from: start.moment, elements) }

    /// The run with its elements coming in as it starts and going out once it's cut, as their transitions say, each
    /// change along a curve for a length: SwiftUI's `animation`, for the changes a run is. A cut is the moment of
    /// change: what goes out does so after it, as what comes in then does.
    public func animation(_ curve: Curve, over length: Length) -> Run {
        var run = self
        (run.animation, run.removal) = ((curve, length), nil)
        return run
    }
    /// The same, its elements coming in along one curve for one length and going out along another for another: quick
    /// in and slow out, or the other way.
    public func animation(insertion: Curve, over length: Length, removal: Curve, over removalLength: Length) -> Run {
        var run = self
        (run.animation, run.removal) = ((insertion, length), (removal, removalLength))
        return run
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] {
        guard let animation else { return [Node(.run(window, nodes))] }
        let cut: Length? = if case .after(let length) = window.end { length } else { nil }
        let change = Change(
            curve: animation.curve, length: animation.length, removal: removal ?? (animation.curve, animation.length),
            cut: cut)
        // It shows until the last of what goes out has gone.
        let end: End =
            cut.map { .after(nodes.contains { $0.goesOut } ? $0 + change.removal.length : $0) } ?? .withHolder
        let showing = Window(start: window.start, end: end, pace: window.pace, loop: window.loop)
        return [Node(.run(showing, nodes.map { $0.changing(change) })).changed { $0.change = change }]
    }
}

/// Colours blending from one point of what it fills to another, as SwiftUI's `LinearGradient`: its ends are points of
/// its frame, so it moves, grows and turns with it. Each stop's colour can move as any colour does.
public struct LinearGradient {
    /// A colour at a place along the gradient, from 0 at its start to 1 at its end.
    public struct Stop {
        public let color: Animated<Color>
        public let location: Double

        public init(_ color: some AnimatedConvertible<Color>, at location: Double) {
            self.color = color.animated
            self.location = location.isFinite ? min(1, max(0, location)) : 0
        }
        public init(_ color: Color, at location: Double) { self.init(Animated.constant(color), at: location) }
    }

    public let stops: [Stop]
    public let start: Anchor
    public let end: Anchor

    /// Stops at their places, in order along the gradient.
    public static func linearGradient(stops: [Stop], from start: Anchor, to end: Anchor) -> LinearGradient {
        precondition(!stops.isEmpty, "a gradient has a colour at least")
        return LinearGradient(stops: stops.sorted { $0.location < $1.location }, start: start, end: end)
    }
    /// Colours spread evenly from one end to the other.
    public static func linearGradient(_ colors: [Color], from start: Anchor, to end: Anchor) -> LinearGradient {
        linearGradient(
            stops: colors.enumerated().map { place, color in
                Stop(color, at: colors.count > 1 ? Double(place) / Double(colors.count - 1) : 0)
            }, from: start, to: end)
    }
}
