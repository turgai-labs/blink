public import Blink

extension GlassOptics {
    /// The space a renderer draws glass in: what the numbers it reads behind the glass, and writes, mean.
    public enum Space {
        case sRGB, displayP3
    }

    /// A tint as Apple's glass makes it, measured from Apple's tinted glass over plain colours and over a grid of tints.
    /// Its glass works in Display P3 and takes the tint's sRGB numbers as P3 numbers. A coloured tint keeps its hue and
    /// saturation, as HSL holds them, its lightness following what's behind: about three quarters of its own over
    /// black, all of it over white; the spread between its strongest and weakest channel never past a bound that grows
    /// with what's behind. A grey tint, exactly grey, is made otherwise: each channel a line in the same channel behind.
    /// A tint less than opaque mixes untinted glass with it, as much as it's opaque.
    ///
    /// What it makes is a table, as what's behind is all that changes across a glass: a colour at evenly spaced
    /// values, from 0 to 1, of what it reads behind, its lightness or each of its channels. Every renderer looks it up.
    public struct Tinting {
        /// What a tint reads behind the glass: its lightness, for a coloured tint; each of its channels, for a grey.
        public enum Reads {
            case lightness, channels
        }

        public let reads: Reads
        /// How much of the glass is tinted, mixed with untinted glass: the tint's opacity.
        public let amount: Double
        /// The tinted colour at each step of what's read, in the renderer's space, inside it.
        public let table: [ColorSpace.Components]
        /// How many steps the table has, from 0 to 1.
        public static let steps = 33

        /// The tint made for a renderer that draws in `space`.
        public init(_ tint: Color, in space: Space) {
            amount = tint.alpha.value
            // The numbers Apple's glass takes as P3: the tint's in sRGB.
            let numbers = tint.sRGB
            let t = [numbers.red, numbers.green, numbers.blue].map { min(1, max(0, $0)) }
            // Each colour inside P3, as a screen shows it, then in the renderer's space.
            func shown(_ c: [Double]) -> ColorSpace.Components {
                let p3 = Color(displayP3: c[0], c[1], c[2])
                switch space {
                case .displayP3: return ColorSpace.Components(red: p3.red, green: p3.green, blue: p3.blue)
                case .sRGB:
                    let s = p3.sRGB
                    return ColorSpace.Components(
                        red: min(1, max(0, s.red)), green: min(1, max(0, s.green)), blue: min(1, max(0, s.blue)))
                }
            }
            let steps = (0..<Self.steps).map { Double($0) / Double(Self.steps - 1) }
            // Grey to a ten-thousandth, as closely as a colour keeps its numbers through P3 and back.
            if t.max()! - t.min()! < 0.000_1 {
                reads = .channels
                table = steps.map { x in
                    let grey = Self.grey.base + Self.grey.slope * t[0] + Self.grey.behind * x
                    return shown([grey, grey, grey])
                }
            } else {
                reads = .lightness
                let (hue, saturation, lightness) = Self.hsl(t)
                table = steps.map { x in
                    let l = min(1, lightness * (Self.lightness.base + Self.lightness.slope * x))
                    var c = Self.rgb(hue: hue, saturation: saturation, lightness: l)
                    let (spread, bound) = (c.max()! - c.min()!, Self.spread.base + Self.spread.slope * x * x)
                    if spread > bound { c = c.map { l + ($0 - l) * bound / spread } }
                    return shown(c)
                }
            }
        }

        /// A coloured tint's lightness: its own times a line in the lightness behind.
        static let lightness = (base: 0.750, slope: 0.242)
        /// The most a coloured tint's channels spread, a line in the square of the lightness behind.
        static let spread = (base: 0.808, slope: 0.172)
        /// A grey tint's channel: a line in the tint and in the same channel behind.
        static let grey = (base: -0.120, slope: 1.171, behind: 0.179)

        /// Hue as a fraction of a turn, saturation and lightness, as HSL has them.
        static func hsl(_ c: [Double]) -> (Double, Double, Double) {
            let (high, low) = (c.max()!, c.min()!)
            let lightness = (high + low) / 2
            guard high > low else { return (0, 0, lightness) }
            let spread = high - low
            let saturation = spread / (1 - abs(2 * lightness - 1))
            let hue: Double =
                if high == c[0] {
                    (c[1] - c[2]) / spread + (c[1] < c[2] ? 6 : 0)
                } else if high == c[1] {
                    (c[2] - c[0]) / spread + 2
                } else {
                    (c[0] - c[1]) / spread + 4
                }
            return (hue / 6, saturation, lightness)
        }

        static func rgb(hue: Double, saturation: Double, lightness: Double) -> [Double] {
            let spread = (1 - abs(2 * lightness - 1)) * saturation
            let low = lightness - spread / 2
            return [hue + 1 / 3, hue, hue - 1 / 3].map { turn in
                var h = turn.truncatingRemainder(dividingBy: 1)
                if h < 0 { h += 1 }
                let rising = h * 6
                let share: Double =
                    if rising < 1 { rising } else if rising < 3 { 1 } else if rising < 4 { 4 - rising } else { 0 }
                return low + spread * share
            }
        }
    }
}
