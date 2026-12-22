/// Geometry, as SwiftUI's `Shape` is: an outline that fills the frame it's given, with no paint of its own. Drawn
/// alone it's filled white, as a box is; `fill` and `stroke` paint it; and it's what a pane of glass is put in. Blink's
/// own are `Rectangle`, `RoundedRectangle`, `Capsule`, `Circle` and `Path`; one you make gives its outline in
/// `path(in:)`, as SwiftUI's do.
public protocol Shape: Element {
    /// Its outline in a frame this big, from the frame's top left.
    func path(in size: Size) -> Path
    /// The shape as data, which layout reads: its outline over time, which moves as any value does. One you make is its
    /// path. Written by Blink, not by shapes you make.
    var _outline: Animated<Outline> { get }
}

extension Shape {
    public var _outline: Animated<Outline> { .constant(.path { self.path(in: $0) }) }
    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.shape(_outline, .fill(.constant(.white))))] }

    /// The shape filled with a colour.
    public func fill(_ color: some AnimatedConvertible<Color>) -> Painted {
        Painted(outline: _outline, paint: .fill(color.animated))
    }
    public func fill(_ color: Color) -> Painted { fill(Animated.constant(color)) }
    /// The shape filled with a gradient, whose ends are points of its frame.
    public func fill(_ gradient: LinearGradient) -> Painted { Painted(outline: _outline, paint: .gradient(gradient)) }
    /// The shape's outline drawn, as wide as given.
    public func stroke(_ color: some AnimatedConvertible<Color>, width: Animated<Distance> = 1) -> Painted {
        Painted(
            outline: _outline,
            paint: .stroke(Paint.Stroke(color.animated, width: width)))
    }
    public func stroke(_ color: Color, width: Animated<Distance> = 1) -> Painted {
        stroke(Animated.constant(color), width: width)
    }
}

/// A shape painted: what `fill` and `stroke` make of one.
public struct Painted: Element {
    let outline: Animated<Outline>
    let paint: Paint

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.shape(outline, paint))] }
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
extension Path: Shape {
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
