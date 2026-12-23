/// What can be moved, scaled, turned and faded, whoever draws it: an element of a scene, or one of a page. A motion
/// written for it is one for all of them:
///
///     extension Movable {
///         func arrives() -> Moved { offset(rise).opacity(fade) }
///     }
///
/// Whatever is `Movable` moves alike:
/// - An offset is in the space of what holds it, never scaled or turned by its own scale and turn, and offsets add up.
/// - Scales and turns are around its anchor, which they leave where it is; scales multiply, and turns add up.
/// - Opacities multiply, each between 0 and 1 at every moment, even while a spring goes past its end.
/// - So those given in another order do the same, and none of them changes the layout around it.
public protocol Movable {
    /// It, moved: what can be moved again.
    associatedtype Moved: Movable where Moved.Moved == Moved

    /// Moved from where it is, to the right and down, as SwiftUI's `offset`: what's around it isn't moved.
    func offset(_ offset: Animated<Point>) -> Moved
    /// Scaled around its anchor: what's around it isn't moved.
    func scale(_ scale: Animated<Scale>) -> Moved
    /// Turned around its anchor, as SwiftUI's `rotationEffect`: what's around it isn't moved.
    func rotation(_ angle: Animated<Angle>) -> Moved
    /// As opaque as it says, over how opaque it is.
    func opacity(_ opacity: Animated<Opacity>) -> Moved
}

extension Movable {
    public func offset(_ offset: some AnimatedConvertible<Point>) -> Moved { self.offset(offset.animated) }
    public func offset(x: Double = 0, y: Double = 0) -> Moved { offset(.constant(Point(x: x, y: y))) }
    public func scale(_ scale: some AnimatedConvertible<Scale>) -> Moved { self.scale(scale.animated) }
    public func rotation(_ angle: some AnimatedConvertible<Angle>) -> Moved { rotation(angle.animated) }
    public func rotation(_ angle: Angle) -> Moved { rotation(.constant(angle)) }
    public func opacity(_ opacity: some AnimatedConvertible<Opacity>) -> Moved { self.opacity(opacity.animated) }
}
