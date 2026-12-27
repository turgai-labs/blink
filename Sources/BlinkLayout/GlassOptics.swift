public import Blink

/// How glass looks, as Apple's Liquid Glass does on a Mac, measured: every number here was read from Apple's own glass
/// captured from an active window, over dots, line patterns, plain colours and 32 colour patches. The one place these
/// facts are written: each output's drawing reads them from here.
public struct GlassOptics {
    /// Its colour, worked out as Apple's glass works it, in Display P3's stored values: what's behind lifted to a
    /// lightness on a line in its own, P3's, and each channel's distance from that lightness kept times a saturation.
    /// Fitted to 125 plain colours behind a 96 by 80 glass, its biggest inner circle 40 points across: within a level of
    /// 255 on average for regular glass, half a level for clear. `lift(inner:)` gives the line for glass of any size.
    let lift: (base: Double, slope: Double)
    public let saturation: Double
    /// Its shadow: how dark at most, how soft as a Gaussian's deviation, and how far below, in points.
    public let shadow: (darkness: Double, softness: Double, drop: Double)

    public init(_ variant: Glass.Variant) {
        self.variant = variant
        switch variant {
        case .regular:
            (lift, saturation) = ((0.414, 0.590), 1.173)
            sRGB = (lift: (0.417, 0.575), saturation: 1.146)
            shadow = (0.1, 15, 6)
        case .clear:
            (lift, saturation) = ((0.126, 0.954), 1.060)
            sRGB = (lift: (0.129, 0.948), saturation: 1.050)
            shadow = (0, 15, 6)
        }
    }

    let variant: Glass.Variant

    /// The line its lightness is lifted on, for glass whose biggest inner circle has this radius in points: regular
    /// glass lifts its middle tones more as it grows, up to 6 or 7 levels of 255 at a radius of 80 and no more, measured
    /// over five greys behind circles 40 to 260 points across; clear glass the same at every size.
    public func lift(inner radius: Double) -> (base: Double, slope: Double) {
        let growth = growth(inner: radius)
        return (lift.base + growth.base, lift.slope + growth.slope)
    }

    /// Its colour as one matrix on sRGB's stored values: the same shape, a lightness, sRGB's, lifted on a line and a
    /// saturation, fitted to the same 125 colours; for an output that can't afford working in P3, as SVG in Safari,
    /// which filters on the CPU. Within 2.8 levels of 255 on average for regular glass, 10 at worst on pure green; 1.4
    /// for clear glass, 6 at worst. It grows with the glass as the P3 line does: over greys the two are the same.
    public func sRGBColour(inner radius: Double) -> (lift: (base: Double, slope: Double), saturation: Double) {
        let growth = growth(inner: radius)
        return ((sRGB.lift.base + growth.base, sRGB.lift.slope + growth.slope), sRGB.saturation)
    }

    /// The fitted lines in sRGB's stored values, for a 96 by 80 glass.
    let sRGB: (lift: (base: Double, slope: Double), saturation: Double)

    /// How much more regular glass lifts as it grows past an inner radius of 40, measured over five greys.
    private func growth(inner radius: Double) -> (base: Double, slope: Double) {
        switch variant {
        case .regular:
            (
                Self.along([(20, 0), (40, 0), (60, 0.004), (80, 0.008)], radius),
                Self.along([(20, -0.011), (40, 0), (60, 0.016), (80, 0.026)], radius)
            )
        case .clear: (0, 0)
        }
    }

    /// How soft what's behind it is, in points, given the radius in points of the biggest circle inside it: its core's
    /// deviation. What's behind is softened in its stored values by its core, then lightened towards its halo.
    public func softness(inner radius: Double) -> Double { Self.along(softnessTable, radius) }

    /// Its halo, as Apple's regular glass has one: what's behind softened wide, which lightens the core's softening
    /// wherever it's lighter, by its share of the difference, and never darkens it: light spreads into the dark around
    /// it, as over an edge or between bars, and dark doesn't into light. Its deviation in points, given the radius of
    /// its biggest inner circle, and its share. Clear glass has none.
    public func halo(inner radius: Double) -> (softness: Double, share: Double) {
        switch variant {
        case .regular: (Self.along(Self.haloTable, radius), 0.65)
        case .clear: (0, 0)
        }
    }

    /// How soft its core is, as a Gaussian's deviation in points, by the radius of its biggest inner circle: regular
    /// glass's sharp up to a radius of 30, then softer the bigger it is, then no more; measured with its halo through
    /// grey edges and ramps behind circles 30 to 260 points across, Apple's to 1 or 2 levels of 255, and through bars,
    /// which a big circle averages before its halo lightens them. Clear glass not at all: over an edge it stays sharp
    /// to the pixel.
    public var softnessTable: [(Double, Double)] {
        switch variant {
        case .regular: [(30, 0.5), (40, 1.5), (50, 3), (80, 6)]
        case .clear: [(0, 0)]
        }
    }

    /// Regular glass's halo's deviation in points, by the radius of its biggest inner circle.
    static let haloTable: [(Double, Double)] = [(30, 13), (40, 16), (62, 16), (80, 20), (100, 20), (130, 25)]

    /// How far in from the edge what's behind is read, in points, at a depth in points from the edge, for glass whose
    /// biggest inner circle has this radius, never past its middle: Apple's, measured through grey ramps behind clear
    /// and regular circles 30 to 260 points across. Clear glass bends by one profile, as deep at every size from a
    /// radius of 26 and narrower below it, reading in as far as 1.07 times its radius at its edge, and 50 points at
    /// most. Regular glass bends by the same profile, times a share that grows with it: about two thirds as far at a
    /// radius of 30, three quarters at 45, as far at 100, a fifth further from 130; its small sizes fitted to Apple's
    /// circles and capsules over thin bars.
    public func shift(depth: Double, inner radius: Double) -> Double {
        let (most, narrowing) = (
            min(Self.farthest, Self.farthestPerPoint * radius), min(1, radius / Self.narrowestBelow)
        )
        let clear = most * Self.along(Self.bendingProfile, depth / narrowing)
        let bent =
            switch variant {
            case .clear: clear
            case .regular: Self.along(Self.regularBending, radius) * clear
            }
        return min(bent, max(radius - depth, 0))
    }

    /// Clear glass's bending: how far in at most, in points and in points of its inner radius, and the radius below which
    /// its profile narrows.
    package static let (farthest, farthestPerPoint, narrowestBelow) = (50.0, 1.07, 26.0)
    /// The profile it bends by: depth in points, then how far in it reads as a share of its most.
    package static let bendingProfile: [(Double, Double)] = [
        (0, 1.03), (0.25, 1), (0.75, 0.877), (1.25, 0.78), (1.75, 0.709), (2.5, 0.636), (3.5, 0.535), (5, 0.418),
        (7, 0.293), (9, 0.204), (12, 0.099), (15, 0.034), (18, 0),
    ]
    /// Regular glass's bending as a share of clear glass's, by inner radius.
    static let regularBending: [(Double, Double)] = [
        (15, 0.55), (30, 0.65), (37, 0.7), (45, 0.77), (62, 0.8), (80, 0.85), (100, 1), (130, 1.2),
    ]
    /// How far in any glass reads at most, in points: as far as its map's red and green reach.
    public static let farthestShift =
        farthest * (bendingProfile.first?.1 ?? 1)
        * (regularBending.map { $0.1 }.max() ?? 1)
    /// How deep, in points, any glass bends: past this its edge's map is flat.
    public static let bendingDepth = bendingProfile.last?.0 ?? 0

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
    /// as its shadow, the softening of what's behind it and its outline reach, softening as glass this big at most
    /// does: its inner radius is never past half its shorter side. Bending reads only inward, never past its middle, so
    /// needs no more. A renderer draws glass here only, so the smaller it is, the less every step draws; none where
    /// the glass holds nothing.
    public static func area(of glass: Filtered, _ look: Glass) -> Rect? {
        guard let bounds = bounds(of: glass.items) else { return nil }
        let optics = GlassOptics(look.variant)
        let inner = min(bounds.size.width.points, bounds.size.height.points) / 2 / look.scale
        let softest = max(optics.softness(inner: inner), optics.halo(inner: inner).softness)
        // Its shadow only when it casts one: clear glass doesn't.
        let shadow: (softness: Double, drop: Double) =
            optics.shadow.darkness > 0 ? (optics.shadow.softness, optics.shadow.drop) : (0, 0)
        let reach = (3 * max(shadow.softness, softest) + shadow.drop + 1) * look.scale
        return Rect(
            origin: Point(x: bounds.origin.x - reach, y: bounds.origin.y - reach),
            size: Size(
                width: Distance(clamping: bounds.size.width.points + 2 * reach),
                height: Distance(clamping: bounds.size.height.points + 2 * reach)))
    }
    /// Glass's area in the pixels of a frame, so many a point: from the pixel its corner is in, as many as it spans and
    /// one more, within the frame; none outside it. Glass that only moves spans as many in every frame, but not to the
    /// last digit, so what it spans is taken to a hundredth.
    /// All of a glass's area in the pixels of a frame, so many a point, whether it's in the frame or past its edges:
    /// what its shape is made as big as, since the shape is the glass's own and not the frame's.
    public static func pixels(of area: Rect, at scale: Double) -> (x: Int, y: Int, width: Int, height: Int) {
        func span(_ from: Double, _ length: Distance) -> (first: Int, count: Int) {
            (Int((from * scale).rounded(.down)), Int(((length.points * scale * 100).rounded() / 100).rounded(.up)) + 1)
        }
        let (across, down) = (span(area.origin.x, area.size.width), span(area.origin.y, area.size.height))
        return (across.first, down.first, across.count, down.count)
    }

    public static func pixels(
        of area: Rect, at scale: Double, in frame: (width: Int, height: Int)
    ) -> (x: Int, y: Int, width: Int, height: Int)? {
        func span(_ from: Double, _ length: Distance, in most: Int) -> Range<Int>? {
            let first = Int((from * scale).rounded(.down))
            let count = Int(((length.points * scale * 100).rounded() / 100).rounded(.up)) + 1
            let (low, high) = (max(0, first), min(most, first + count))
            return low < high ? low..<high : nil
        }
        guard let across = span(area.origin.x, area.size.width, in: frame.width),
            let down = span(area.origin.y, area.size.height, in: frame.height)
        else { return nil }
        return (across.lowerBound, down.lowerBound, across.count, down.count)
    }
}
