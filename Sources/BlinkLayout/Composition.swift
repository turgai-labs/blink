@_exported public import Blink

/// How big a line of text is, as a renderer's text engine lays it out. A renderer gives it to layout, since only the
/// engine that draws text knows how big it is.
public struct Measure: Sendable {
    let size: @Sendable (Text) -> Size

    public init(_ size: @escaping @Sendable (Text) -> Size) { self.size = size }
}

/// A rectangle in a scene's points: its top left corner, and how big it is.
public struct Rect: Sendable, Hashable {
    public let origin: Point
    public let size: Size

    public init(origin: Point, size: Size) { (self.origin, self.size) = (origin, size) }

    /// The point a fraction across and down it.
    public func point(at anchor: Anchor) -> Point {
        Point(origin.x + anchor.x * size.width.points, origin.y + anchor.y * size.height.points)
    }
}

/// A scene laid out, a composition as Lottie and After Effects have them: its elements as layers, where they are and how
/// big they are in points, each value still a track.
/// Laid out once, before time, as Core Animation lays out once and then animates: how big an element naturally is and
/// the place it's given don't change over time, so the tracks stay tracks, and their curves stay exact.
///
/// Elements stack in the middle of what holds them: the scene, a group, a run, a part. A row lines them up side by
/// side, a gap apart. An element's frame is its own size plus its padding; a box fills the room it's offered, the
/// scene's or what holds it, unless its size is fixed; a background fills the frame of what it's behind.
public struct Composition: Sendable {
    public let scene: Scene
    /// The scene's layers, back to front.
    public let layers: [Layer]

    /// Lays a scene out, with text as big as a renderer's engine makes it.
    public init(_ scene: Scene, measure: Measure) {
        self.scene = scene
        var tree = LayerTree()
        let placed = Self.stacked(
            scene.nodes, in: scene.size, under: .scene, in: nil, startTime: .start, measure, &tree)
        layers = placed.map { $0.positioned { tree.position(of: $0) } }
    }

    /// The scene at a frame, ready to draw.
    public func picture(at frame: Frame, _ inputs: Inputs = .none) -> Picture {
        picture(at: scene.rate.moment(of: frame), inputs)
    }

    /// The scene at any moment, on a frame or between frames, ready to draw.
    public func picture(at moment: Moment, _ inputs: Inputs = .none) -> Picture {
        Picture(
            size: scene.size, background: scene.background,
            items: Picture.items(layers, at: moment, inputs, in: .scene))
    }
}

/// An element laid out: where its anchor is and how big its frame is, how scaled and how opaque, over time. What
/// renderers read: a box fills its frame, a line of text sits in the middle of it, and a group's layers are placed
/// in it, from its top left.
public struct Layer: Sendable {
    public let identity: Identity
    public let content: Content
    /// Where its anchor is, in the space of what holds it: a group's, from its frame's top left, or the scene's.
    public let position: Animated<Point>
    /// Which point of its frame its position is, and what it scales around.
    public let anchor: Anchor
    public let size: Animated<Size>
    public let scale: Animated<Scale>
    public let opacity: Animated<Opacity>

    public enum Content: Sendable {
        case box(Box)
        case text(Text)
        case group([Layer])
        /// Layers showing for a stretch of time, their tracks on its time.
        case run(Run.Window, [Layer])
    }

    /// A rounded rectangle filling the frame.
    public struct Box: Sendable {
        /// Drawn never past half the shorter side.
        public let radius: Animated<Distance>
        public let paint: Blink.Box.Paint
        public let glow: Blink.Box.Glow?
    }

    /// A line of text in the middle of the frame, which is as big as the line.
    public struct Text: Sendable {
        public let string: String
        public let font: Font
        public let color: Animated<Color>
    }
}

extension Layer.Box {
    init(_ box: Blink.Box) { (radius, paint, glow) = (box.radius, box.paint, box.glow) }
}

extension Size {
    func padded(_ insets: Insets) -> Size {
        Size(
            Distance(clamping: width.points + insets.width.points),
            Distance(clamping: height.points + insets.height.points))
    }
}

// MARK: Pictures

/// A scene at one moment: boxes and lines of text where they are in the scene, back to front, ready to draw.
public struct Picture: Sendable {
    public let size: Size
    public let background: Color
    public let items: [Item]

    public enum Item: Sendable, Hashable {
        case box(Box)
        case text(Text)

        public var identity: Identity {
            switch self {
            case .box(let box): box.identity
            case .text(let text): text.identity
            }
        }
    }

    public struct Box: Sendable, Hashable {
        public let identity: Identity
        public let center: Point
        public let size: Size
        public let radius: Distance
        public let paint: Paint
        public let opacity: Opacity
        public let glow: Glow?
    }

    public enum Paint: Sendable, Hashable {
        case fill(Color)
        case stroke(Color, width: Distance)
    }

    /// A soft light around a box, as big as it's drawn.
    public struct Glow: Sendable, Hashable {
        public let color: Color
        public let radius: Distance
        public let opacity: Opacity
    }

    public struct Text: Sendable, Hashable {
        public let identity: Identity
        public let string: String
        public let font: Font
        public let color: Color
        /// The middle of the line, which is as big as `size`.
        public let center: Point
        public let size: Size
        public let opacity: Opacity
    }

    /// The space a layer's values are in: where its origin is in the scene, how much it's scaled, how opaque.
    struct Space {
        let origin: Point
        let scale: Scale
        let opacity: Opacity

        static let scene = Space(origin: .zero, scale: .none, opacity: .solid)

        func point(_ local: Point) -> Point {
            Point(origin.x + scale.factor * local.x, origin.y + scale.factor * local.y)
        }
    }

    static func items(_ layers: [Layer], at moment: Moment, _ inputs: Inputs, in space: Space) -> [Item] {
        layers.flatMap { layer -> [Item] in
            func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
            let size = value(layer.size)
            let scale = space.scale * value(layer.scale)
            let at = space.point(value(layer.position))
            let corner = Point(
                at.x - scale.factor * layer.anchor.x * size.width.points,
                at.y - scale.factor * layer.anchor.y * size.height.points)
            let center = Point(
                corner.x + scale.factor * size.width.points / 2, corner.y + scale.factor * size.height.points / 2)
            let opacity = space.opacity * value(layer.opacity)
            switch layer.content {
            case .box(let box):
                let shorter = min(size.width.points, size.height.points)
                let paint: Paint =
                    switch box.paint {
                    case .fill(let color): .fill(value(color))
                    case .stroke(let color, let width): .stroke(value(color), width: value(width).scaled(scale))
                    }
                return [
                    .box(
                        Box(
                            identity: layer.identity, center: center, size: size.scaled(scale),
                            radius: Distance(clamping: min(value(box.radius).points, shorter / 2)).scaled(scale),
                            paint: paint, opacity: opacity,
                            glow: box.glow.map {
                                Glow(
                                    color: value($0.color), radius: $0.radius.scaled(scale), opacity: value($0.opacity))
                            }))
                ]
            case .text(let text):
                return [
                    .text(
                        Text(
                            identity: layer.identity, string: text.string, font: text.font.scaled(scale),
                            color: value(text.color), center: center, size: size.scaled(scale), opacity: opacity))
                ]
            case .group(let layers):
                return items(layers, at: moment, inputs, in: Space(origin: corner, scale: scale, opacity: opacity))
            case .run(let window, let layers):
                guard let local = window.moment(at: moment) else { return [] }
                return items(layers, at: local, inputs, in: Space(origin: corner, scale: scale, opacity: opacity))
            }
        }
    }
}
