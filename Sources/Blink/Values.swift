/// A position, in the scene's points, from its top left.
public struct Point: Hashable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) { (self.x, self.y) = (x, y) }
    public static var zero: Self { Point(x: 0, y: 0) }
}

/// A distance in the scene's points: a radius, a line's width, a font's size. Never negative.
public struct Distance: Hashable, Comparable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, Sendable {
    public let points: Double

    /// A distance, if `points` is finite and not negative.
    public init?(points: Double) {
        guard points.isFinite, points >= 0 else { return nil }
        self.points = points
    }
    /// A distance, with anything below zero taken as zero: what a move that overshoots below zero means.
    public init(clamping points: Double) { self.points = points.isFinite ? max(0, points) : 0 }
    public init(floatLiteral points: Double) {
        precondition(points >= 0, "a distance is never negative")
        self.points = points
    }
    public init(integerLiteral points: Int) { self.init(floatLiteral: Double(points)) }

    public static var zero: Self { Distance(clamping: 0) }
    public static func < (a: Distance, b: Distance) -> Bool { a.points < b.points }
    public func scaled(_ scale: Scale) -> Distance { Distance(clamping: points * scale.factor) }
}

/// A width and a height.
public struct Size: Hashable, Sendable {
    public let width: Distance
    public let height: Distance

    public init(width: Distance, height: Distance) { (self.width, self.height) = (width, height) }
    public static var zero: Self { Size(width: .zero, height: .zero) }
    /// The full HD frame, 1920 × 1080.
    public static var hd1080: Self { Size(width: 1920, height: 1080) }
    public func scaled(_ scale: Scale) -> Size { Size(width: width.scaled(scale), height: height.scaled(scale)) }
}

/// How much a group enlarges what it holds: 1 keeps it, 0 shrinks it to nothing. Never negative.
public struct Scale: Hashable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, Sendable {
    public let factor: Double

    public init(clamping factor: Double) { self.factor = factor.isFinite ? max(0, factor) : 0 }
    public init(floatLiteral factor: Double) {
        precondition(factor >= 0, "a scale is never negative")
        self.factor = factor
    }
    public init(integerLiteral factor: Int) { self.init(floatLiteral: Double(factor)) }

    public static var none: Self { Scale(clamping: 1) }
    public static func * (a: Scale, b: Scale) -> Scale { Scale(clamping: a.factor * b.factor) }
}

/// How far something is turned, as SwiftUI's `Angle`: clockwise in a scene, whose y grows downwards. Any number of
/// whole turns: `.degrees(720)` spins twice.
public struct Angle: Hashable, Sendable {
    public let radians: Double

    private init(radians: Double) { self.radians = radians.isFinite ? radians : 0 }

    public static func radians(_ radians: Double) -> Angle { Angle(radians: radians) }
    public static func degrees(_ degrees: Double) -> Angle { Angle(radians: degrees * .pi / 180) }
    public static var zero: Self { Angle(radians: 0) }
    /// The way a direction points, turned from the x axis towards the y axis: down, on a screen.
    public static func towards(x: Double, y: Double) -> Angle { Angle(radians: Math.atan2(y, x)) }

    public var degrees: Double { radians * 180 / .pi }
    public var cosine: Double { Math.cos(radians) }
    public var sine: Double { Math.sin(radians) }
}

/// How opaque something is, from 0 (unseen) to 1 (solid).
public struct Opacity: Hashable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral, Sendable {
    public let value: Double

    /// An opacity, with anything outside 0...1 brought to its nearest end.
    public init(clamping value: Double) { self.value = value.isFinite ? min(1, max(0, value)) : 0 }
    public init(floatLiteral value: Double) {
        precondition((0...1).contains(value), "an opacity is between 0 and 1")
        self.value = value
    }
    public init(integerLiteral value: Int) { self.init(floatLiteral: Double(value)) }

    public static var solid: Self { Opacity(clamping: 1) }
    public static var unseen: Self { Opacity(clamping: 0) }
    public static func * (a: Opacity, b: Opacity) -> Opacity { Opacity(clamping: a.value * b.value) }
}

/// A colour in Display P3, which holds more vivid colours than sRGB. Components are gamma-encoded and inside P3.
public struct Color: Hashable, Sendable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Opacity

    public init(displayP3 red: Double, _ green: Double, _ blue: Double, alpha: Opacity = .solid) {
        func channel(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
        (self.red, self.green, self.blue, self.alpha) = (channel(red), channel(green), channel(blue), alpha)
    }

    /// An sRGB colour as the same colour in Display P3: the same colour, not the same numbers.
    public init(sRGB red: Double, _ green: Double, _ blue: Double, alpha: Opacity = .solid) {
        let p3 = ColorSpace.sRGBToP3(ColorSpace.decode(red), ColorSpace.decode(green), ColorSpace.decode(blue))
        self.init(
            displayP3: ColorSpace.encode(p3.red), ColorSpace.encode(p3.green), ColorSpace.encode(p3.blue), alpha: alpha)
    }

    /// An sRGB colour written as hex, `0x2864e8`.
    public init(sRGB hex: UInt32, alpha: Opacity = .solid) {
        self.init(
            sRGB: Double(hex >> 16 & 255) / 255, Double(hex >> 8 & 255) / 255, Double(hex & 255) / 255, alpha: alpha)
    }

    /// The same colour in sRGB. A component falls outside 0...1 when the colour is more vivid than sRGB can show.
    public var sRGB: ColorSpace.Components {
        let s = ColorSpace.p3ToSRGB(ColorSpace.decode(red), ColorSpace.decode(green), ColorSpace.decode(blue))
        return ColorSpace.Components(
            red: ColorSpace.encode(s.red), green: ColorSpace.encode(s.green), blue: ColorSpace.encode(s.blue))
    }

    public func with(alpha: Opacity) -> Color { Color(displayP3: red, green, blue, alpha: alpha) }

    public static var white: Self { Color(displayP3: 1, 1, 1) }
    public static var black: Self { Color(displayP3: 0, 0, 0) }
}

/// sRGB and Display P3 share a transfer curve and a white point; only their primaries differ.
public enum ColorSpace {
    public struct Components: Hashable {
        public let red: Double
        public let green: Double
        public let blue: Double

        public init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }
    }

    /// A stored component, sRGB's or P3's, as linear light: the two share their curve.
    public static func decode(_ c: Double) -> Double {
        let a = Swift.abs(c)
        return (a <= 0.04045 ? a / 12.92 : Math.pow((a + 0.055) / 1.055, 2.4)) * (c < 0 ? -1 : 1)
    }
    /// Linear light as a stored component.
    public static func encode(_ c: Double) -> Double {
        let a = Swift.abs(c)
        return (a <= 0.003_130_8 ? a * 12.92 : 1.055 * Math.pow(a, 1 / 2.4) - 0.055) * (c < 0 ? -1 : 1)
    }
    /// How much each of three components gives another.
    public typealias Weights = InlineArray<3, Double>
    /// sRGB's linear components as Display P3's: a row of weights for each P3 channel.
    public static let sRGBToP3: InlineArray<3, Weights> = [
        [0.822_462_1, 0.177_538_0, 0], [0.033_194_1, 0.966_805_8, 0], [0.017_082_7, 0.072_397_4, 0.910_519_9],
    ]
    /// Display P3's linear components as sRGB's: a row of weights for each sRGB channel.
    public static let p3ToSRGB: InlineArray<3, Weights> = [
        [1.224_940_1, -0.224_940_4, 0], [-0.042_056_9, 1.042_057_1, 0], [-0.019_637_6, -0.078_636_1, 1.098_273_5],
    ]
    /// How much each of Display P3's linear components gives its lightness.
    public static let p3Lightness: Weights = [0.228_974_6, 0.691_738_5, 0.079_286_9]

    static func sRGBToP3(_ r: Double, _ g: Double, _ b: Double) -> Components { times(sRGBToP3, r, g, b) }
    static func p3ToSRGB(_ r: Double, _ g: Double, _ b: Double) -> Components { times(p3ToSRGB, r, g, b) }
    private static func times(
        _ rows: InlineArray<3, Weights>, _ r: Double, _ g: Double, _ b: Double
    ) -> Components {
        func sum(_ row: Int) -> Double { rows[row][0] * r + rows[row][1] * g + rows[row][2] * b }
        return Components(red: sum(0), green: sum(1), blue: sum(2))
    }
}

/// Which point of an element's frame sits at its position: a fraction across and down it, 0...1 each way.
public struct Anchor: Hashable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        func fraction(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0.5 }
        (self.x, self.y) = (fraction(x), fraction(y))
    }

    public static var center: Self { Anchor(x: 0.5, y: 0.5) }
    public static var leading: Self { Anchor(x: 0, y: 0.5) }
    public static var trailing: Self { Anchor(x: 1, y: 0.5) }
    public static var top: Self { Anchor(x: 0.5, y: 0) }
    public static var bottom: Self { Anchor(x: 0.5, y: 1) }
    public static var topLeading: Self { Anchor(x: 0, y: 0) }
    public static var topTrailing: Self { Anchor(x: 1, y: 0) }
    public static var bottomLeading: Self { Anchor(x: 0, y: 1) }
    public static var bottomTrailing: Self { Anchor(x: 1, y: 1) }
}

/// Room around an element, inside its frame: what its background covers beyond it.
public struct Insets: Hashable, Sendable {
    public let top: Distance
    public let leading: Distance
    public let bottom: Distance
    public let trailing: Distance

    public init(top: Distance, leading: Distance, bottom: Distance, trailing: Distance) {
        (self.top, self.leading, self.bottom, self.trailing) = (top, leading, bottom, trailing)
    }
    public init(_ all: Distance) { self.init(top: all, leading: all, bottom: all, trailing: all) }
    public init(horizontal: Distance, vertical: Distance) {
        self.init(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal)
    }

    public static var zero: Self { Insets(.zero) }
    public var width: Distance { Distance(clamping: leading.points + trailing.points) }
    public var height: Distance { Distance(clamping: top.points + bottom.points) }
}

/// Where an element is: a sum of points, each weighted. A point can be its place in layout, a point in what holds it, a
/// point in the scene, or where another element is; layout works each out. `.inLayout` is its place, `.point` a point,
/// and a sum moves from one to another, or between them: `.between(.inLayout, .place(of: "object")) + .offset(y: -240)`
/// is halfway from its place to the object's, lifted.
public struct Placement: Hashable, Sendable {
    /// A point layout works out.
    public enum Reference: Hashable, Sendable {
        /// Its place in layout.
        case slot
        /// Where the element of that name is, or a point of its frame: one of its sides, corners or its middle.
        case place(of: String, at: Anchor?)
        /// A point of one character of the text of that name, as the renderer's engine set it: a side, a corner or its
        /// middle. Characters count from 0, line after line, without the spaces lines broke at.
        case character(Int, of: String, at: Anchor)
        /// Its own width, across.
        case width
        /// Its own height, down.
        case height
    }

    /// Points of the scene, summed: how much of them altogether, and the sum of each times how much of it.
    public struct InScene: Hashable, Sendable {
        public let weight: Double
        public let sum: Point

        static var none: Self { InScene(weight: 0, sum: .zero) }
    }

    /// A point in the space of what holds it, added to the rest.
    public let offset: Point
    public let scene: InScene
    /// How much of each point layout works out, summed.
    public let weights: [Reference: Double]

    init(offset: Point, scene: InScene, weights: [Reference: Double]) {
        (self.offset, self.scene) = (offset, scene)
        self.weights = weights.isEmpty ? weights : weights.filter { $0.value.isFinite && $0.value != 0 }
    }
    public init(_ weights: [Reference: Double]) { self.init(offset: .zero, scene: .none, weights: weights) }
    /// Exactly at a point in what holds it.
    public init(_ point: Point) { self.init(offset: point, scene: .none, weights: [:]) }

    public static var inLayout: Self { Placement([.slot: 1]) }
    public static func point(x: Double, y: Double) -> Placement { Placement(Point(x: x, y: y)) }
    /// A point in the scene, whatever holds the element.
    public static func scene(x: Double, y: Double) -> Placement {
        Placement(offset: .zero, scene: InScene(weight: 1, sum: Point(x: x, y: y)), weights: [:])
    }
    /// Where the element of that name is.
    public static func place(of name: String) -> Placement { Placement([.place(of: name, at: nil): 1]) }
    /// A point of the frame of the element of that name: a side, a corner, its middle.
    public static func place(of name: String, at anchor: Anchor) -> Placement {
        Placement([.place(of: name, at: anchor): 1])
    }
    /// A point of one character of the text of that name: its middle unless said.
    public static func place(of name: String, character: Int, at anchor: Anchor = .center) -> Placement {
        Placement([.character(character, of: name, at: anchor): 1])
    }
    /// A shift, to add to a placement.
    public static func offset(x: Double = 0, y: Double = 0) -> Placement { .point(x: x, y: y) }
    /// A shift by so many of its own widths and heights, to add to a placement.
    public static func offset(widths: Double = 0, heights: Double = 0) -> Placement {
        Placement([.width: widths, .height: heights])
    }

    public static func + (a: Placement, b: Placement) -> Placement {
        combined(a, 1, b, 1)
    }
    /// So much of one and so much of another, summed.
    static func combined(_ a: Placement, _ m: Double, _ b: Placement, _ n: Double) -> Placement {
        func sum(_ p: Point, _ q: Point) -> Point { Point(x: p.x * m + q.x * n, y: p.y * m + q.y * n) }
        return Placement(
            offset: sum(a.offset, b.offset),
            scene: InScene(weight: a.scene.weight * m + b.scene.weight * n, sum: sum(a.scene.sum, b.scene.sum)),
            weights: a.weights.isEmpty && b.weights.isEmpty
                ? [:] : a.weights.mapValues { $0 * m }.merging(b.weights.mapValues { $0 * n }, uniquingKeysWith: +))
    }
    /// A fraction of the way from one placement to another: halfway unless said.
    public static func between(_ a: Placement, _ b: Placement, _ fraction: Double = 0.5) -> Placement {
        .interpolate(a, b, fraction)
    }
}

/// How big a shape is: a share of the frame it fills, plus a fixed size. A background fills the frame of the element it's
/// behind; a shape on its own fills the frame its starting size gives it. `.natural` fills it, a size is just that size.
public struct Extent: Hashable, Sendable {
    /// How much of the frame the shape fills, 1 all of it.
    public let share: Double
    public let fixed: Size

    public init(share: Double, fixed: Size) { (self.share, self.fixed) = (share.isFinite ? max(0, share) : 0, fixed) }
    /// Exactly a size.
    public init(_ size: Size) { self.init(share: 0, fixed: size) }

    public static var natural: Self { Extent(share: 1, fixed: .zero) }

    /// The size this is, filling a frame of the given size.
    public func size(filling frame: Size) -> Size {
        Size(
            width: Distance(clamping: share * frame.width.points + fixed.width.points),
            height: Distance(clamping: share * frame.height.points + fixed.height.points))
    }
}
