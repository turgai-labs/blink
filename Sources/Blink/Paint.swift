/// How an outline is painted, whatever it's of: a box, a shape or a path. Filled with a colour or a gradient, or stroked.
public enum Paint {
    case fill(Animated<Color>)
    /// Filled with a gradient, whose ends are points of the frame the outline is in.
    case gradient(LinearGradient)
    case stroke(Stroke)

    /// An outline drawn: its colour, how wide, its ends, and the fractions of it that show.
    public struct Stroke {
        public let color: Animated<Color>
        public let width: Animated<Distance>
        public let cap: Line.Cap
        public let trim: (from: Animated<Double>, to: Animated<Double>)

        /// All of it, unless it's trimmed.
        init(
            _ color: Animated<Color>, width: Animated<Distance>, cap: Line.Cap = .round,
            trim: (from: Animated<Double>, to: Animated<Double>) = (0, 1)
        ) { (self.color, self.width, self.cap, self.trim) = (color, width, cap, trim) }
    }

    /// The one colour it's in; a gradient has none.
    public var color: Animated<Color>? {
        switch self {
        case .fill(let color): color
        case .gradient: nil
        case .stroke(let stroke): stroke.color
        }
    }
    /// The same paint in another colour; a gradient as it is.
    public func colored(_ color: Animated<Color>) -> Paint {
        switch self {
        case .fill: .fill(color)
        case .gradient: self
        case .stroke(let stroke): .stroke(Stroke(color, width: stroke.width, cap: stroke.cap, trim: stroke.trim))
        }
    }
}
