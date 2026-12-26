/// Glass, as Apple's Liquid Glass is: what's drawn behind an element, seen through a pane in the element's shape. Near
/// the pane's edges what's behind is bent, as at the rim of a lens; across it, it's softened and its colours lifted;
/// along the edges, light catches it. The element's own picture only says where the pane is: its letters, its
/// outline, its box. Its kinds and tint are Apple's own, as SwiftUI's `Glass` names them.
public struct Glass: Effect {
    public enum Variant: Hashable, Sendable {
        /// Softened, so what's on it reads over anything.
        case regular
        /// Clearer: what's behind shows more as it is.
        case clear
    }

    public let variant: Variant
    /// A colour it's tinted with, as much as its opacity says; none when it isn't.
    public let tint: Animated<Color>?

    public static var regular: Glass { Glass(variant: .regular, tint: nil) }
    public static var clear: Glass { Glass(variant: .clear, tint: nil) }

    public func tint(_ color: some AnimatedConvertible<Color>) -> Glass {
        Glass(variant: variant, tint: color.animated)
    }
    public func tint(_ color: Color) -> Glass { tint(Animated.constant(color)) }

    public var body: Effects { Effects(_filters) }
    public var _filters: [Filter] { [.glass(self)] }

}

extension Element {
    /// The element made of glass: its shape, what's behind seen through it.
    public func glass(_ glass: Glass = .regular) -> some Element { effect(glass) }

    /// A pane of glass behind the element, as SwiftUI's `glassEffect(_:in:)` puts one: as big as its frame, in a shape.
    public func glassEffect(_ glass: Glass = .regular, in shape: some Shape = .capsule) -> some Element {
        eachNode {
            $0.modified(.background) {
                $0.background = Drawn(
                    outline: shape._outline, coats: [.init(.color(.constant(.white)))], size: .filling)
                $0.backgroundFilters = glass._filters
            }
        }
    }
}
