public import BlinkLayout
public import Elementary

extension HTML where Tag: HTMLTrait.Attributes.Global {
    /// Moves an element of the page as elements of a scene are moved, by the same modifiers: moved, scaled, turned and
    /// faded, over a length, playing as a drawing plays. The page lays it out, and nothing in the page moves to make
    /// room for it.
    ///
    ///     p { reply }.animated(over: .seconds(8), playing: .loop) { $0.offset(rise).opacity(fade) }
    ///
    /// Written as CSS in a `<style>` after the element, by a class any rule of the page's own wins over. While it plays
    /// the element's `transform` and `opacity` are the animation's.
    @HTMLBuilder
    public func animated(
        over length: Length, playing: SVGRenderer.Playing = .loop, _ change: (PageElement) -> some Element
    ) -> some HTML {
        let animation = PageAnimation(of: change(PageElement()), over: length, playing: playing)
        attributes(.class(animation.name))
        HTMLRaw("<style>\(animation.css)</style>")
    }
}

/// An element of a page, for a scene's modifiers to say what's done to it. It's only where the element is: a point,
/// its middle, as how big it is, only the page knows.
public struct PageElement: Element {
    public var body: some Element { Rectangle().size(Size(width: 0, height: 0)).fill(.black) }
}

/// What's done to an element of a page, as CSS.
struct PageAnimation {
    /// The class it's given to an element by.
    let name: String
    let css: String

    init(of element: some Element, over length: Length, playing: SVGRenderer.Playing) {
        let scene = Scene(size: Size(width: 0, height: 0), length: length) { element }
        let composition = Composition(scene, measure: Measure { _, _, _ in [] })
        let drawing = SVGRenderer.Drawing(composition, playing: playing)
        let keyframes = drawing.courses(of: composition.layers).map { $0.keyframes(on: "*") }
        let animation =
            switch playing {
            case .loop: "animation:\(SVGRenderer.Format.number(length.seconds))s linear infinite both"
            case .once: "animation:\(SVGRenderer.Format.number(length.seconds))s linear both"
            case .scrolling(let section): section.animation
            }
        let style = "\(animation);animation-name:\(keyframes.map { $0.name }.joined(separator: ","))"
        name = "blink-\(SVGRenderer.Format.hash(style))"
        css = ":where(.\(name)){\(style)}" + keyframes.map { $0.rule }.joined()
    }
}

extension SVGRenderer.Drawing {
    /// For what's drawn by the page itself.
    fileprivate init(_ composition: Composition, playing: SVGRenderer.Playing) {
        let scene = composition.scene
        self.init(
            length: scene.length, showing: .playing(playing), scrolling: nil, sampling: 30, inputs: .none,
            imageIDs: [:],
            backdrops: [:], copied: [], scene: (scene.size, scene.background), outlines: [:], glassDrawing: .exact,
            layer: nil)
    }

    /// What's done to the one element there is, by the CSS property that does it.
    fileprivate func courses(of layers: [Layer]) -> [SVGRenderer.CSSCourse] {
        let chain = chain(of: layers)
        let opacity = collapsed(opacity(of: chain).map { SVGRenderer.Format.number($0.value) })
        let transform = collapsed(transform(of: chain))
        return [("transform", transform, ""), ("opacity", opacity, "1")].filter { $0.1.values != [$0.2] }
            .map { SVGRenderer.CSSCourse($0.0, $0.1, length: length, layer: nil) }
    }

    /// The layers the page's element is in, the outermost first, each with its own time.
    private func chain(of layers: [Layer]) -> [(layer: Layer, timing: Timing)] {
        var (chain, layers, timing) = ([(layer: Layer, timing: Timing)](), layers, Timing.scene)
        func can(_ isFine: Bool, _ what: String) {
            precondition(
                isFine, "\(what) can't be given to an element of a page: only moves, scales, turns and opacity")
        }
        while true {
            can(layers.count == 1, "anything drawn beside it, as a background,")
            let layer = layers[0]
            can(layer.filters.isEmpty, "a blur, a shadow or glass")
            can(
                layer.size.isConstant && layer.size.value(at: .start, inputs) == Size(width: 0, height: 0),
                "room around it or a frame")
            let (own, shows, _) = shown(layer, in: timing)
            can(shows.allSatisfy(\.isEmpty), "a time it's there for")
            timing = own
            chain.append((layer, timing))
            switch layer.content {
            case .group(let held): layers = held
            case .shape:
                let isPages = layer.identity.steps.contains {
                    if case .part(ObjectIdentifier(PageElement.self), _) = $0 { true } else { false }
                }
                can(isPages, "anything drawn in its place")
                return chain
            case .masked, .text, .line: can(false, "a mask, or anything drawn in its place")
            }
        }
    }

    /// How opaque it is in all it's in.
    private func opacity(of chain: [(layer: Layer, timing: Timing)]) -> SVGRenderer.Keys<Opacity> {
        let all = chain.map { keys($0.layer.opacity, timing: $0.timing) }
        let still = all.filter { $0.values.count == 1 }.reduce(Opacity.solid) { $0 * $1.values[0] }
        let changing = all.filter { $0.values.count > 1 }
        guard changing.count > 1 else { return changing.first?.map { $0 * still } ?? .constant(still) }
        return sampled { moment in
            chain.reduce(.solid) { $0 * $1.layer.opacity.value(at: $1.timing.own(moment), inputs) }
        }
    }

    /// All its moves as one list, which is all an element of a page has: with the moves' own curves while those that
    /// change do so together, and moment by moment when each changes in its own time.
    private func transform(of chain: [(layer: Layer, timing: Timing)]) -> SVGRenderer.Keys<String> {
        typealias Function = SVGRenderer.CSSCourse
        let moves = chain.flatMap { self.moves(of: $0.layer, timing: $0.timing) }
        let changing = moves.map(\.keys).filter { $0.values.count > 1 }
        guard let first = changing.first else {
            return .constant(moves.map { Function.function($0.type, $0.keys.values[0]) }.joined(separator: " "))
        }
        if changing.allSatisfy({ $0.moments == first.moments && $0.curves == first.curves }) {
            return first.with(
                first.values.indices.map { index in
                    moves.map { Function.function($0.type, $0.keys.values[$0.keys.values.count > 1 ? index : 0]) }
                        .joined(separator: " ")
                })
        }
        let used = chain.map { Set(self.moves(of: $0.layer, timing: $0.timing).map(\.type)) }
        return sampled { moment in
            zip(chain, used).flatMap { part, used in
                let (layer, own) = (part.layer, part.timing.own(moment))
                let position = layer.position.value(own: own, scene: moment, inputs)
                return [
                    ("translate", SVGRenderer.Format.point(position)),
                    (
                        "rotate",
                        SVGRenderer.Format.number(layer.rotation.value(at: own, inputs).degrees, decimals: 3)
                    ),
                    ("scale", SVGRenderer.Format.number(layer.scale.value(at: own, inputs).factor, decimals: 4)),
                ].filter { used.contains($0.0) }.map { Function.function($0.0, $0.1) }
            }.joined(separator: " ")
        }
    }
}
