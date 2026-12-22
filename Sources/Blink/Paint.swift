/// What colour each point of a shape is: one colour, or a gradient. Whether it's the shape's inside or its edge that's
/// painted is the shape's `stroke`.
public enum Paint {
    case color(Animated<Color>)
    /// A gradient whose ends are points of the frame the shape is in.
    case gradient(LinearGradient)

    /// The one colour it is; a gradient has none.
    public var color: Animated<Color>? {
        switch self {
        case .color(let color): color
        case .gradient: nil
        }
    }
    /// The same paint in another colour; a gradient as it is.
    public func colored(_ color: Animated<Color>) -> Paint {
        switch self {
        case .color: .color(color)
        case .gradient: self
        }
    }
}
