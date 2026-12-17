@_exported public import Blink

/// How a renderer's text engine lays text in a font out: the lines it breaks it into, at each `\n` and, given a width, wherever a
/// line would be wider, each as big as the engine draws it. Only the engine that draws text knows, so a renderer gives
/// it to layout.
public struct Measure {
    let lines: (_ string: String, _ font: Font, _ width: Distance?) -> [Line]

    /// A line as the engine draws it: its text, without the spaces it broke at, and how big it is.
    public struct Line: Hashable {
        public let string: String
        public let size: Size
        /// How far down the line its baseline is, from its top: where the engine sets its letters.
        public let baseline: Distance

        public init(_ string: String, size: Size, baseline: Distance) {
            (self.string, self.size, self.baseline) = (string, size, baseline)
        }
    }

    public init(_ lines: @escaping (_ string: String, _ font: Font, _ width: Distance?) -> [Line]) {
        self.lines = lines
    }
}

/// A rectangle in a scene's points: its top left corner, and how big it is.
public struct Rect: Hashable {
    public let origin: Point
    public let size: Size

    public init(origin: Point, size: Size) { (self.origin, self.size) = (origin, size) }

    /// The point a fraction across and down it.
    public func point(at anchor: Anchor) -> Point {
        Point(x: origin.x + anchor.x * size.width.points, y: origin.y + anchor.y * size.height.points)
    }
}

/// A scene laid out, a composition as Lottie and After Effects have them: its elements as layers, where they are and how
/// big they are in points, each value still a track.
/// Laid out once, before time, as Core Animation lays out once and then animates: how big an element naturally is and
/// the place it's given don't change over time, so the tracks stay tracks, and their curves stay exact.
///
/// Elements stack in the middle of what holds them: the scene, a group, a run, a part. A stack lines them up one
/// under another or side by side. An element's frame is its own size plus its padding; a box fills the room it's offered, the
/// scene's or what holds it, unless its size is fixed; a background fills the frame of what it's behind.
public struct Composition {
    public let scene: Scene
    /// The scene's layers, back to front.
    public let layers: [Layer]

    /// Lays a scene out, with text as big as a renderer's engine makes it. Text with no font of its own or around it is
    /// in the system's at 17 points, SwiftUI's body size.
    public init(_ scene: Scene, measure: Measure) {
        self.scene = scene
        var tree = LayerTree()
        let placed = Self.stacked(
            scene.nodes, in: scene.size, under: .scene, in: nil, startTime: .start, font: .system(size: 17), measure,
            &tree)
        layers = placed.map { $0.positioned(in: &tree) }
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
public struct Layer {
    public let identity: Identity
    public let content: Content
    /// Where its anchor is, in the space of what holds it: a group's, from its frame's top left, or the scene's.
    public let position: Animated<Point>
    /// Which point of its frame its position is, and what it scales around.
    public let anchor: Anchor
    public let size: Animated<Size>
    public let scale: Animated<Scale>
    public let opacity: Animated<Opacity>

    public enum Content {
        case box(Box)
        case text(Text)
        case line(Line)
        case group([Layer])
        /// Layers showing for a stretch of time, their tracks on its time.
        case run(Run.Window, [Layer])
    }

    /// A rounded rectangle filling the frame.
    public struct Box {
        /// Drawn never past half the shorter side.
        public let radius: Animated<Distance>
        public let paint: Blink.Box.Paint
        public let glow: Blink.Box.Glow?
    }

    /// Text in its frame, which is as big as its lines: each line where layout put it.
    public struct Text {
        public let string: String
        public let font: Font
        public let color: Animated<Color>
        public let lines: [Line]

        /// A line of the text: its middle, in the text's frame, and how big it is.
        public struct Line: Hashable {
            public let string: String
            public let center: Point
            public let size: Size
            /// How far down the line its baseline is, from its top.
            public let baseline: Distance
        }
    }
}

extension Layer.Box {
    init(_ box: Blink.Box) { (radius, paint, glow) = (box.radius, box.paint, box.glow) }
}

extension Size {
    /// The room left inside some insets; none when they take all of it.
    func inset(_ insets: Insets) -> Size {
        Size(
            width: Distance(clamping: width.points - insets.width.points),
            height: Distance(clamping: height.points - insets.height.points))
    }

    func padded(_ insets: Insets) -> Size {
        Size(
            width: Distance(clamping: width.points + insets.width.points),
            height: Distance(clamping: height.points + insets.height.points))
    }
}

// MARK: Pictures

/// A scene at one moment: boxes and lines of text where they are in the scene, back to front, ready to draw.
public struct Picture {
    public let size: Size
    public let background: Color
    public let items: [Item]

    public enum Item {
        case box(Box)
        case text(Text)
        case line(Line)

        public var identity: Identity {
            switch self {
            case .box(let box): box.identity
            case .text(let text): text.identity
            case .line(let line): line.identity
            }
        }
    }

    public struct Box: Hashable {
        public let identity: Identity
        public let center: Point
        public let size: Size
        public let radius: Distance
        public let paint: Paint
        public let opacity: Opacity
        public let glow: Glow?
    }

    public enum Paint: Hashable {
        case fill(Color)
        case stroke(Color, width: Distance)
    }

    /// A soft light around a box, as big as it's drawn.
    public struct Glow: Hashable {
        public let color: Color
        public let radius: Distance
        public let opacity: Opacity
    }

    /// A line, its path where it is in the scene.
    public struct Line {
        public let identity: Identity
        public let drawing: Layer.Drawing
        public let color: Color
        public let width: Distance
        public let cap: Blink.Line.Cap
        public let opacity: Opacity
    }

    /// A line of text.
    public struct Text: Hashable {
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

        static var scene: Self { Space(origin: .zero, scale: .none, opacity: .solid) }

        func point(_ local: Point) -> Point {
            Point(x: origin.x + scale.factor * local.x, y: origin.y + scale.factor * local.y)
        }
    }

    static func items(_ layers: [Layer], at moment: Moment, _ inputs: Inputs, in space: Space) -> [Item] {
        layers.flatMap { layer -> [Item] in
            func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
            let size = value(layer.size)
            let scale = space.scale * value(layer.scale)
            let at = space.point(value(layer.position))
            let corner = Point(
                x: at.x - scale.factor * layer.anchor.x * size.width.points,
                y: at.y - scale.factor * layer.anchor.y * size.height.points)
            let center = Point(
                x: corner.x + scale.factor * size.width.points / 2, y: corner.y + scale.factor * size.height.points / 2)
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
                // Each line on its own, known by its place among the text's lines.
                let (font, color) = (text.font.scaled(scale), value(text.color))
                return text.lines.enumerated().map { place, line in
                    .text(
                        Text(
                            identity: layer.identity.appending(.placed(kind: "line", place: place)),
                            string: line.string, font: font, color: color,
                            center: Point(
                                x: corner.x + scale.factor * line.center.x, y: corner.y + scale.factor * line.center.y),
                            size: line.size.scaled(scale), opacity: opacity))
                }
            case .line(let line):
                let space = Space(origin: corner, scale: scale, opacity: opacity)
                return [
                    .line(
                        Line(
                            identity: layer.identity,
                            drawing: line.drawing(at: moment, inputs, scale: scale.factor, place: space.point),
                            color: value(line.color), width: value(line.width).scaled(scale), cap: line.cap,
                            opacity: opacity))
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
