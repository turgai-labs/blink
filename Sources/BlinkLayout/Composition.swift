@_exported public import Blink

/// How a renderer's text engine lays text in a font out: the lines it breaks it into, at each `\n` and, given a width, wherever a
/// line would be wider, each as big as the engine draws it. Only the engine that draws text knows, so a renderer gives
/// it to layout.
public struct Measure {
    let lines: (_ string: String, _ font: Font, _ width: Distance?) -> [Line]

    /// A line as the engine draws it: its text, without the spaces it broke at, how big it is, and where each of its
    /// characters is.
    public struct Line: Hashable {
        public let string: String
        public let size: Size
        /// How far down the line its baseline is, from its top: where the engine sets its letters.
        public let baseline: Distance
        /// How far from the line's left each of its characters starts, then where the last one ends: one more than it
        /// has characters.
        public let offsets: [Double]

        public init(_ string: String, size: Size, baseline: Distance, offsets: [Double]) {
            precondition(offsets.count == string.count + 1, "a line has an offset for each character, and its end")
            (self.string, self.size, self.baseline, self.offsets) = (string, size, baseline, offsets)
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
            scene.nodes, in: scene.size, under: .scene, in: nil, timing: .scene, font: .system(size: 17), measure,
            &tree)
        layers = placed.map { $0.positioned(in: &tree) }
    }

    /// The scene's sounds: each video with sound that isn't muted, on its own time.
    public var sounds: [Sound] {
        func found(in layers: [Layer], local: @escaping (Moment) -> Moment?) -> [Sound] {
            layers.flatMap { layer -> [Sound] in
                // Its own moment at a moment of the scene's, through its windows and every one above it.
                let own: (Moment) -> Moment? =
                    layer.windows.isEmpty ? local : { scene in local(scene).flatMap { layer.moment(at: $0) } }
                switch layer.content {
                case .video(let video) where video.video.asset.hasSound && !video.video.isMuted:
                    return [Sound(identity: layer.identity, video: video.video, local: own)]
                default: return found(in: layer.sublayers, local: own)
                }
            }
        }
        return found(in: layers) { $0 }
    }

    /// A video's sound in a scene: which moment of its clip plays, and how loud, at each moment of the scene it plays.
    public struct Sound {
        public let identity: Identity
        public let video: Blink.Video
        /// The video's layer's own moment at a moment of the scene, while it's in the scene.
        let local: (Moment) -> Moment?

        public var asset: VideoAsset { video.asset }

        /// What plays at a moment of the scene; nothing while the video isn't in it.
        public func playing(at moment: Moment, _ inputs: Inputs = .none) -> (
            moment: Blink.Video.Moment, volume: Volume
        )? {
            local(moment).map { (video.moment(at: $0, inputs), video.volume.value(at: $0, inputs)) }
        }
    }

    /// The scene at a frame, ready to draw.
    public func picture(at frame: Frame, _ inputs: Inputs = .none) -> Picture {
        picture(at: scene.rate.moment(of: frame), inputs)
    }

    /// The scene at any moment, on a frame or between frames, ready to draw.
    public func picture(at moment: Moment, _ inputs: Inputs = .none) -> Picture {
        Picture(
            size: scene.size, background: scene.background,
            items: Picture.items(layers, at: moment, scene: moment, inputs, in: .scene))
    }
}

/// An element laid out: where its anchor is and how big its frame is, how scaled and how opaque, over time. What
/// renderers read: a box fills its frame, a line of text sits in the middle of it, and a group's layers are placed
/// in it, from its top left.
public struct Layer {
    public let identity: Identity
    public let content: Content
    /// Where its anchor is, in the space of what holds it: a group's, from its frame's top left, or the scene's.
    public let position: Course<Point>
    /// The point of its own its position is, and that it scales and turns around, as After Effects' Anchor Point: a
    /// point of its frame, or for a camera, the point it's on.
    public let anchor: Course<Point>
    public let size: Animated<Size>
    public let scale: Animated<Scale>
    /// How far it's turned around its anchor.
    public let rotation: Animated<Angle>
    public let opacity: Animated<Opacity>
    /// What's done to its picture once it's drawn, in order: all of it, as scaled, turned and opaque as it is.
    public internal(set) var filters: [Blink.Filter]
    /// How its own time is read from the time of what holds it, as Core Animation's timing is of a layer's: each
    /// window read through the next, the first nearest it. Everything it is and holds is on that time, and it shows
    /// only while every window does. None when its time is its holder's.
    public internal(set) var windows: [Run.Window]

    /// Its own moment at a moment of what holds it; none while it isn't showing.
    public func moment(at holder: Moment, _ inputs: Inputs = .none) -> Moment? {
        windows.reversed().reduce(holder) { moment, window in moment.flatMap { window.moment(at: $0, inputs) } }
    }

    public enum Content {
        case box(Box)
        case text(Text)
        case line(Line)
        case shape(Shape)
        case image(Image)
        case video(Video)
        case group([Layer])
        /// Layers showing only through others: where the mask's layers are opaque, and as opaque as they are.
        case masked([Layer], mask: [Layer])
    }

    /// The layers this one holds, as Core Animation's `sublayers`: a group's, a run's, and a mask's with what it
    /// masks. The one place that knows which contents hold layers.
    public var sublayers: [Layer] {
        switch content {
        case .group(let layers): layers
        case .masked(let layers, let mask): layers + mask
        case .box, .text, .line, .shape, .image, .video: []
        }
    }

    /// A path fitted into the frame, filled or stroked: its view box scaled to fit the frame, whole and in the middle.
    public struct Shape {
        /// In the frame's space.
        public let path: Path
        public let paint: Blink.Path.Paint

        init(_ path: Blink.Path) {
            let (box, size) = (path.viewBox, path.size)
            let scale =
                box.width > .zero && box.height > .zero
                ? min(size.width.points / box.width.points, size.height.points / box.height.points) : 0
            let (x, y) = (
                (size.width.points - scale * box.width.points) / 2, (size.height.points - scale * box.height.points) / 2
            )
            self.path = Path(start: path.start, segments: path.segments).map {
                Point(x: x + scale * $0.x, y: y + scale * $0.y)
            }
            paint = path.paint
        }
    }

    /// A picture in the frame: where it's drawn, fitted into the frame or filling it, in the middle.
    public struct Image {
        public let asset: ImageAsset
        /// Where its picture's top left is in the frame, and how big it's drawn.
        public let origin: Point
        public let size: Size

        init(_ image: Blink.Image) { (asset, origin, size) = (image.asset, image.drawn.origin, image.drawn.size) }
    }

    /// A video in the frame: where its picture is drawn, and how it plays.
    public struct Video {
        public let video: Blink.Video
        /// Where its picture's top left is in the frame, and how big it's drawn.
        public let origin: Point
        public let size: Size

        init(_ video: Blink.Video) { (self.video, origin, size) = (video, video.drawn.origin, video.drawn.size) }
    }

    /// A rounded rectangle filling the frame.
    public struct Box {
        /// Drawn never past half the shorter side.
        public let radius: Animated<Distance>
        public let paint: Blink.Box.Paint
    }

    /// Text in its frame, which is as big as its lines: each line where layout put it.
    public struct Text {
        public let string: String
        public let font: Font
        public let color: Animated<Color>
        public let lines: [Line]
        /// How it shows, piece by piece, and how much of it shows; all of it when it isn't revealed.
        public let reveal: (unit: Blink.Text.Unit, fraction: Animated<Double>)?

        /// A line of the text: its middle, in the text's frame, how big it is, and where its characters are.
        public struct Line: Hashable {
            public let string: String
            public let center: Point
            public let size: Size
            /// How far down the line its baseline is, from its top.
            public let baseline: Distance
            /// How far from the line's left each character starts, then where the last ends.
            public let offsets: [Double]
        }

        /// A piece of the text drawn on its own: a line, or a word or character of one when the text is revealed by
        /// them, where the renderer's engine set it.
        public struct Piece: Hashable {
            public let string: String
            /// What it is among the text's pieces: a line, or a word or character of one.
            public let steps: [Identity.Step]
            /// Its place among the pieces, from the first: the order they're revealed in.
            public let place: Int
            public let center: Point
            public let size: Size
            public let baseline: Distance
        }

        /// Where each of its characters is in its frame, line after line, without the spaces lines broke at.
        public var characters: [Rect] {
            lines.flatMap { line in
                let (left, top) = (
                    line.center.x - line.size.width.points / 2, line.center.y - line.size.height.points / 2
                )
                return zip(line.offsets, line.offsets.dropFirst()).map { start, end in
                    Rect(
                        origin: Point(x: left + start, y: top),
                        size: Size(width: Distance(clamping: end - start), height: line.size.height))
                }
            }
        }

        /// The pieces it's drawn in: its lines, or their words or characters when it's revealed by them. Spaces aren't
        /// pieces: there's nothing of them to show.
        public var pieces: [Piece] {
            var place = 0
            return lines.enumerated().flatMap { index, line -> [Piece] in
                let unit = reveal?.unit ?? .lines
                let lineStep = Identity.Step.placed(kind: "line", place: index)
                guard unit != .lines else {
                    defer { place += 1 }
                    return [
                        Piece(
                            string: line.string, steps: [lineStep], place: place, center: line.center, size: line.size,
                            baseline: line.baseline)
                    ]
                }
                let characters = Array(line.string)
                // Each unit as the range of characters it spans.
                var ranges: [Range<Int>] = []
                for (index, character) in characters.enumerated() where !character.isWhitespace {
                    if unit == .words, let last = ranges.last, last.upperBound == index {
                        ranges[ranges.count - 1] = last.lowerBound..<(index + 1)
                    } else {
                        ranges.append(index..<(index + 1))
                    }
                }
                let left = line.center.x - line.size.width.points / 2
                return ranges.enumerated().map { number, range in
                    defer { place += 1 }
                    let (start, end) = (line.offsets[range.lowerBound], line.offsets[range.upperBound])
                    return Piece(
                        string: String(characters[range]),
                        steps: [lineStep, .placed(kind: unit == .words ? "word" : "character", place: number)],
                        place: place, center: Point(x: left + (start + end) / 2, y: line.center.y),
                        size: Size(width: Distance(clamping: end - start), height: line.size.height),
                        baseline: line.baseline)
                }
            }
        }

        /// How opaque a piece is while a fraction of the text shows: each piece fades in, in turn, as its share of the
        /// fraction passes.
        public static func opacity(ofPieceAt place: Int, of count: Int, showing fraction: Double) -> Opacity {
            guard count > 0, fraction.isFinite else { return .solid }
            return Opacity(clamping: fraction * Double(count) - Double(place))
        }
    }
}

extension Layer.Box {
    init(_ box: Blink.Box) { (radius, paint) = (box.radius, box.paint) }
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
        case shape(Shape)
        case image(Image)
        case video(Video)
        /// Items showing only through others.
        case masked(Masked)
        /// Items drawn as one picture, with a filter on it.
        case filtered(Filtered)

        public var identity: Identity {
            switch self {
            case .box(let box): box.identity
            case .text(let text): text.identity
            case .line(let line): line.identity
            case .shape(let shape): shape.identity
            case .image(let image): image.identity
            case .video(let video): video.identity
            case .masked(let masked): masked.identity
            case .filtered(let filtered): filtered.identity
            }
        }

        /// The items it holds, as a layer's `sublayers`: a masked item's and its mask's, and a filtered item's. The
        /// one place that knows which items hold others.
        public var subitems: [Item] {
            switch self {
            case .masked(let masked): masked.items + masked.mask
            case .filtered(let filtered): filtered.items
            case .box, .text, .line, .shape, .image, .video: []
            }
        }
    }

    public struct Box: Hashable {
        public let identity: Identity
        public let center: Point
        public let size: Size
        /// How far it's turned around its centre.
        public let rotation: Angle
        public let radius: Distance
        public let paint: Paint
        public let opacity: Opacity
    }

    public enum Paint: Hashable {
        case fill(Color)
        case gradient(Gradient)
        case stroke(Color, width: Distance)
    }

    /// A gradient at a moment: its colours where they are along it, from one point of the box to another.
    public struct Gradient: Hashable {
        public struct Stop: Hashable {
            public let color: Color
            public let location: Double
        }

        public let stops: [Stop]
        public let start: Anchor
        public let end: Anchor
    }

    /// Something done to items' picture once they're drawn, at a moment and as big as they're drawn: softened, or a
    /// soft copy of their shape in a colour behind them. A radius is a Gaussian blur's standard deviation.
    public enum Filter: Hashable {
        case blur(radius: Distance)
        case shadow(color: Color, radius: Distance, offset: Point)
    }

    /// Items drawn as one picture, with a filter on it.
    public struct Filtered {
        public let identity: Identity
        public let items: [Item]
        public let filter: Filter
    }

    /// A video's picture at a moment, where it's drawn in the scene, and which moment of the clip shows.
    public struct Video {
        public let identity: Identity
        public let asset: VideoAsset
        public let moment: Blink.Video.Moment
        public let center: Point
        public let size: Size
        public let rotation: Angle
        public let opacity: Opacity
    }

    /// Every item it shows, each followed by the items it holds.
    public var everyItem: [Item] {
        func every(_ items: [Item]) -> [Item] { items.flatMap { [$0] + every($0.subitems) } }
        return every(items)
    }

    /// Items showing only where the mask's items are opaque, and as opaque as they are.
    public struct Masked {
        public let identity: Identity
        public let items: [Item]
        public let mask: [Item]
    }

    /// A picture, where it's drawn in the scene: its middle, how big, how far it's turned around its middle.
    public struct Image {
        public let identity: Identity
        public let asset: ImageAsset
        public let center: Point
        public let size: Size
        public let rotation: Angle
        public let opacity: Opacity
    }

    /// A shape, its path where it is in the scene.
    public struct Shape {
        public let identity: Identity
        public let path: Layer.Path
        public let paint: Paint
        public let opacity: Opacity

        public enum Paint: Hashable {
            case fill(Color)
            /// Its outline, the part of it from one fraction of its length to another showing.
            case stroke(Color, width: Distance, cap: Blink.Line.Cap, from: Double, to: Double)
        }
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
        /// How far down it its baseline is, from its top: where the engine that measured it sets its letters.
        public let baseline: Distance
        /// How far it's turned around its middle.
        public let rotation: Angle
        public let opacity: Opacity
    }

    /// The space a layer's values are in: where its origin is in the scene, how much it's scaled and turned, how
    /// opaque. A layer's own space is its holder's moved to its frame's top left, scaled and turned around its anchor.
    struct Space {
        let origin: Point
        let scale: Scale
        let rotation: Angle
        let opacity: Opacity

        static var scene: Self { Space(origin: .zero, scale: .none, rotation: .zero, opacity: .solid) }

        func point(_ local: Point) -> Point {
            let (x, y) = (scale.factor * local.x, scale.factor * local.y)
            return Point(
                x: origin.x + rotation.cosine * x - rotation.sine * y,
                y: origin.y + rotation.sine * x + rotation.cosine * y)
        }

        /// The space of a layer in this one: its anchor at a point, turned and scaled around it, as opaque as it is.
        func inside(
            at position: Point, anchor: Point, scale layerScale: Scale, rotation layerRotation: Angle,
            opacity layerOpacity: Opacity
        ) -> Space {
            let turned = Angle.radians(rotation.radians + layerRotation.radians)
            let (x, y) = (-layerScale.factor * anchor.x, -layerScale.factor * anchor.y)
            let corner = Point(
                x: position.x + layerRotation.cosine * x - layerRotation.sine * y,
                y: position.y + layerRotation.sine * x + layerRotation.cosine * y)
            return Space(
                origin: point(corner), scale: scale * layerScale, rotation: turned, opacity: opacity * layerOpacity)
        }
    }

    /// Layers' items at a moment of their own time, which is a moment of the scene's.
    static func items(_ layers: [Layer], at moment: Moment, scene: Moment, _ inputs: Inputs, in space: Space) -> [Item]
    {
        layers.flatMap { layer -> [Item] in
            // Everything it is and holds is at its own moment; while it isn't showing, there's nothing.
            guard let moment = layer.moment(at: moment, inputs) else { return [] }
            func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
            // Its last filter is on the picture of all it is with the filters before it.
            if let filter = layer.filters.last {
                var held = layer
                held.filters.removeLast()
                // Already at its own moment.
                held.windows = []
                // As big as the layer is drawn, as its radius and what's in it are.
                let scale = space.scale * value(layer.scale)
                let resolved: Filter =
                    switch filter {
                    case .blur(let radius): .blur(radius: value(radius).scaled(scale))
                    case .shadow(let color, let radius, let offset):
                        .shadow(
                            color: value(color), radius: value(radius).scaled(scale),
                            offset: Point(x: offset.x * scale.factor, y: offset.y * scale.factor))
                    }
                return [
                    .filtered(
                        Filtered(
                            identity: layer.identity.appending(.filter(held.filters.count)),
                            items: items([held], at: moment, scene: scene, inputs, in: space), filter: resolved))
                ]
            }
            let size = value(layer.size)
            let inner = space.inside(
                at: layer.position.value(own: moment, scene: scene, inputs),
                anchor: layer.anchor.value(own: moment, scene: scene, inputs),
                scale: value(layer.scale), rotation: value(layer.rotation), opacity: value(layer.opacity))
            let (scale, opacity, rotation) = (inner.scale, inner.opacity, inner.rotation)
            let center = inner.point(Point(x: size.width.points / 2, y: size.height.points / 2))
            switch layer.content {
            case .box(let box):
                let shorter = min(size.width.points, size.height.points)
                let paint: Paint =
                    switch box.paint {
                    case .fill(let color): .fill(value(color))
                    case .gradient(let gradient):
                        .gradient(
                            Gradient(
                                stops: gradient.stops.map {
                                    Gradient.Stop(color: value($0.color), location: $0.location)
                                },
                                start: gradient.start, end: gradient.end))
                    case .stroke(let color, let width): .stroke(value(color), width: value(width).scaled(scale))
                    }
                return [
                    .box(
                        Box(
                            identity: layer.identity, center: center, size: size.scaled(scale), rotation: rotation,
                            radius: Distance(clamping: min(value(box.radius).points, shorter / 2)).scaled(scale),
                            paint: paint, opacity: opacity))
                ]
            case .text(let text):
                // Each piece on its own, known by its place among the text's pieces.
                let (font, color) = (text.font.scaled(scale), value(text.color))
                let pieces = text.pieces
                let shown = text.reveal.map { value($0.fraction) }
                return pieces.map { piece in
                    .text(
                        Text(
                            identity: piece.steps.reduce(layer.identity) { $0.appending($1) }, string: piece.string,
                            font: font,
                            color: color, center: inner.point(piece.center), size: piece.size.scaled(scale),
                            baseline: piece.baseline.scaled(scale), rotation: rotation,
                            opacity: shown.map {
                                opacity * Layer.Text.opacity(ofPieceAt: piece.place, of: pieces.count, showing: $0)
                            } ?? opacity))
                }
            case .line(let line):
                return [
                    .line(
                        Line(
                            identity: layer.identity,
                            drawing: line.drawing(
                                at: moment, scene: scene, inputs, scale: scale.factor, place: inner.point),
                            color: value(line.color), width: value(line.width).scaled(scale), cap: line.cap,
                            opacity: opacity))
                ]
            case .shape(let shape):
                let paint: Shape.Paint =
                    switch shape.paint {
                    case .fill(let color): .fill(value(color))
                    case .stroke(let stroke):
                        {
                            func clamped(_ fraction: Double) -> Double {
                                fraction.isFinite ? min(1, max(0, fraction)) : 0
                            }
                            let (from, to) = (clamped(value(stroke.trim.from)), clamped(value(stroke.trim.to)))
                            return .stroke(
                                value(stroke.color), width: value(stroke.width).scaled(scale), cap: stroke.cap,
                                from: min(from, to), to: max(from, to))
                        }()
                    }
                return [
                    .shape(
                        Shape(
                            identity: layer.identity, path: shape.path.map(inner.point), paint: paint, opacity: opacity)
                    )
                ]
            case .image(let image):
                return [
                    .image(
                        Image(
                            identity: layer.identity, asset: image.asset,
                            center: inner.point(
                                Point(
                                    x: image.origin.x + image.size.width.points / 2,
                                    y: image.origin.y + image.size.height.points / 2)),
                            size: image.size.scaled(scale), rotation: rotation, opacity: opacity))
                ]
            case .video(let video):
                return [
                    .video(
                        Video(
                            identity: layer.identity, asset: video.video.asset,
                            moment: video.video.moment(at: moment, inputs),
                            center: inner.point(
                                Point(
                                    x: video.origin.x + video.size.width.points / 2,
                                    y: video.origin.y + video.size.height.points / 2)),
                            size: video.size.scaled(scale), rotation: rotation, opacity: opacity))
                ]
            case .group(let layers):
                return items(layers, at: moment, scene: scene, inputs, in: inner)
            case .masked(let layers, let mask):
                // The mask's own opacity is all it shows through: what it's over is as opaque as it is already.
                let masking = Space(origin: inner.origin, scale: inner.scale, rotation: inner.rotation, opacity: .solid)
                return [
                    .masked(
                        Masked(
                            identity: layer.identity,
                            items: items(layers, at: moment, scene: scene, inputs, in: inner),
                            mask: items(mask, at: moment, scene: scene, inputs, in: masking)))
                ]
            }
        }
    }
}

extension Composition {
    /// Every layer, those inside others too.
    public var everyLayer: [Layer] {
        func every(in layers: [Layer]) -> [Layer] { layers.flatMap { [$0] + every(in: $0.sublayers) } }
        return every(in: layers)
    }

    /// The video files the scene plays, each once.
    public var videos: Set<VideoAsset> {
        Set(everyLayer.compactMap { if case .video(let video) = $0.content { video.video.asset } else { nil } })
    }

    /// The picture files the scene draws, each once.
    public var images: Set<ImageAsset> {
        Set(everyLayer.compactMap { if case .image(let image) = $0.content { image.asset } else { nil } })
    }

    /// The typefaces of our own the scene's text is in, each once: what an output has to have before it draws.
    public var typefaces: Set<Typeface> {
        Set(
            everyLayer.compactMap {
                if case .text(let text) = $0.content, case .typeface(let face) = text.font.face { face } else { nil }
            })
    }
}
