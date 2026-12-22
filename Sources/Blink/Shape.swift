/// What's drawn for one element: an outline, what it's painted with, and how big it is, each of them over time. Every
/// shape is this, painted or not.
public struct Drawn {
    public let outline: Animated<Outline>
    /// What it's painted with, the first at the back: a shape filled, then stroked, has two.
    public let coats: [Coat]
    public let size: ShapeSize

    /// The same at another size.
    func sized(_ size: ShapeSize) -> Drawn { Drawn(outline: outline, coats: coats, size: size) }

    /// One coat of paint, inside the outline or along its edge.
    public struct Coat {
        public let paint: Paint
        /// How the edge is drawn; none when it's the inside that's painted.
        public let stroke: Stroke?

        package init(_ paint: Paint, stroke: Stroke? = nil) { (self.paint, self.stroke) = (paint, stroke) }

        /// The coat on a part of what it's on, which shows the fractions of its edge the whole's come to on it.
        package func part(_ share: @escaping (Double) -> Double) -> Coat {
            guard let trim = stroke?.trim else { return self }
            return trimmed(from: trim.from.map(share), to: trim.to.map(share))
        }

        /// The same with only part of its edge showing; an inside as it is.
        func trimmed(from start: Animated<Double>, to end: Animated<Double>) -> Coat {
            Coat(paint, stroke: stroke.map { Stroke(width: $0.width, cap: $0.cap, trim: (start, end)) })
        }
    }

    /// An outline's edge, joined round: how wide it's drawn, its ends, and the fractions of it that show.
    public struct Stroke {
        public let width: Animated<Distance>
        public let cap: Line.Cap
        public let trim: (from: Animated<Double>, to: Animated<Double>)

        /// All of it, unless it's trimmed.
        init(
            width: Animated<Distance>, cap: Line.Cap, trim: (from: Animated<Double>, to: Animated<Double>) = (0, 1)
        ) { (self.width, self.cap, self.trim) = (width, cap, trim) }
    }
}

/// How big a shape is.
public enum ShapeSize {
    /// As much of the room it's offered as its extent says: all of it, or a size of its own, or on its way from one to
    /// the other.
    case extent(Animated<Extent>)
    /// This big, unless it's in a frame, which it fills: a path, as big as its view box.
    case ideal(Size)
    /// As big as its lines, which wrap to the room they're offered, in a frame too: a text.
    case text(Text)

    /// As big as the room it's offered.
    public static var filling: ShapeSize { .extent(.constant(.natural)) }

    public var extent: Animated<Extent> {
        switch self {
        case .extent(let extent): extent
        case .ideal(let size): .constant(Extent(size))
        case .text: .constant(.natural)
        }
    }

    /// How big it is behind something, in that thing's whole frame.
    package var behind: ShapeSize {
        if case .text = self { .filling } else { framed(width: .zero, height: .zero) }
    }

    /// How big it is in a frame: as big as the frame, on the sides the frame has.
    func framed(width: Distance?, height: Distance?) -> ShapeSize {
        guard case .ideal(let size) = self else { return self }
        if width != nil && height != nil { return .filling }
        return .extent(.constant(Extent(Size(width: width ?? size.width, height: height ?? size.height))))
    }
}

/// An element that's one outline, painted: a shape, what `fill` and `stroke` make of one, an `Image` or a `Video`.
public protocol Drawable: Element {
    /// The element as data, which layout reads. Written by Blink, not by shapes you make.
    var _drawn: Drawn { get }
    /// What's under a stroke given to it: all it's painted with, or nothing for a shape not painted yet. Written by Blink.
    var _under: [Drawn.Coat] { get }
    /// How wide a stroke is when it isn't said. Written by Blink.
    var _strokeWidth: Animated<Distance> { get }
    /// The video whose sound plays with it. Written by Blink.
    var _sound: VideoAsset? { get }
}

extension Drawable {
    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.shape(_drawn)).changed { $0.sound = _sound }] }
    public var _under: [Drawn.Coat] { _drawn.coats }
    public var _strokeWidth: Animated<Distance> { 1 }
    public var _sound: VideoAsset? { nil }

    /// Its outline drawn, as wide as given, joined round: over what it's painted with, or alone on a shape that isn't
    /// painted.
    public func stroke(
        _ color: some AnimatedConvertible<Color>, width: Animated<Distance>? = nil, cap: Line.Cap = .round
    ) -> Stroked { stroked(.color(color.animated), width: width, cap: cap) }
    public func stroke(_ color: Color, width: Animated<Distance>? = nil, cap: Line.Cap = .round) -> Stroked {
        stroked(.color(.constant(color)), width: width, cap: cap)
    }
    /// Its outline drawn in a gradient, whose ends are points of its frame.
    public func stroke(_ gradient: LinearGradient, width: Animated<Distance>? = nil, cap: Line.Cap = .round) -> Stroked
    { stroked(.gradient(gradient), width: width, cap: cap) }
    /// Its outline drawn in a picture, which covers all that's drawn, or is fitted into it.
    public func stroke(
        _ picture: some PictureAsset, contentMode: ContentMode = .fill, width: Animated<Distance>? = nil,
        cap: Line.Cap = .round
    ) -> Stroked { stroked(.picture(picture, contentMode), width: width, cap: cap) }

    private func stroked(_ paint: Paint, width: Animated<Distance>?, cap: Line.Cap) -> Stroked {
        let edge = Drawn.Coat(paint, stroke: .init(width: width ?? _strokeWidth, cap: cap))
        return Stroked(
            _drawn: Drawn(outline: _drawn.outline, coats: _under + [edge], size: _drawn.size), _sound: _sound)
    }
}

/// Geometry, as SwiftUI's `Shape` is: an outline that fills the frame it's given, with no paint of its own. Drawn
/// alone it's filled white; `fill` and `stroke` paint it; and it's what a pane of glass is put in. Blink's own are
/// `Rectangle`, `RoundedRectangle`, `Capsule`, `Circle`, `Path` and `Text`; one you make gives its outline in
/// `path(in:)`, as SwiftUI's do.
public protocol Shape: Drawable {
    /// Its outline in a frame this big, from the frame's top left.
    func path(in size: Size) -> Path
    /// The shape as data, which layout reads: its outline over time, which moves as any value does. One you make is its
    /// path. Written by Blink, not by shapes you make.
    var _outline: Animated<Outline> { get }
    /// How big it is. Written by Blink, not by shapes you make, which fill the room they're offered.
    var _size: ShapeSize { get }
}

extension Shape {
    public var _outline: Animated<Outline> { .constant(.path { self.path(in: $0) }) }
    public var _size: ShapeSize { .filling }
    public var _drawn: Drawn { Drawn(outline: _outline, coats: [.init(.color(.constant(.white)))], size: _size) }
    public var _under: [Drawn.Coat] { [] }

    /// The shape filled with a colour.
    public func fill(_ color: some AnimatedConvertible<Color>) -> Painted { painted(.color(color.animated)) }
    public func fill(_ color: Color) -> Painted { fill(Animated.constant(color)) }
    /// The shape filled with a gradient, whose ends are points of its frame.
    public func fill(_ gradient: LinearGradient) -> Painted { painted(.gradient(gradient)) }
    /// The shape filled with a picture, which covers its frame, or is fitted into it.
    public func fill(_ picture: some PictureAsset, contentMode: ContentMode = .fill) -> Painted {
        painted(.picture(picture, contentMode))
    }
    private func painted(_ paint: Paint) -> Painted {
        Painted(_drawn: Drawn(outline: _outline, coats: [.init(paint)], size: _size))
    }

    /// The shape at a size of its own, whatever room it's given.
    public func size(_ size: some AnimatedConvertible<Extent>) -> Sized {
        Sized(_outline: _outline, _size: .extent(size.animated))
    }
    public func size(_ size: some AnimatedConvertible<Size>) -> Sized {
        self.size(size.animated.mapLinearly { Extent($0) })
    }
    public func size(_ size: Size) -> Sized { self.size(Extent(size)) }
}

/// A shape at a size of its own: what `size` makes of one.
public struct Sized: Shape {
    public let _outline: Animated<Outline>
    public let _size: ShapeSize
    public func path(in size: Size) -> Path { _outline.value(at: .start, .none).path(in: size) }
}

/// A shape filled: what `fill` makes of one.
public struct Painted: Drawable {
    public let _drawn: Drawn

    /// Drawn at a size of its own, whatever room it's given.
    public func size(_ size: some AnimatedConvertible<Extent>) -> Painted {
        Painted(_drawn: _drawn.sized(.extent(size.animated)))
    }
    public func size(_ size: some AnimatedConvertible<Size>) -> Painted {
        self.size(size.animated.mapLinearly { Extent($0) })
    }
    public func size(_ size: Size) -> Painted { self.size(Extent(size)) }
}

/// A shape's outline drawn: what `stroke` makes of one. It can be drawn on.
public struct Stroked: Drawable {
    public let _drawn: Drawn
    public let _sound: VideoAsset?

    /// Drawn at a size of its own, whatever room it's given.
    public func size(_ size: some AnimatedConvertible<Extent>) -> Stroked {
        Stroked(_drawn: _drawn.sized(.extent(size.animated)), _sound: _sound)
    }
    public func size(_ size: some AnimatedConvertible<Size>) -> Stroked {
        self.size(size.animated.mapLinearly { Extent($0) })
    }
    public func size(_ size: Size) -> Stroked { self.size(Extent(size)) }

    /// Shows only part of its last stroke, from 0 at its start to 1 at its end, across all its subpaths, as SwiftUI's
    /// `trim` and After Effects' Trim Paths do: tracks from 0 to 1 draw it on.
    public func trim(from start: Animated<Double> = 0, to end: Animated<Double> = 1) -> Stroked {
        let last = _drawn.coats.count - 1
        let coats = _drawn.coats.enumerated().map { $0 == last ? $1.trimmed(from: start, to: end) : $1 }
        return Stroked(_drawn: Drawn(outline: _drawn.outline, coats: coats, size: _drawn.size), _sound: _sound)
    }
    public func trim(from start: Track<Double>, to end: Track<Double>) -> Stroked {
        trim(from: .track(start), to: .track(end))
    }
    public func trim(from start: Track<Double>) -> Stroked { trim(from: .track(start)) }
    public func trim(to end: Track<Double>) -> Stroked { trim(to: .track(end)) }
}

/// A shape on its way from one to another, as far as `progress` says: 0 is all the first, 1 all the second. What it is
/// between is how outlines blend.
public struct Morph: Shape {
    public let _outline: Animated<Outline>

    public init(from: some Shape, to: some Shape, progress: some AnimatedConvertible<Double>) {
        _outline = from._outline.blending(to: to._outline, by: progress.animated)
    }
    public init(from: some Shape, to: some Shape, progress: Double) {
        self.init(from: from, to: to, progress: Animated.constant(progress))
    }
    public func path(in size: Size) -> Path { _outline.value(at: .start, .none).path(in: size) }
}

/// A rectangle filling its frame.
public struct Rectangle: Shape {
    public init() {}
    public func path(in size: Size) -> Path { Path.rounded(size, radius: 0) }
    public var _outline: Animated<Outline> { .constant(.rect(cornerRadius: .zero)) }
}

/// A rectangle filling its frame, its corners rounded; a radius past half its shorter side rounds it no further.
public struct RoundedRectangle: Shape {
    public let cornerRadius: Animated<Distance>

    public init(cornerRadius: some AnimatedConvertible<Distance>) { self.cornerRadius = cornerRadius.animated }
    public init(cornerRadius: Distance) { self.init(cornerRadius: Animated.constant(cornerRadius)) }
    public func path(in size: Size) -> Path {
        Path.rounded(size, radius: cornerRadius.value(at: .start, .none).points)
    }
    public var _outline: Animated<Outline> { cornerRadius.mapLinearly { .rect(cornerRadius: $0) } }
}

/// A rectangle filling its frame, rounded at each end as far as it goes.
public struct Capsule: Shape {
    public init() {}
    public func path(in size: Size) -> Path { Path.rounded(size, radius: .greatestFiniteMagnitude) }
    public var _outline: Animated<Outline> {
        .constant(.rect(cornerRadius: Distance(clamping: .greatestFiniteMagnitude)))
    }
}

/// The biggest circle in its frame, in its middle.
public struct Circle: Shape {
    public init() {}
    public func path(in size: Size) -> Path {
        let side = min(size.width.points, size.height.points)
        return Path.rounded(Size(width: Distance(clamping: side), height: Distance(clamping: side)), radius: side / 2)
            .moved(x: (size.width.points - side) / 2, y: (size.height.points - side) / 2, in: size)
    }
    public var _outline: Animated<Outline> { .constant(.circle) }
}

/// A path is a shape: its data fitted into the frame it's given, whole and in the middle, as it's drawn.
extension Path {
    public func path(in size: Size) -> Path {
        let scale =
            viewBox.width > .zero && viewBox.height > .zero
            ? min(size.width.points / viewBox.width.points, size.height.points / viewBox.height.points) : 0
        let (x, y) = (
            (size.width.points - scale * viewBox.width.points) / 2,
            (size.height.points - scale * viewBox.height.points) / 2
        )
        func fitted(_ point: Point) -> Point { Point(x: x + scale * point.x, y: y + scale * point.y) }
        return Path(start: fitted(start), segments: segments.map { $0.map(fitted) }, in: size)
    }
}

extension Shape where Self == Rectangle {
    public static var rect: Rectangle { Rectangle() }
}

extension Shape where Self == RoundedRectangle {
    public static func rect(cornerRadius: some AnimatedConvertible<Distance>) -> RoundedRectangle {
        RoundedRectangle(cornerRadius: cornerRadius)
    }
    public static func rect(cornerRadius: Distance) -> RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius) }
}

extension Shape where Self == Capsule {
    public static var capsule: Capsule { Capsule() }
}

extension Shape where Self == Circle {
    public static var circle: Circle { Circle() }
}

extension Path {
    /// A rectangle from its top left, its corners rounded never past half its shorter side: each corner a quarter
    /// circle in a cubic.
    static func rounded(_ size: Size, radius: Double) -> Path {
        let (width, height) = (size.width.points, size.height.points)
        guard min(radius, width / 2, height / 2) > 0 else {
            return Path(
                start: Point(x: 0, y: 0),
                segments: [
                    .line(to: Point(x: width, y: 0)), .line(to: Point(x: width, y: height)),
                    .line(to: Point(x: 0, y: height)), .close,
                ], in: size)
        }
        return cornered(size, radius: radius)
    }

    /// The same with a curve at every corner, one of nothing where it's sharp, so any two are made of the same segments.
    static func cornered(_ size: Size, radius: Double) -> Path {
        let (width, height) = (size.width.points, size.height.points)
        let r = max(0, min(radius, width / 2, height / 2))
        let k = r * 0.552_284_75
        return Path(
            start: Point(x: r, y: 0),
            segments: [
                .line(to: Point(x: width - r, y: 0)),
                .cubic(
                    control1: Point(x: width - r + k, y: 0), control2: Point(x: width, y: r - k),
                    to: Point(x: width, y: r)),
                .line(to: Point(x: width, y: height - r)),
                .cubic(
                    control1: Point(x: width, y: height - r + k), control2: Point(x: width - r + k, y: height),
                    to: Point(x: width - r, y: height)),
                .line(to: Point(x: r, y: height)),
                .cubic(
                    control1: Point(x: r - k, y: height), control2: Point(x: 0, y: height - r + k),
                    to: Point(x: 0, y: height - r)),
                .line(to: Point(x: 0, y: r)),
                .cubic(control1: Point(x: 0, y: r - k), control2: Point(x: r - k, y: 0), to: Point(x: r, y: 0)),
                .close,
            ], in: size)
    }

    /// The same path moved, in a view box of a size.
    func moved(x: Double, y: Double, in size: Size) -> Path {
        func move(_ point: Point) -> Point { Point(x: point.x + x, y: point.y + y) }
        return Path(start: move(start), segments: segments.map { $0.map(move) }, in: size)
    }
}

extension Path.Segment {
    /// The segment with every point moved by a function.
    func map(_ transform: (Point) -> Point) -> Path.Segment {
        switch self {
        case .move(let to): .move(to: transform(to))
        case .line(let to): .line(to: transform(to))
        case .quadratic(let control, let to): .quadratic(control: transform(control), to: transform(to))
        case .cubic(let control1, let control2, let to):
            .cubic(control1: transform(control1), control2: transform(control2), to: transform(to))
        case .close: .close
        }
    }
}
