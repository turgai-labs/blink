public import Blink

/// How glass looks, as Apple's Liquid Glass does on a Mac, measured: every number here was read from Apple's own glass
/// captured from an active window, over dots, line patterns, plain colours and 32 colour patches. The one place these
/// facts are written: each output's drawing reads them from here.
public struct GlassOptics {
    /// Its brightness out, a line in its brightness in (0 to 1), and how much of each channel's distance from that
    /// brightness it keeps, a line in the brightness: fitted to 32 colours, within 3 to 4 levels of 255 on average.
    public let brighten: (base: Double, slope: Double)
    public let colourful: (base: Double, slope: Double)
    /// Its shadow: how dark at most, how soft as a Gaussian's deviation, and how far below, in points.
    public let shadow: (darkness: Double, softness: Double, drop: Double)

    public init(_ variant: Glass.Variant) {
        self.variant = variant
        switch variant {
        case .regular:
            (brighten, colourful) = ((0.4765, 0.492), (0.832, 0.329))
            shadow = (0.1, 15, 6)
        case .clear:
            (brighten, colourful) = ((0.168, 0.865), (0.931, 0.0765))
            shadow = (0, 15, 6)
        }
    }

    let variant: Glass.Variant

    /// How soft what's behind it is, in points, given the radius in points of the biggest circle inside it.
    public func softness(inner radius: Double) -> Double { Self.along(softnessTable, radius) }

    /// How soft, as a Gaussian's deviation in points, by the radius of its biggest inner circle: regular glass softens
    /// more the bigger it is, then no more, measured through lines: about 1.5 points 80 points across, 6 at 160, no
    /// more at 300. Clear glass hardly at all.
    public var softnessTable: [(Double, Double)] {
        switch variant {
        case .regular: [(0, 0.3), (32.4, 0.3), (82, 6.5), (100_000, 6.5)]
        case .clear: [(0, 0.6), (100_000, 0.6)]
        }
    }

    /// The colour of what's behind as the glass shows it, each channel 0 to 1, before its tint and light.
    public func colour(_ red: Double, _ green: Double, _ blue: Double) -> (Double, Double, Double) {
        let luma = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        let (lifted, kept) = (brighten.base + brighten.slope * luma, colourful.base + colourful.slope * luma)
        func channel(_ value: Double) -> Double { min(1, max(0, lifted + kept * (value - luma))) }
        return (channel(red), channel(green), channel(blue))
    }

    /// How far in from the edge what's behind is read, in points, at a depth in points from the edge, for glass whose
    /// biggest inner circle has this radius: Apple's, measured through dots 60 points apart on a 300-point circle, the
    /// same at every angle and on straight edges; weaker for smaller glass, and never past its middle.
    public static func shift(depth: Double, inner radius: Double) -> Double {
        min(strength(inner: radius) * along(rimShift, depth), max(radius - depth, 0))
    }

    /// How strongly glass this big bends, against a 300-point circle's: weaker for smaller glass, measured on an
    /// 80-point circle and a capsule 74 points tall.
    public static func strength(inner radius: Double) -> Double {
        strengthAtSmallest + (1 - strengthAtSmallest) * min(1, max(0, (radius - smallest) / (largest - smallest)))
    }
    public static let (strengthAtSmallest, smallest, largest) = (0.79, 38.0, 150.0)

    /// The measured bending: depth in points, then how far in it reads.
    public static let rimShift: [(Double, Double)] = [
        (0, 62), (0.65, 54.4), (1.5, 41.2), (2.5, 31.3), (3.75, 25), (5.25, 19.4), (7, 14.5), (9, 9.9), (11.5, 6),
        (14.5, 2.7), (18, 0.4), (21, 0),
    ]

    /// How much light it adds where its edge faces up or down, at a depth in points from its edge, exactly: Apple's,
    /// measured as its glass less ours with none, at the top of a clear circle 240 points across and of a regular panel
    /// 320 points by 160, over smooth sky.
    public func rimLight(depth: Double) -> Double { Self.along(rimLightTable, depth) }

    /// The measured light: depth in points, then how much it adds, from 0 to 1. Regular glass has about a third of
    /// clear's at the edge, and about half of it further in.
    public var rimLightTable: [(Double, Double)] {
        switch variant {
        case .clear:
            [
                (0, 0.3), (0.75, 0.3), (1.25, 0.111), (1.75, 0.075), (2.25, 0.057), (2.75, 0.045), (3.75, 0.028),
                (4.75, 0.018), (5.75, 0.01), (6.75, 0.005), (8, 0),
            ]
        case .regular:
            [
                (0, 0.093), (0.25, 0.093), (0.75, 0.063), (1.25, 0.031), (1.75, 0.025), (2.25, 0.023), (2.75, 0.02),
                (3.75, 0.016), (4.75, 0.012), (5.75, 0.006), (6.75, 0.003), (8, 0),
            ]
        }
    }

    /// How dark the half-point line just outside its edge is, by which way the edge faces, its y from −1, up, to 1,
    /// down: darkest at its sides, lighter at its top and bottom, as measured over white and grey.
    public static func outline(facing y: Double) -> Double { 0.27 - 0.155 * y * y - 0.015 * y }

    /// The value at a point along a table, straight between its rows; past its last, its last.
    public static func along(_ table: [(Double, Double)], _ x: Double) -> Double {
        guard x > table[0].0 else { return table[0].1 }
        for index in 1..<table.count where x <= table[index].0 {
            let (a, b) = (table[index - 1], table[index])
            return a.1 + (b.1 - a.1) * (x - a.0) / (b.0 - a.0)
        }
        return table[table.count - 1].1
    }
}

extension Picture {
    /// Where glass changes the picture and what it reads there, in the scene's points: its shape's bounds, out as far
    /// as its shadow, the softening of what's behind it and its outline reach. Bending reads only inward, never past
    /// its middle, so needs no more. A renderer draws glass here only; none where the glass holds nothing.
    public static func area(of glass: Filtered, _ look: Glass) -> Rect? {
        guard let bounds = bounds(of: glass.items) else { return nil }
        let optics = GlassOptics(look.variant)
        let softest = optics.softnessTable.map { $0.1 }.max() ?? 0
        let reach = (3 * max(optics.shadow.softness, softest) + optics.shadow.drop + 1) * look.scale
        return Rect(
            origin: Point(x: bounds.origin.x - reach, y: bounds.origin.y - reach),
            size: Size(
                width: Distance(clamping: bounds.size.width.points + 2 * reach),
                height: Distance(clamping: bounds.size.height.points + 2 * reach)))
    }
}
