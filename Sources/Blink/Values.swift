/// A position, in the scene's points, from its top left.
public struct Point: Sendable, Hashable {
    public let x: Double
    public let y: Double

    public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }
    public static let zero = Point(0, 0)
}

/// A distance in the scene's points: a radius, a line's width, a font's size. Never negative.
public struct Distance: Sendable, Hashable, Comparable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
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

    public static let zero = Distance(clamping: 0)
    public static func < (a: Distance, b: Distance) -> Bool { a.points < b.points }
    public func scaled(_ scale: Scale) -> Distance { Distance(clamping: points * scale.factor) }
}

/// A width and a height.
public struct Size: Sendable, Hashable {
    public let width: Distance
    public let height: Distance

    public init(_ width: Distance, _ height: Distance) { (self.width, self.height) = (width, height) }
    public static let zero = Size(.zero, .zero)
    /// The full HD frame, 1920 × 1080.
    public static let hd1080 = Size(1920, 1080)
    public func scaled(_ scale: Scale) -> Size { Size(width.scaled(scale), height.scaled(scale)) }
}

/// How much a group enlarges what it holds: 1 keeps it, 0 shrinks it to nothing. Never negative.
public struct Scale: Sendable, Hashable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    public let factor: Double

    public init(clamping factor: Double) { self.factor = factor.isFinite ? max(0, factor) : 0 }
    public init(floatLiteral factor: Double) {
        precondition(factor >= 0, "a scale is never negative")
        self.factor = factor
    }
    public init(integerLiteral factor: Int) { self.init(floatLiteral: Double(factor)) }

    public static let none = Scale(clamping: 1)
    public static func * (a: Scale, b: Scale) -> Scale { Scale(clamping: a.factor * b.factor) }
}

/// How opaque something is, from 0 (unseen) to 1 (solid).
public struct Opacity: Sendable, Hashable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    public let value: Double

    /// An opacity, with anything outside 0...1 brought to its nearest end.
    public init(clamping value: Double) { self.value = value.isFinite ? min(1, max(0, value)) : 0 }
    public init(floatLiteral value: Double) {
        precondition((0...1).contains(value), "an opacity is between 0 and 1")
        self.value = value
    }
    public init(integerLiteral value: Int) { self.init(floatLiteral: Double(value)) }

    public static let solid = Opacity(clamping: 1)
    public static let unseen = Opacity(clamping: 0)
    public static func * (a: Opacity, b: Opacity) -> Opacity { Opacity(clamping: a.value * b.value) }
}

/// A colour in Display P3, which holds more vivid colours than sRGB. Components are gamma-encoded and inside P3.
public struct Color: Sendable, Hashable {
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

    public static let white = Color(displayP3: 1, 1, 1)
    public static let black = Color(displayP3: 0, 0, 0)
}

/// sRGB and Display P3 share a transfer curve and a white point; only their primaries differ.
public enum ColorSpace {
    public struct Components: Sendable, Hashable {
        public let red: Double
        public let green: Double
        public let blue: Double
    }

    static func decode(_ c: Double) -> Double {
        let a = Swift.abs(c)
        return (a <= 0.04045 ? a / 12.92 : Math.pow((a + 0.055) / 1.055, 2.4)) * (c < 0 ? -1 : 1)
    }
    static func encode(_ c: Double) -> Double {
        let a = Swift.abs(c)
        return (a <= 0.003_130_8 ? a * 12.92 : 1.055 * Math.pow(a, 1 / 2.4) - 0.055) * (c < 0 ? -1 : 1)
    }
    static func sRGBToP3(_ r: Double, _ g: Double, _ b: Double) -> Components {
        Components(
            red: 0.822_462_1 * r + 0.177_538_0 * g,
            green: 0.033_194_1 * r + 0.966_805_8 * g,
            blue: 0.017_082_7 * r + 0.072_397_4 * g + 0.910_519_9 * b)
    }
    static func p3ToSRGB(_ r: Double, _ g: Double, _ b: Double) -> Components {
        Components(
            red: 1.224_940_1 * r - 0.224_940_4 * g,
            green: -0.042_056_9 * r + 1.042_057_1 * g,
            blue: -0.019_637_6 * r - 0.078_636_1 * g + 1.098_273_5 * b)
    }
}

/// A size and weight of the system typeface: San Francisco on Apple platforms.
public struct Font: Sendable, Hashable {
    public enum Weight: Sendable, Hashable, CaseIterable { case regular, medium, semibold, bold, heavy }

    public let size: Distance
    public let weight: Weight

    public init(size: Distance, weight: Weight = .regular) { (self.size, self.weight) = (size, weight) }
    public func scaled(_ scale: Scale) -> Font { Font(size: size.scaled(scale), weight: weight) }
}

/// Where a line of text sits against its position.
public enum TextAnchor: Sendable, Hashable { case leading, center, trailing }
