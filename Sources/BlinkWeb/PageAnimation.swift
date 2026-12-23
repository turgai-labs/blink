public import Blink
public import Elementary

/// A motion for elements of a page, which the page lays out: moved, scaled, turned and faded by the modifiers an element
/// of a scene is. It's written once in a page's styles, for as many elements as have it:
///
///     let arrives = PageAnimation(over: .seconds(8), playing: .loop) { $0.offset(rise).opacity(fade) }
///
///     style { arrives }
///     p(.class("bubble"), .animated(arrives)) { reply }
///
/// Its styles are written by the page: once, as writing them again only repeats them, and without them nothing moves. An
/// element has one animation, as CSS gives an element one list of them: two motions at once are one `PageAnimation`,
/// its modifiers those of both.
///
/// Any rule of the page's own for the element's `animation` wins over it. While it plays, the element's `translate`,
/// `scale`, `rotate` and `opacity` are the animation's; its `transform` is still the page's.
public struct PageAnimation: HTML, Sendable {
    /// The class that gives an element the animation.
    let name: String
    let css: String

    public init(
        over length: Length, playing: Playback = .loop, _ motion: (PageElement) -> PageElement
    ) {
        let keying = Keying(length: length, sampling: 30, inputs: .none)
        let keyframes = motion(PageElement()).courses(by: keying).map { $0.keyframes(on: "*") }
        let animation =
            switch playing {
            case .loop: "animation:\(Format.number(length.seconds))s linear infinite both"
            case .once: "animation:\(Format.number(length.seconds))s linear both"
            case .scrolling(let section): section.animation
            }
        let names = keyframes.isEmpty ? "none" : keyframes.map { $0.name }.joined(separator: ",")
        let style = "\(animation);animation-name:\(names)"
        name = "blink-\(Format.hash(style))"
        css = ":where(.\(name)){\(style)}" + keyframes.map { $0.rule }.joined()
    }

    /// Its CSS, for a `<style>`.
    public var body: some HTML { HTMLRaw(css) }
}

extension HTMLAttribute where Tag: HTMLTrait.Attributes.Global {
    /// Animates the element, in a page whose styles have the animation.
    public static func animated(_ animation: PageAnimation) -> Self { .class(animation.name) }
}

/// An element of a page as a motion moves it. All its shifts add up, as its turns do, and its scales and opacities
/// multiply: each is around its middle, so which came first makes no difference, as in a scene.
public struct PageElement: Movable {
    private var offset: Animated<Point> = .constant(.zero)
    private var scale: Animated<Scale> = 1
    private var rotation: Animated<Angle> = .constant(.zero)
    private var opacity: Animated<Opacity> = 1

    init() {}

    public func offset(_ offset: Animated<Point>) -> PageElement {
        changed { $0.offset = .combineLinearly(self.offset, offset) { Point(x: $0.x + $1.x, y: $0.y + $1.y) } }
    }
    public func scale(_ scale: Animated<Scale>) -> PageElement {
        changed { $0.scale = .combineLinearly(self.scale, scale) { Scale(clamping: $0.factor * $1.factor) } }
    }
    public func rotation(_ angle: Animated<Angle>) -> PageElement {
        changed { $0.rotation = .combineLinearly(rotation, angle) { .degrees($0.degrees + $1.degrees) } }
    }
    public func opacity(_ opacity: Animated<Opacity>) -> PageElement {
        changed { $0.opacity = .combineLinearly(self.opacity, opacity) { $0 * $1 } }
    }

    private func changed(_ change: (inout PageElement) -> Void) -> PageElement {
        var element = self
        change(&element)
        return element
    }

    /// Each CSS property that changes it, on its own, so each keeps its own moments and curves. CSS moves an element,
    /// then turns it, then scales it, as a layer is.
    func courses(by keying: Keying) -> [CSSCourse] {
        let all: [(property: String, keys: Keys<String>, none: String)] = [
            (
                "translate",
                keying.keys(offset, timing: .scene).map { "\(Format.number($0.x))px \(Format.number($0.y))px" },
                "0px 0px"
            ),
            (
                "rotate",
                keying.keys(rotation, timing: .scene).map { Format.number($0.degrees, decimals: 3) + "deg" }, "0deg"
            ),
            ("scale", keying.keys(scale, timing: .scene).map { Format.number($0.factor, decimals: 4) }, "1"),
            ("opacity", keying.keys(opacity, timing: .scene).map { Format.number($0.value) }, "1"),
        ]
        return all.map { ($0.property, $0.keys.collapsed, $0.none) }.filter { $0.1.values != [$0.2] }
            .map { CSSCourse($0.0, $0.1, length: keying.length, layer: nil) }
    }
}
