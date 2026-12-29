/// Something done to an element's picture once it's drawn, as SwiftUI's `VisualEffect` and After Effects' effects
/// are: the whole element, with what it holds, as one picture. Blink's own are `Blur` and `Shadow`; one you make is a
/// struct whose `body` says which effects it is, in order, as a part's body says what it's made of. A scene only
/// declares them: laid out, an effect is filters with their values at a moment, which is all an output reads.
public protocol Effect {
    associatedtype Body: Effect
    @EffectBuilder var body: Body { get }
    /// The effect as data, which layout reads: one you make is its body's; Blink's own are one filter each. Written
    /// by Blink, not by effects you make.
    var _filters: [Filter] { get }
}

extension Effect {
    public var _filters: [Filter] { body._filters }
}

/// One thing done to a picture's pixels, as SwiftUI's `GraphicsContext.Filter` and CSS's filter functions are: what
/// effects are made of.
public enum Filter {
    /// Softened, each point spread over those around it: a Gaussian blur whose standard deviation is the radius.
    case blur(radius: Animated<Distance>)
    /// A soft copy of its shape in one colour behind it, moved by an offset, blurred as `blur` blurs by the radius.
    case shadow(color: Animated<Color>, radius: Animated<Distance>, offset: Point)
    /// Glass in the shape of the picture: what's drawn behind it, seen through it.
    case glass(Glass)
    /// Nothing done to its pixels: the picture as it is, and one picture. What's given after it is given to the whole
    /// of it at once.
    case whole

    /// Whether it's made from what's drawn behind the picture it's on, and not only from that picture.
    public var readsBehind: Bool {
        switch self {
        case .blur, .shadow, .whole: false
        case .glass: true
        }
    }
}

/// Effects one after another, in the order they apply: what a body holds.
public struct Effects: Effect {
    let filters: [Filter]

    init(_ filters: [Filter]) { self.filters = filters }
    public var body: Effects { self }
    public var _filters: [Filter] { filters }
}

@resultBuilder
public enum EffectBuilder {
    public static func buildExpression(_ effect: some Effect) -> [Filter] { effect._filters }
    public static func buildBlock(_ parts: [Filter]...) -> [Filter] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [Filter]?) -> [Filter] { part ?? [] }
    public static func buildEither(first part: [Filter]) -> [Filter] { part }
    public static func buildEither(second part: [Filter]) -> [Filter] { part }
    public static func buildFinalResult(_ filters: [Filter]) -> Effects { Effects(filters) }
}

/// An element and what it holds as one picture, with nothing done to it: what's given after is given to the whole of
/// it. Faded, all of it fades together, and nothing of it shows through anything else of it, where things faded each
/// by itself show what's behind them in the element too. SwiftUI's `compositingGroup`.
public struct Whole: Effect {
    public init() {}

    public var body: Effects { Effects(_filters) }
    public var _filters: [Filter] { [.whole] }
}

/// Softens a picture, each point spread over those around it: a Gaussian blur whose standard deviation is the radius,
/// as CSS's `blur()` and Core Image's take it.
public struct Blur: Effect {
    public let radius: Animated<Distance>

    public init(radius: Animated<Distance>) { self.radius = radius }
    public init(radius: some AnimatedConvertible<Distance>) { self.init(radius: radius.animated) }

    public var body: Effects { Effects(_filters) }
    public var _filters: [Filter] { [.blur(radius: radius)] }
}

/// A soft copy of a picture's shape in one colour behind it, moved by `x` and `y`: a shadow, or with no offset and a
/// light colour, a glow. The copy is blurred as `Blur` blurs, by the radius.
public struct Shadow: Effect {
    public let color: Animated<Color>
    public let radius: Animated<Distance>
    public let offset: Point

    public init(color: some AnimatedConvertible<Color>, radius: Animated<Distance>, x: Double = 0, y: Double = 0) {
        (self.color, self.radius, offset) = (color.animated, radius, Point(x: x, y: y))
    }
    public init(color: Color, radius: Animated<Distance>, x: Double = 0, y: Double = 0) {
        self.init(color: Animated.constant(color), radius: radius, x: x, y: y)
    }
    public init(
        color: some AnimatedConvertible<Color>, radius: some AnimatedConvertible<Distance>, x: Double = 0,
        y: Double = 0
    ) {
        self.init(color: color, radius: radius.animated, x: x, y: y)
    }
    public init(color: Color, radius: some AnimatedConvertible<Distance>, x: Double = 0, y: Double = 0) {
        self.init(color: color, radius: radius.animated, x: x, y: y)
    }

    public var body: Effects { Effects(_filters) }
    public var _filters: [Filter] { [.shadow(color: color, radius: radius, offset: offset)] }
}

extension Element {
    /// The element's picture with an effect on it, after the effects it has.
    public func effect(_ effect: some Effect) -> some Element {
        let filters = effect._filters
        return eachNode { node in filters.reduce(node) { $0.filtered($1) } }
    }

    /// Softens the element, as SwiftUI's `blur(radius:)`.
    /// The element and what it holds drawn as one picture, so an opacity given after this fades all of it together, as
    /// SwiftUI's `compositingGroup` does.
    public func compositingGroup() -> some Element { effect(Whole()) }
    public func blur(radius: Animated<Distance>) -> some Element { effect(Blur(radius: radius)) }
    public func blur(radius: some AnimatedConvertible<Distance>) -> some Element { effect(Blur(radius: radius)) }

    /// A soft copy of the element's shape in a colour behind it, moved by `x` and `y`, as SwiftUI's
    /// `shadow(color:radius:x:y:)`. With no offset and a light colour, it's a glow.
    public func shadow(
        color: some AnimatedConvertible<Color>, radius: Animated<Distance>, x: Double = 0, y: Double = 0
    ) -> some Element {
        effect(Shadow(color: color, radius: radius, x: x, y: y))
    }
    public func shadow(color: Color, radius: Animated<Distance>, x: Double = 0, y: Double = 0) -> some Element {
        effect(Shadow(color: color, radius: radius, x: x, y: y))
    }
    public func shadow(
        color: some AnimatedConvertible<Color>, radius: some AnimatedConvertible<Distance>, x: Double = 0,
        y: Double = 0
    ) -> some Element {
        effect(Shadow(color: color, radius: radius, x: x, y: y))
    }
    public func shadow(color: Color, radius: some AnimatedConvertible<Distance>, x: Double = 0, y: Double = 0)
        -> some Element
    {
        effect(Shadow(color: color, radius: radius, x: x, y: y))
    }
}
