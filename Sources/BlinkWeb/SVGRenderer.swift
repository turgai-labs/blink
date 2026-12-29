@_exported public import BlinkLayout
public import Elementary

// For Foundation's URL, which a typeface or a picture may be given by.
#if canImport(Foundation)
    import struct Foundation.URL
#endif

/// Scenes as SVG drawings that animate themselves with SVG's own animation: no JavaScript, looping.
///
/// A drawing is made from a scene's composition, whose tracks are already in the scene's points: each move becomes a spline
/// animation with the same curve, so it plays exactly, not as samples. Springs, bent and smooth moves and functions of
/// time are sampled; inputs take the values given. Typefaces of our own are embedded, so the page draws what layout
/// measured.
public enum SVGRenderer {
    /// How faithfully a drawing draws glass: as every output does, or frosted, which a browser draws for less.
    public enum GlassDrawing: Hashable {
        /// Bent at its rim, coloured, lit and outlined, as the other outputs draw it.
        case exact
        /// As exact glass, but not bent: what's behind only softened and coloured. Safari, which draws SVG's filters
        /// on the CPU, draws it for about three quarters of what exact glass takes.
        case frosted
    }

    /// A laid-out scene's drawing, as SVG markup, which plays from when it's loaded, looping or once, or with a section
    /// of the page as it's scrolled. With a video in it, it's HTML: the page's own video between two drawings.
    public static func drawing(
        of composition: Composition, playing: Playback = .loop, inputs: Inputs = .none, sampling: SamplesPerSecond = 30,
        glass: GlassDrawing = .exact
    ) -> String {
        drawing(
            of: composition, for: .file, showing: .playing(playing), inputs: inputs, sampling: sampling, glass: glass)
    }

    /// A laid-out scene's drawing at one moment, as SVG markup: a still, with nothing in it of any other moment.
    public static func drawing(
        of composition: Composition, at moment: Moment, inputs: Inputs = .none, glass: GlassDrawing = .exact
    ) -> String {
        drawing(of: composition, for: .file, showing: .still(moment), inputs: inputs, sampling: 30, glass: glass)
    }

    /// What a drawing is written for.
    enum Holder {
        /// A file of its own, one drawing.
        case file
        /// A page, which can hold what moves apart from what doesn't.
        case page
    }

    static func drawing(
        of composition: Composition, for holder: Holder, showing: Drawing.Showing, inputs: Inputs,
        sampling: SamplesPerSecond,
        glass: GlassDrawing
    ) -> String {
        let scene = composition.scene
        // Each picture once, embedded or by its address, in the order of its name, and drawn where it's used.
        let assets = composition.images.sorted { ($0.name, Format.reference($0)) < ($1.name, Format.reference($1)) }
        let imageIDs = Dictionary(
            uniqueKeysWithValues: assets.enumerated().map { ($1, "blink-image-\(Format.drawingName)-\($0)") })
        let pictures = assets.map { asset in
            "<image id=\"\(imageIDs[asset]!)\" width=\"\(asset.pixels.width)\" height=\"\(asset.pixels.height)\" "
                + "preserveAspectRatio=\"none\" href=\"\(Format.reference(asset))\"/>"
        }
        let backdrops = Backdrop.all(in: composition, inputs: inputs)
        let drawing = Drawing(
            keying: Keying(length: scene.length, still: showing.still, sampling: sampling, inputs: inputs),
            showing: showing, scrolling: showing.section.map(Scrolling.init),
            imageIDs: imageIDs,
            backdrops: backdrops,
            copied: Set(backdrops.values.flatMap { $0.levels.flatMap { $0.copied.map(\.identity) } }),
            scene: (scene.size, scene.background), outlines: composition.outlines, glassDrawing: glass,
            lives: showing.still == nil ? composition.seen : [:],
            inStill: showing.still.map { still in
                // A still is one picture: it has what that has.
                var seen: Set<Identity> = []
                composition.picture(at: still, inputs).visit { item in
                    var holder = Identity.scene
                    for step in item.identity.steps {
                        holder = holder.appending(step)
                        seen.insert(holder)
                    }
                }
                return seen
            }, layer: nil, around: showing.still == nil ? composition.shown : [])
        // What the scene needs of typefaces: each carried or named, and ready from the first frame of a drawing that
        // plays.
        let typefaces = scene.resources.typefaces.sorted { $0.name < $1.name }.map { ($0, composition.glyphs(of: $0)) }
        let faces = typefaces.map { Format.fontFace($0, used: $1) }
        let ready = typefaces.map { drawing.ready($0, used: $1, in: composition) }.joined()
        let there = drawing.there(composition.shown)
        let (width, height) = (Format.number(scene.size.width.points), Format.number(scene.size.height.points))
        /// What's defined, and the background: once everything's drawn, as that's when its keyframes are known. One
        /// that's clear is there too, as Chrome works more on a drawing whose only marks move.
        func behind() -> String {
            let rules = faces + (drawing.scrolling?.rules ?? [])
            // An SVG's style is text like any other of its text, in a page too: a `<` in a rule, as in a property's
            // `syntax:"<number>"`, would start a tag there, and Chrome reads a style only up to the first tag in it.
            let definitions =
                (rules.isEmpty ? "" : "<style>\(Format.escaped(rules.joined()))</style>") + pictures.joined()
            let background =
                "<rect width=\"\(width)\" height=\"\(height)\" fill=\"\(Format.color(scene.background))\"/>"
            return (definitions.isEmpty ? "" : "<defs>\(definitions)</defs>")
                + background + ready
        }
        let markup: String
        if case .page = holder, composition.videos.isEmpty, backdrops.isEmpty,
            case let pieces = drawing.parted(composition), pieces.contains(where: \.isApart)
        {
            markup = drawing.page(pieces, definitions: behind(), there: there)
        } else if composition.videos.isEmpty {
            let drawn = composition.layers.map { drawing.layer($0, timing: .scene) }.joined()
            // The root first, as its own keyframes are gathered with the rest's; then what it holds, before it closes.
            let root = element(
                "svg",
                [.plain("xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(width) \(height)\"")]
                    + (there.count > 1 ? [drawing.stepping("visibility", there)] : []))
            markup = root.dropLast("</svg>".count) + behind() + drawn + "</svg>"
        } else {
            drawing.checkVideos()
            let pieces = drawing.pieces(of: composition.layers, timing: .scene)
            markup = drawing.page(pieces, definitions: behind(), there: there)
        }
        return markup.replacing(Format.drawingName, with: Format.hash(markup))
    }
}

/// A scene's drawing as an Elementary component, to place in a page.
public struct SceneSVG: HTML {
    public let composition: Composition
    public let inputs: Inputs
    public let glass: SVGRenderer.GlassDrawing
    public let playing: Playback

    public init(
        _ composition: Composition, playing: Playback = .loop, inputs: Inputs = .none,
        glass: SVGRenderer.GlassDrawing = .exact
    ) {
        self.playing = playing
        (self.composition, self.inputs, self.glass) = (composition, inputs, glass)
    }
    public var body: some HTML {
        HTMLRaw(
            SVGRenderer.drawing(
                of: composition, for: .page, showing: .playing(playing), inputs: inputs, sampling: 30, glass: glass))
    }
}

extension SVGRenderer {
    /// An attribute as its element starts with it, and the animation it carries inside the element when it changes.
    struct Attribute {
        let fixed: String
        let animation: Animation?

        enum Animation {
            /// SVG's own, an element inside the one it moves.
            case element(String)
            /// CSS that follows a page's scrolling.
            case scrolled(CSSCourse, with: Scrolling)
        }

        static func plain(_ fixed: String) -> Attribute { Attribute(fixed: fixed, animation: nil) }
    }

    /// An element with its attributes, the animations they carry, then what it holds.
    static func element(_ tag: String, _ attributes: [Attribute], holding content: String = "") -> String {
        var (names, animations) = ([String](), "")
        var scrolling: Scrolling?
        for attribute in attributes {
            switch attribute.animation {
            case .element(let animation): animations += animation
            case .scrolled(let course, let followed):
                names.append(followed.name(of: course, on: tag))
                scrolling = followed
            case nil: break
            }
        }
        let fixed = attributes.map { $0.fixed.isEmpty ? "" : " " + $0.fixed }.joined()
        guard let scrolling else { return "<\(tag)\(fixed)>\(animations)\(content)</\(tag)>" }
        return "<\(tag)\(fixed) class=\"\(scrolling.className)\" "
            + "style=\"animation-name:\(names.joined(separator: ","))\">\(content)</\(tag)>"
    }

    /// Writes layers as SVG for one scene: how long it lasts, how finely to sample, and the inputs.
    struct Drawing {
        enum Showing {
            case playing(Playback)
            case still(Moment)

            /// The section whose scrolling it follows, if it does.
            var section: ScrollSection? { if case .playing(.scrolling(let section)) = self { section } else { nil } }
            /// The one moment it shows, if it's a still.
            var still: Moment? { if case .still(let moment) = self { moment } else { nil } }
        }

        /// How its values' courses are read.
        let keying: Keying
        let showing: Showing
        var length: Length { keying.length }
        var still: Moment? { keying.still }
        var end: Moment { keying.end }
        var sampling: SamplesPerSecond { keying.sampling }
        var inputs: Inputs { keying.inputs }
        /// What follows the page's scrolling, if it does.
        let scrolling: Scrolling?
        /// The id each picture file is defined under, once for the scene.
        let imageIDs: [ImageAsset: String]
        /// What's behind each glass, by the glass's layer: what it copies, level by level.
        let backdrops: [Identity: Backdrop]
        /// The layers some glass copies, which are drawn with an id to copy them by.
        let copied: Set<Identity>
        /// The scene's size and background, which every glass sees behind all else.
        let scene: (size: Size, background: Blink.Color)
        /// The outline of each glyph its text is drawn with, which glass in the shape of text follows.
        let outlines: [Measure.Glyph.Shape: Layer.Path]
        /// How faithfully glass is drawn.
        let glassDrawing: GlassDrawing
        /// The lives of everything in the scene, as the composition says them: what the drawing has of a thing comes and
        /// goes by that, and by nothing else.
        let lives: [Identity: [Layer.Life]]
        /// For a still, everything that's in its one picture, and all each of those is a part of.
        let inStill: Set<Identity>?
        /// The layer being drawn.
        var layer: Identity?
        /// The stretches what holds this layer is there for: for one nothing holds, those the drawing is.
        var around: [ClosedRange<Moment>]
        /// How much of the space this layer is placed in a mask around it lets through, moment by moment: what's past
        /// it is never seen, so a filter needn't work there.
        var seen: Seen?

        struct Seen {
            let reach: (Moment) -> Rect
            let changes: Changes
        }

        /// A layer, whose own time is read through `timing`: moved to its position, scaled around its anchor, then
        /// drawn from its frame's top left.
        func layer(_ layer: Layer, timing: Timing) -> String {
            var drawing = self
            drawing.layer = layer.identity
            return drawing.drawn(layer, in: timing)
        }

        private func drawn(_ layer: Layer, in holder: Timing) -> String {
            // What never lives isn't in the drawing; the rest is there for its lives, as the scene says them.
            let life = lives(of: [layer])
            guard !life.isEmpty else { return "" }
            let (timing, shows) = (layer.own(holder), there(during: life))
            let opacity = collapsed(keys(layer.opacity, timing: timing).map { Format.number($0.value) })
            let moves = moves(of: layer, timing: timing)
            let drawn: String
            if let (shape, coat) = lone(layer), let carried = carried(moves, opacity: opacity) {
                drawn = self.shape(
                    shape, coat, identity: Layer.Shape.identity(layer.identity, coat: 0), size: layer.size,
                    timing: timing, moved: carried + shows)
            } else {
                // What it holds, and its own filters, are in its own space: the mask's reach is told there. What it
                // holds is there no longer than it is, and says when only where that's less.
                var inside = self
                inside.seen = seen.map { within($0, of: layer, timing: timing) }
                inside.around = life
                let content = inside.content(layer, timing: timing)
                let held = shows.isEmpty ? content : element("g", shows, holding: content)
                drawn = placed(inside.filtered(held, by: layer, timing: timing), by: moves, opacity: opacity)
            }
            // A layer glass copies, under an id to copy it by.
            return copied.contains(layer.identity)
                ? element("g", [.plain("id=\"\(Format.id("blink-layer", layer.identity))\"")], holding: drawn) : drawn
        }

        /// The stretches some layers live for, together: for a still, its one moment when any does then.
        func lives(of layers: [Layer]) -> [ClosedRange<Moment>] {
            guard let still, let inStill else {
                return Composition.joined(layers.flatMap { lives[$0.identity] ?? [] }, until: end)
            }
            var isIn = false
            for layer in layers { layer.visit { isIn = isIn || inStill.contains($0.identity) } }
            return isIn ? [still...still] : []
        }

        /// When something is there, as an element says it: not displayed outside its lives.
        /// Until then it isn't there at all: a browser still works out the masks and filters of what's only hidden.
        /// Nothing for what's there as long as what holds it, nor in a still.
        func there(during life: [ClosedRange<Moment>]) -> [Attribute] {
            guard still == nil, life != around, let first = life.first else { return [] }
            var steps = first.lowerBound > .start ? [(Moment.start, "none")] : []
            for stretch in life {
                steps.append((stretch.lowerBound, "inline"))
                if stretch.upperBound < end { steps.append((stretch.upperBound, "none")) }
            }
            return steps.count > 1 ? [stepping("display", steps)] : []
        }

        /// The one filled shape a layer is, drawn as one element that can carry all that's done to the layer.
        func lone(_ layer: Layer) -> (Layer.Shape, Drawn.Coat)? {
            guard case .shape(let shape) = layer.content, shape.coats.count == 1, shape.coats[0].stroke == nil,
                layer.filters.isEmpty, layer.says == nil
            else { return nil }
            if case .picture = shape.coats[0].paint { return nil }
            return (shape, shape.coats[0])
        }

        /// A layer's moves and its opacity as one element carries them; none when it takes more than one. CSS moves an
        /// element by all of its moves at once while only one of them changes; SVG's own animation takes the place of
        /// all of them, so one that changes has to be the only one.
        private func carried(_ moves: [Move], opacity: Keys<String>) -> [Attribute]? {
            let faded = opacity.values == ["1"] ? [] : [attribute("opacity", opacity)]
            guard !moves.isEmpty else { return faded }
            let changing = moves.filter { $0.keys.values.count > 1 }
            let fixed = moves.map { "\($0.type)(\($0.keys.values[0]))" }.joined(separator: " ")
            guard let move = changing.first else { return faded + [.plain("transform=\"\(fixed)\"")] }
            guard changing.count == 1 else { return nil }
            guard let scrolling else { return moves.count == 1 ? faded + [transform(move.type, move.keys)] : nil }
            let course = CSSCourse(
                "transform",
                move.keys.map { value in
                    moves.map { CSSCourse.function($0.type, $0.keys.values.count > 1 ? value : $0.keys.values[0]) }
                        .joined(separator: " ")
                }, length: length, layer: layer)
            return faded + [Attribute(fixed: "transform=\"\(fixed)\"", animation: .scrolled(course, with: scrolling))]
        }

        /// What a layer draws, moved and faded as the layer is.
        func placed(_ inner: String, by parts: [Move], opacity: Keys<String>) -> String {
            if let carried = carried(parts, opacity: opacity) {
                return carried.isEmpty ? inner : element("g", carried, holding: inner)
            }
            let placed = parts.reversed().reduce(inner) { inner, part in
                element("g", [transform(part.type, part.keys)], holding: inner)
            }
            return opacity.values == ["1"] ? placed : element("g", [attribute("opacity", opacity)], holding: placed)
        }

        /// How far a mask reaches in the space it's placed in, moment by moment: for one made of plain shapes, and
        /// groups of them, the frames of them all. None for any other, which may show past its frame.
        private func reach(of mask: [Layer], timing holder: Timing) -> Seen? {
            let parts = mask.compactMap { corners(of: $0, in: holder) }
            guard !mask.isEmpty, parts.count == mask.count else { return nil }
            return Seen(
                reach: { moment in
                    let all = parts.flatMap { $0.at(moment) }
                    let (xs, ys) = (all.map(\.x), all.map(\.y))
                    return Rect(
                        origin: Point(x: xs.min()!, y: ys.min()!),
                        size: Size(
                            width: Distance(clamping: xs.max()! - xs.min()!),
                            height: Distance(clamping: ys.max()! - ys.min()!)))
                }, changes: .union(parts.map(\.changes)))
        }

        /// The corners of all a mask's layer shows, in the space the layer is placed in: a plain shape's frame, or
        /// those of all a group holds. None for a layer that may show past its frame.
        private func corners(of layer: Layer, in holder: Timing) -> (at: (Moment) -> [Point], changes: Changes)? {
            let timing = layer.own(holder)
            let inner: (at: (Moment) -> [Point], changes: Changes)
            if lone(layer) != nil {
                inner = (
                    { [inputs] moment in
                        let size = layer.size.value(at: timing.own(moment, inputs), inputs)
                        let (width, height) = (size.width.points, size.height.points)
                        return [
                            Point(x: 0, y: 0), Point(x: width, y: 0), Point(x: 0, y: height),
                            Point(x: width, y: height),
                        ]
                    }, timing.onScene(layer.size.changes, until: end, inputs)
                )
            } else if case .group(let layers) = layer.content, layer.filters.isEmpty, !layers.isEmpty {
                let parts = layers.compactMap { corners(of: $0, in: timing) }
                guard parts.count == layers.count else { return nil }
                inner = ({ moment in parts.flatMap { $0.at(moment) } }, .union(parts.map(\.changes)))
            } else {
                return nil
            }
            let own = Changes.union([
                timing.onScene(layer.rotation.changes.union(layer.scale.changes), until: end, inputs),
                layer.position.changes(timing, until: end, inputs), layer.anchor.changes(timing, until: end, inputs),
            ])
            return (
                { [inputs] moment in
                    let own = timing.own(moment, inputs)
                    let position = layer.position.value(own: own, scene: moment, inputs)
                    let anchor = layer.anchor.value(own: own, scene: moment, inputs)
                    let (turn, scale) = (
                        layer.rotation.value(at: own, inputs), layer.scale.value(at: own, inputs).factor
                    )
                    return inner.at(moment).map { corner in
                        let (x, y) = ((corner.x - anchor.x) * scale, (corner.y - anchor.y) * scale)
                        return Point(
                            x: position.x + turn.cosine * x - turn.sine * y,
                            y: position.y + turn.sine * x + turn.cosine * y)
                    }
                }, inner.changes.union(own)
            )
        }

        /// A mask's reach as it is in a layer's own space: the frame around it there, as the layer is moved, scaled and
        /// turned.
        private func within(_ seen: Seen, of layer: Layer, timing: Timing) -> Seen {
            let own = Changes.union([
                timing.onScene(layer.rotation.changes.union(layer.scale.changes), until: end, inputs),
                layer.position.changes(timing, until: end, inputs), layer.anchor.changes(timing, until: end, inputs),
            ])
            return Seen(
                reach: { [inputs] moment in
                    let at = timing.own(moment, inputs)
                    let position = layer.position.value(own: at, scene: moment, inputs)
                    let anchor = layer.anchor.value(own: at, scene: moment, inputs)
                    let turn = layer.rotation.value(at: at, inputs)
                    let scale = max(layer.scale.value(at: at, inputs).factor, 0.000001)
                    let reach = seen.reach(moment)
                    let (width, height) = (reach.size.width.points, reach.size.height.points)
                    let corners = [(0, 0), (width, 0), (0, height), (width, height)].map { corner -> Point in
                        let (x, y) = (reach.origin.x + corner.0 - position.x, reach.origin.y + corner.1 - position.y)
                        return Point(
                            x: (turn.cosine * x + turn.sine * y) / scale + anchor.x,
                            y: (turn.cosine * y - turn.sine * x) / scale + anchor.y)
                    }
                    let (xs, ys) = (corners.map(\.x), corners.map(\.y))
                    return Rect(
                        origin: Point(x: xs.min()!, y: ys.min()!),
                        size: Size(
                            width: Distance(clamping: xs.max()! - xs.min()!),
                            height: Distance(clamping: ys.max()! - ys.min()!)))
                }, changes: seen.changes.union(own))
        }

        /// Where a filter works, in its layer's own space: all it could reach, `whole`, unless a mask around the layer
        /// lets less through. Then it's only that, and as far past it as the filter spreads, following the mask as it
        /// moves: a browser works over all of a filter's area, seen or not. The mask may be around any layer above.
        private func region(of whole: Rect, spread: Double, layer: Layer, timing: Timing) -> [Attribute] {
            func fixed(_ rect: Rect) -> [Attribute] {
                [
                    .plain(
                        "filterUnits=\"userSpaceOnUse\" x=\"\(Format.number(rect.origin.x))\" "
                            + "y=\"\(Format.number(rect.origin.y))\" width=\"\(Format.number(rect.size.width.points))\" "
                            + "height=\"\(Format.number(rect.size.height.points))\"")
                ]
            }
            guard let seen else { return fixed(whole) }
            typealias Sides = (left: Double, top: Double, right: Double, bottom: Double)
            let ends = (
                left: whole.origin.x, top: whole.origin.y, right: whole.origin.x + whole.size.width.points,
                bottom: whole.origin.y + whole.size.height.points
            )
            let sides = keying.sampled(at: seen.changes) { moment -> Sides in
                let reach = seen.reach(moment)
                return (
                    max(ends.left, (reach.origin.x - spread).rounded(.down)),
                    max(ends.top, (reach.origin.y - spread).rounded(.down)),
                    min(ends.right, (reach.origin.x + reach.size.width.points + spread).rounded(.up)),
                    min(ends.bottom, (reach.origin.y + reach.size.height.points + spread).rounded(.up))
                )
            }
            // From each sample to the next it reaches as far as either does, so nothing seen on the way is left out.
            let held = sides.values.indices.map { index -> Sides in
                let (now, next) = (sides.values[index], sides.values[min(index + 1, sides.values.count - 1)])
                return (
                    min(now.left, next.left), min(now.top, next.top), max(now.right, next.right),
                    max(now.bottom, next.bottom)
                )
            }
            func attribute(_ name: String, _ value: (Sides) -> Double) -> Attribute {
                stepping(
                    name,
                    zip(sides.moments, held).reduce(into: []) { steps, side in
                        let value = Format.number(value(side.1))
                        if steps.last?.1 != value { steps.append((side.0, value)) }
                    })
            }
            return [
                .plain("filterUnits=\"userSpaceOnUse\""), attribute("x", \.left), attribute("y", \.top),
                attribute("width") { max(1, $0.right - $0.left) }, attribute("height") { max(1, $0.bottom - $0.top) },
            ]
        }

        /// One of a layer's moves, as SVG names it.
        typealias Move = (type: String, keys: Keys<String>)

        /// What puts a layer in its holder, the outermost first; nothing for one that never does anything.
        func moves(of layer: Layer, timing: Timing) -> [Move] {
            let scale = keys(layer.scale, timing: timing)
            // What it's anchored on is written as finely as it's magnified, or it would shake.
            let decimals = scale.values.contains { $0.factor > 10 } ? 4 : 2
            let turned = collapsed(
                keys(layer.rotation, timing: timing).map { Format.number($0.degrees, decimals: 3) })
            let scaled = collapsed(scale.map { Format.number($0.factor) })
            let place = keys(layer.position, timing: timing)
            let corner = keys(layer.anchor.mapLinearly { Point(x: -$0.x, y: -$0.y) }, timing: timing)
            // With nothing between them, two moves are one.
            if turned.values == ["0"], scaled.values == ["1"], corner.values.count == 1 {
                let still = corner.values[0]
                let moved = collapsed(place.map { Format.point(Point(x: $0.x + still.x, y: $0.y + still.y)) })
                return moved.values == ["0,0"] ? [] : [("translate", moved)]
            }
            let all: [(type: String, keys: Keys<String>, none: String)] = [
                ("translate", collapsed(place.map { Format.point($0) }), "0,0"),
                ("rotate", turned, "0"),
                ("scale", scaled, "1"),
                ("translate", collapsed(corner.map { Format.point($0, decimals: decimals) }), "0,0"),
            ]
            return all.filter { $0.keys.values != [$0.none] }.map { ($0.type, $0.keys) }
        }

        /// A layer's drawing with its filters on it, the first innermost: each a group drawn through an SVG filter,
        /// in the layer's own space, so it's scaled and turned with the layer. A filter reaches as far past the
        /// layer's frame as it spreads, and as far again as the frame is big, for what the layer holds outside it.
        private func filtered(_ inner: String, by layer: Layer, timing: Timing) -> String {
            guard !layer.filters.isEmpty else { return inner }
            let sizes = keys(layer.size, timing: timing).values
            let (width, height) = (
                sizes.map(\.width.points).max() ?? 0, sizes.map(\.height.points).max() ?? 0
            )
            return layer.filters.enumerated().reduce(inner) { inner, filter in
                let id = "\(Format.id("blink-filter", layer.identity))-\(filter.offset)"
                let radius: Keys<Distance>
                let (primitive, reach): (String, Double)
                switch filter.element {
                case .blur(let animated):
                    radius = keys(animated, timing: timing)
                    primitive = element(
                        "feGaussianBlur", [attribute("stdDeviation", radius.map { Format.number($0.points) })])
                    reach = 0
                case .shadow(let color, let animated, let offset):
                    radius = keys(animated, timing: timing)
                    primitive = element(
                        "feDropShadow",
                        [
                            .plain("dx=\"\(Format.number(offset.x))\" dy=\"\(Format.number(offset.y))\""),
                            attribute("stdDeviation", radius.map { Format.number($0.points) }),
                            attribute("flood-color", keys(color, timing: timing).map(Format.color)),
                        ])
                    reach = max(abs(offset.x), abs(offset.y))
                case .glass(let look):
                    // Glass is drawn of its own: what's behind it copied, and filtered through its shape.
                    return glass(look, over: inner, layer: layer, filter: filter.offset, timing: timing)
                // A group is one picture in SVG already: its opacity is on the group, and fades all of it together.
                case .whole: return inner
                }
                // A Gaussian is as good as nothing three deviations out.
                let spread = 3 * (radius.values.map(\.points).max() ?? 0) + reach
                let margin = spread + max(width, height)
                let whole = Rect(
                    origin: Point(x: -margin, y: -margin),
                    size: Size(
                        width: Distance(clamping: width + 2 * margin), height: Distance(clamping: height + 2 * margin)))
                let region = self.region(of: whole, spread: spread, layer: layer, timing: timing)
                return element("filter", [.plain("id=\"\(id)\"")] + region, holding: primitive)
                    + element("g", [.plain("filter=\"url(#\(id))\"")], holding: inner)
            }
        }

        private func content(_ layer: Layer, timing: Timing) -> String {
            // Letters painted as shapes, with what they say over them as text that isn't seen, to select and read aloud.
            drawn(layer, timing: timing) + (layer.says.map { said($0, identity: layer.identity, timing: timing) } ?? "")
        }

        private func drawn(_ layer: Layer, timing: Timing) -> String {
            switch layer.content {
            case .text(let text): return self.text(text, timing: timing)
            case .line(let line): return self.line(line, identity: layer.identity, timing: timing)
            case .shape(let shape):
                return shape.coats.enumerated().map { index, coat in
                    self.shape(
                        shape, coat, identity: Layer.Shape.identity(layer.identity, coat: index),
                        size: layer.size, timing: timing)
                }.joined()
            case .group(let layers): return layers.map { self.layer($0, timing: timing) }.joined()
            case .masked(let layers, let mask):
                var through = self
                through.seen = reach(of: mask, timing: timing)
                return definitions(of: mask, of: layer.identity, timing: timing)
                    + masked(
                        layers.map { through.layer($0, timing: timing) }.joined(), through: mask, of: layer.identity,
                        timing: timing)
            }
        }

        /// Where a paint is over the scene, in its layer's space: a gradient's rectangle, and the one a picture covers.
        struct Area {
            let frame: Keys<Rect>
            let drawn: Keys<Rect>
        }

        /// A shape's: its frame, and all of its edge that's drawn past it.
        func area(of coat: Drawn.Coat, in size: Animated<Size>, timing: Timing) -> Area {
            func drawn(_ own: Moment) -> Rect {
                Rect(origin: .zero, size: size.value(at: own, inputs))
                    .outset(coat.stroke.map { $0.width.value(at: own, inputs).points / 2 } ?? 0)
            }
            let isStill = size.isConstant && coat.stroke?.width.isConstant ?? true
            // Which side a picture is held by can change on the way, so it's followed moment by moment.
            let isPicture = if case .picture = coat.paint { true } else { false }
            return Area(
                frame: keys(size, timing: timing).map { Rect(origin: .zero, size: $0) },
                drawn: isStill || !isPicture
                    ? .constant(drawn(.start))
                    : sampled(at: [size.changes, coat.stroke?.width.changes ?? .none], on: timing) {
                        drawn(timing.own($0, inputs))
                    })
        }

        /// How a shape in a frame is painted, inside or along all of its edge: its gradient or picture, defined beside it,
        /// if it's one, and its attributes.
        private func painted(_ coat: Drawn.Coat, identity: Identity, area: Area, timing: Timing)
            -> (definition: String, attributes: [Attribute])
        {
            guard let stroke = coat.stroke else {
                return painted(coat.paint, as: "fill", identity: identity, area: area, timing: timing)
            }
            let (definition, paint) = painted(coat.paint, as: "stroke", identity: identity, area: area, timing: timing)
            let cap =
                switch stroke.cap {
                case .butt: "butt"
                case .round: "round"
                case .square: "square"
                }
            return (
                definition,
                [.plain("fill=\"none\" stroke-linejoin=\"round\" stroke-linecap=\"\(cap)\"")] + paint + [
                    attribute("stroke-width", keys(stroke.width, timing: timing).map { Format.number($0.points) })
                ]
            )
        }

        /// A paint as the attribute it's given in, `fill` or `stroke`.
        private func painted(
            _ paint: Paint, as name: String, identity: Identity, area: Area, timing: Timing
        )
            -> (definition: String, attributes: [Attribute])
        {
            switch paint {
            case .picture(let picture):
                let id = Format.id("blink-picture", identity)
                return (
                    pattern(picture, id: id, over: area.drawn),
                    [.plain("\(name)=\"url(#\(id))\"")]
                )
            case .color(let color): return ("", [attribute(name, keys(color, timing: timing).map(Format.color))])
            case .gradient(let gradient):
                // In the frame's own space, as the other renderers draw it: its ends are points of the frame.
                let id = Format.id("blink-gradient", identity)
                func end(_ anchor: Anchor, _ axis: String) -> [Attribute] {
                    [
                        attribute("x\(axis)", area.frame.map { Format.number($0.point(at: anchor).x) }),
                        attribute("y\(axis)", area.frame.map { Format.number($0.point(at: anchor).y) }),
                    ]
                }
                let stops = gradient.stops.map { stop in
                    element(
                        "stop",
                        [
                            .plain("offset=\"\(Format.number(stop.location))\""),
                            attribute("stop-color", keys(stop.color, timing: timing).map(Format.color)),
                        ])
                }
                return (
                    element(
                        "linearGradient",
                        [.plain("id=\"\(id)\" gradientUnits=\"userSpaceOnUse\"")] + end(gradient.start, "1")
                            + end(gradient.end, "2"), holding: stops.joined()), [.plain("\(name)=\"url(#\(id))\"")]
                )
            }
        }

        /// A picture as an edge's paint: one tile over all that's ever drawn, with the picture where it is.
        private func pattern(_ picture: PicturePaint, id: String, over area: Keys<Rect>) -> String {
            let tile = area.values.dropFirst().reduce(area.values[0]) { $0.joined($1) }
            return element(
                "pattern",
                [
                    .plain(
                        "id=\"\(id)\" patternUnits=\"userSpaceOnUse\" x=\"\(Format.number(tile.origin.x))\" "
                            + "y=\"\(Format.number(tile.origin.y))\" width=\"\(Format.number(tile.size.width.points))\" "
                            + "height=\"\(Format.number(tile.size.height.points))\"")
                ], holding: self.picture(picture, over: area, from: tile.origin))
        }

        /// A picture over a rectangle, all of it: the file's, a pixel a point, scaled to where it's drawn, counted from a
        /// corner.
        private func picture(_ picture: PicturePaint, over area: Keys<Rect>, from corner: Point = .zero) -> String {
            guard case .image(let asset) = picture.source else {
                preconditionFailure(
                    "\(layer.map { "\($0): " } ?? "")a video in a mask or along an edge can't be drawn in a page")
            }
            let href = "href=\"#\(imageIDs[asset]!)\""
            let (move, scale) = placement(of: picture, over: area, from: corner)
            guard move.values.count > 1 else {
                return "<use \(href) transform=\"translate(\(move.values[0])) scale(\(scale.values[0]))\"/>"
            }
            return element(
                "g", [transform("translate", move)],
                holding: element("g", [transform("scale", scale)], holding: "<use \(href)/>"))
        }

        /// How a picture a pixel a point is moved and scaled to cover a rectangle, counted from a corner.
        func placement(of picture: PicturePaint, over area: Keys<Rect>, from corner: Point = .zero)
            -> (move: Keys<String>, scale: Keys<String>)
        {
            let (width, height) = picture.pixels
            let places = area.map { picture.place(over: $0) }
            return (
                places.map { Format.point(Point(x: $0.origin.x - corner.x, y: $0.origin.y - corner.y)) },
                places.map {
                    Format.number($0.size.width.points / Double(width), decimals: 6) + ","
                        + Format.number($0.size.height.points / Double(height), decimals: 6)
                }
            )
        }

        /// Whether a coat is a picture and nothing of it is cut off, in a rectangle that holds its size.
        func whole(_ outline: Animated<Outline>, _ coat: Drawn.Coat, size: Animated<Size>) -> PicturePaint? {
            guard case .picture(let picture) = coat.paint, coat.stroke == nil, outline.isConstant, size.isConstant
            else {
                return nil
            }
            let frame = size.value(at: .start, inputs)
            let drawn = picture.place(in: frame)
            guard case .rect(.zero, frame, .zero) = outline.value(at: .start, inputs).geometry(in: frame),
                drawn.origin.x > -0.000_1, drawn.origin.y > -0.000_1
            else { return nil }
            return picture
        }

        /// What letters painted as shapes say, as text over them that isn't seen. It's in whatever font the page has, as its
        /// own isn't worth loading for it, each line stretched to be as wide as the letters under it.
        private func said(_ text: Layer.Text, identity: Identity, timing: Timing) -> String {
            let look =
                "fill=\"transparent\" font-family=\"sans-serif\" font-size=\"\(Format.number(text.font.size.points))\""
            func stretched(to width: Distance) -> String {
                "textLength=\"\(Format.number(width.points))\" lengthAdjust=\"spacingAndGlyphs\""
            }
            if let (path, start) = text.path {
                guard let line = text.lines.first else { return "" }
                let id = Format.id("blink-path", identity)
                let length = path.length
                let offset = keys(start, timing: timing).map { Format.number($0 * length) }
                return "<defs><path id=\"\(id)\" d=\"\(Format.path(path))\"/></defs>"
                    + element(
                        "text", [.plain(look)],
                        holding: element(
                            "textPath",
                            [
                                .plain("href=\"#\(id)\" \(stretched(to: line.size.width))"),
                                attribute("startOffset", offset),
                            ], holding: Format.escaped(line.string)))
            }
            let spans = text.lines.map { line in
                let left = line.center.x - line.size.width.points / 2
                let baseline = line.center.y - line.size.height.points / 2 + line.baseline.points
                return element(
                    "tspan",
                    [
                        .plain(
                            "x=\"\(Format.number(left))\" y=\"\(Format.number(baseline))\" "
                                + stretched(to: line.size.width))
                    ], holding: Format.escaped(line.string))
            }
            return element("text", [.plain(look)], holding: spans.joined())
        }

        /// Text in its frame: each line where layout put it, as a span of its own, so the page draws the lines the
        /// renderer's engine broke, not lines of its own.
        private func text(_ text: Layer.Text, timing: Timing) -> String {
            let family =
                switch text.font.face {
                case .system: "system-ui, -apple-system, sans-serif"
                case .typeface(let face): face.name
                }
            let look: [Attribute] = [
                .plain(
                    "font-family=\"\(family)\" font-size=\"\(Format.number(text.font.size.points))\" "
                        + "font-weight=\"\(Format.number(text.font.weight.value))\""),
                attribute("fill", keys(text.color, timing: timing).map(Format.color)),
            ]
            // Each piece from its left and on its baseline, both as the renderer's engine measured them, so no browser guesses,
            // and, while the text is revealed, as opaque as its share of the fraction shown.
            let pieces = text.pieces
            if let path = text.path { return element("g", look, holding: along(path.start, text, timing: timing)) }
            let spans = pieces.map { piece in
                let baseline = piece.center.y - piece.size.height.points / 2 + piece.baseline.points
                // From its left, where the renderer's engine starts it: a page centring it would centre its own measure.
                let left = piece.center.x - piece.size.width.points / 2
                // Each piece's opacity bends where its share of the fraction begins and ends, which a track's own
                // keys can't hold: followed moment by moment, sampled.
                let shown = text.reveal.map { reveal in
                    attribute(
                        "fill-opacity",
                        keys(
                            Animated<Opacity>.function(changing: reveal.fraction.changes) { moment, _ in
                                Layer.Text.opacity(
                                    ofPieceAt: piece.place, of: text.revealedPieces,
                                    showing: reveal.fraction.value(at: moment, inputs))
                            }, timing: timing
                        ).map { Format.number($0.value) })
                }
                let runs = self.runs(of: piece, from: left, on: baseline)
                if runs.count == 1 {
                    return element("tspan", [.plain(runs[0].place)] + (shown.map { [$0] } ?? []), holding: runs[0].text)
                }
                let inside = runs.map { element("tspan", [.plain($0.place)], holding: $0.text) }.joined()
                return shown.map { element("tspan", [$0], holding: inside) } ?? inside
            }
            // Every space counts: each character has its own place.
            return element("text", look + [.plain("xml:space=\"preserve\"")], holding: spans.joined())
        }

        /// A piece's text in runs, each with where it's set. A browser may space a font apart from the engine layout measures
        /// with, as Safari does where it leaves out kerning, so every character has its own place from layout, a list of
        /// them for a run; those drawn joined, as a ligature, are a run with one place. A piece that's one such run is
        /// stretched to be as wide as layout measured it: room between its characters would part them.
        private func runs(of piece: Layer.Text.Piece, from left: Double, on baseline: Double) -> [(
            place: String, text: String
        )] {
            func place(_ xs: [Double]) -> String {
                "x=\"\(xs.map { Format.number(left + $0) }.joined(separator: " "))\" y=\"\(Format.number(baseline))\""
            }
            guard piece.parts.count > 1 else {
                let length =
                    piece.string.count > 1
                    ? " textLength=\"\(Format.number(piece.size.width.points))\" lengthAdjust=\"spacingAndGlyphs\"" : ""
                return [(place([0]) + length, Format.escaped(piece.string))]
            }
            var runs: [(xs: [Double], text: String, isJoined: Bool)] = []
            for part in piece.parts {
                let isJoined = part.string.utf16.count > 1
                if !isJoined, let last = runs.last, !last.isJoined {
                    runs[runs.count - 1].xs.append(part.start)
                    runs[runs.count - 1].text += part.string
                } else {
                    runs.append(([part.start], part.string, isJoined))
                }
            }
            return runs.map { (place($0.xs), Format.escaped($0.text)) }
        }

        /// Text set along a path: each character where layout places it, moved to its middle and turned there, as
        /// its own text drawn from its left and on its baseline. While the text's start along the path moves, where
        /// each is and how it's turned are followed moment by moment; beyond either end of the path, it's hidden.
        private func along(_ start: Animated<Double>, _ text: Layer.Text, timing: Timing) -> String {
            text.pieces.map { piece in
                let course: Keys<(center: Point, rotation: Angle)?> =
                    if case .constant(let start) = start {
                        .constant(text.placed(piece, startingAt: start))
                    } else {
                        sampled(at: [start.changes], on: timing) {
                            text.placed(piece, startingAt: start.value(at: timing.own($0, inputs), inputs))
                        }
                    }
                let shown = course.map { $0 == nil ? "hidden" : "visible" }
                // Turned the shortest way from one key to the next, as the text goes round.
                var turned: [Double] = []
                for placed in course.values {
                    let degrees = placed?.rotation.degrees ?? turned.last ?? 0
                    let last = turned.last ?? degrees
                    turned.append(degrees + 360 * ((last - degrees) / 360).rounded())
                }
                let rotation = course.with(turned)
                let opacity = text.reveal.map { reveal in
                    attribute(
                        "fill-opacity",
                        keys(
                            Animated<Opacity>.function(changing: reveal.fraction.changes) { moment, _ in
                                Layer.Text.opacity(
                                    ofPieceAt: piece.place, of: text.revealedPieces,
                                    showing: reveal.fraction.value(at: moment, inputs))
                            }, timing: timing
                        ).map { Format.number($0.value) })
                }
                let glyph = element(
                    "text",
                    [
                        .plain(
                            "x=\"\(Format.number(-piece.size.width.points / 2))\" "
                                + "y=\"\(Format.number(piece.baseline.points - piece.size.height.points / 2))\"")
                    ] + stepping("visibility", shown, none: "visible") + (opacity.map { [$0] } ?? []),
                    holding: Format.escaped(piece.string))
                let turning = element("g", [transform("rotate", rotation.map { Format.number($0) })], holding: glyph)
                return element(
                    "g",
                    [
                        transform(
                            "translate",
                            course.map { placed in
                                let center = placed?.center ?? piece.center
                                return "\(Format.number(center.x)) \(Format.number(center.y))"
                            })
                    ], holding: turning)
            }.joined()
        }

        /// What a shape is over the scene as rounded rectangles, one at each of its size's keys or moment by moment; none
        /// when it's ever anything else.
        func rectangles(_ outline: Animated<Outline>, size: Animated<Size>, timing: Timing) -> Keys<Rounded>? {
            func rounded(_ outline: Outline, _ size: Size) -> Rounded? {
                guard case .rect(let origin, let filled, let radius) = outline.geometry(in: size) else { return nil }
                return Rounded(origin: origin, size: filled, radius: radius)
            }
            let sizes = keys(size, timing: timing)
            if case .constant(let still) = outline, sizes.values.count == 1 {
                return rounded(still, sizes.values[0]).map { .constant($0) }
            }
            // Cheaply, before working out every moment: whether it's a rounded rectangle wherever its course changes.
            guard
                ([.start] + outline.changes.moments).allSatisfy({
                    rounded(outline.value(at: $0, inputs), sizes.values[0]) != nil
                })
            else { return nil }
            let all = sampled(at: [outline.changes, size.changes], on: timing) { moment in
                rounded(
                    outline.value(at: timing.own(moment, inputs), inputs),
                    size.value(at: timing.own(moment, inputs), inputs))
            }
            let values = all.values.compactMap { $0 }
            return values.count == all.values.count
                ? all.with(values) : nil
        }
        struct Rounded: Hashable {
            let origin: Point
            let size: Size
            let radius: Distance
        }

        /// A shape that's always a rounded rectangle, as a rectangle SVG draws exactly.
        private func rounded(
            _ outline: Animated<Outline>, _ coat: Drawn.Coat, identity: Identity, size: Animated<Size>, timing: Timing,
            moved: [Attribute]
        ) -> String? {
            guard let rects = rectangles(outline, size: size, timing: timing) else { return nil }
            if let stroke = coat.stroke {
                guard case .constant(let from) = stroke.trim.from, case .constant(let to) = stroke.trim.to, from <= 0,
                    to >= 1
                else { return nil }
            }
            let (definition, paint) = painted(
                coat, identity: identity, area: area(of: coat, in: size, timing: timing), timing: timing)
            // While it fills the frame its size is the frame's, whose own keys are exact.
            let frame = keys(size, timing: timing)
            let fills = rects.values.indices.allSatisfy { index in
                let whole = size.value(at: timing.own(rects.moments[index], inputs), inputs)
                return rects.values[index].origin == .zero && rects.values[index].size == whole
            }
            let place: [Attribute] =
                fills
                ? [
                    attribute("width", frame.map { Format.number($0.width.points) }),
                    attribute("height", frame.map { Format.number($0.height.points) }),
                ]
                : [
                    attribute("x", collapsed(rects.map { Format.number($0.origin.x) })),
                    attribute("y", collapsed(rects.map { Format.number($0.origin.y) })),
                    attribute("width", collapsed(rects.map { Format.number($0.size.width.points) })),
                    attribute("height", collapsed(rects.map { Format.number($0.size.height.points) })),
                ]
            return definition
                + element(
                    "rect", place + [attribute("rx", rects.map { Format.number($0.radius.points) })] + paint + moved)
        }

        /// A shape's outline over the scene. SVG blends two paths of the same segments point by point, as outlines blend,
        /// so each move is its two ends made alike and its curve. An outline whose next move takes other segments is
        /// there twice at that moment, as each move has it.
        func paths(_ shape: Layer.Shape, size: Animated<Size>, timing: Timing) -> Keys<Layer.Path> {
            let still = size.value(at: timing.own(.start, inputs), inputs)
            // In a frame that changes too, what it is there moment by moment.
            let outlines =
                size.isConstant
                ? keys(shape.outline, sampling: shape.drawn, timing: timing)
                : sampled(at: [shape.outline.changes, size.changes], on: timing) { moment in
                    let own = timing.own(moment, inputs)
                    let geometry = shape.geometry(at: own, inputs, in: size.value(at: own, inputs))
                    return Outline { _ in geometry }
                }
            guard outlines.values.count > 1 else { return .constant(Layer.Path(outlines.values[0].path(in: still))) }
            let moves = outlines.values.indices.dropLast().map { index in
                let ends = Outline.alike(outlines.values[index], outlines.values[index + 1], in: still)
                return (from: Layer.Path(ends.from), to: Layer.Path(ends.to))
            }
            var course = Keys.constant(moves[0].from)
            for (index, move) in moves.enumerated() {
                if Format.path(course.values[course.values.count - 1]) != Format.path(move.from) {
                    course.add(outlines.moments[index], move.from, .linear)
                }
                course.add(outlines.moments[index + 1], move.to, outlines.curves[index])
            }
            return course
        }

        /// A shape in its frame: filled, or stroked. A trimmed stroke is drawn a subpath at a time, each on a path a
        /// length of 1 long with SVG's own dash, showing its part of the fractions shown, so its trim runs across all
        /// its subpaths as the other renderers' does. A shape in a clip is `moved` itself, with no group to move it.
        func shape(
            _ shape: Layer.Shape, _ coat: Drawn.Coat, identity: Identity, size: Animated<Size>, timing: Timing,
            moved: [Attribute] = []
        ) -> String {
            let outline = shape.outline
            if let picture = whole(outline, coat, size: size) {
                return self.picture(picture, over: area(of: coat, in: size, timing: timing).drawn)
            }
            // Filling a shape, a picture is cut to it as geometry, which browsers draw sharper and faster than a pattern.
            if case .picture(let picture) = coat.paint, coat.stroke == nil {
                let id = Format.id("blink-picture", identity)
                let inside = self.shape(
                    shape, Drawn.Coat(.color(.constant(.white))), identity: identity, size: size, timing: timing)
                return element("clipPath", [.plain("id=\"\(id)\"")], holding: inside)
                    + element(
                        "g", [.plain("clip-path=\"url(#\(id))\"")],
                        holding: self.picture(picture, over: area(of: coat, in: size, timing: timing).drawn))
            }
            if let rect = rounded(outline, coat, identity: identity, size: size, timing: timing, moved: moved) {
                return rect
            }
            let paths = paths(shape, size: size, timing: timing)
            let (definition, look) = painted(
                coat, identity: identity, area: area(of: coat, in: size, timing: timing), timing: timing)
            if scrolling != nil, coat.stroke == nil, collapsed(paths.map(Format.path)).values.count > 1 {
                return definition + clipped(to: paths, look + moved)
            }
            let d = attribute("d", collapsed(paths.map(Format.path)))
            guard let trim = coat.stroke?.trim else { return definition + element("path", [d] + look + moved) }
            if case .constant(let from) = trim.from, case .constant(let to) = trim.to, from <= 0, to >= 1 {
                return definition + element("path", look + [d])
            }
            func clamped(_ fraction: Double) -> Double { fraction.isFinite ? min(1, max(0, fraction)) : 0 }
            // Each subpath an element, trimmed by where it is in the whole outline as that is at the moment.
            let still = paths.values.count == 1 ? paths.values[0].subpaths.map(\.length) : nil
            func lengths(at moment: Moment) -> [Double] {
                still
                    ?? {
                        let size = size.value(at: moment, inputs)
                        return Layer.Path(shape.geometry(at: moment, inputs, in: size).path(in: size)).subpaths.map(
                            \.length)
                    }()
            }
            let pieces = paths.map(\.subpaths)
            let count = pieces.values.map(\.count).max() ?? 0
            // The part of each subpath the trim shows, as fractions of it: all of them at once at each moment.
            let trimmed = [trim.from.changes, trim.to.changes, shape.outline.changes, size.changes]
            let parts = sampled(at: trimmed, on: timing) { scene -> [(from: Double, to: Double)] in
                let moment = timing.own(scene, inputs)
                let (a, b) = (clamped(trim.from.value(at: moment, inputs)), clamped(trim.to.value(at: moment, inputs)))
                let lengths = lengths(at: moment)
                let total = lengths.reduce(0, +)
                var before = 0.0
                return (0..<count).map { index in
                    guard index < lengths.count, lengths[index] > 0 else { return (0, 0) }
                    defer { before += lengths[index] }
                    func local(_ fraction: Double) -> Double { clamped((fraction * total - before) / lengths[index]) }
                    return (local(min(a, b)), local(max(a, b)))
                }
            }
            return definition
                + (0..<count).map { index in
                    let piece = pieces.map { index < $0.count ? Format.path($0[index]) : "M 0,0" }
                    let from = parts.map { $0[index].from }
                    let shown = parts.map { $0[index].to - $0[index].from }
                    return element(
                        "path",
                        look + showing(shown) + [
                            attribute("d", collapsed(piece)), .plain("pathLength=\"1\""),
                            attribute("stroke-dasharray", shown.map { "\(Format.number($0, decimals: 4)) 1" }),
                            attribute("stroke-dashoffset", from.map { Format.number(-$0, decimals: 4) }),
                        ])
                }.joined()
        }

        /// A line: its path, drawn on with SVG's own dash on a path a length of 1 long. Exact while its points hold still
        /// and it has no arrowheads, since the part that shows is then the trim's tracks, scaled; otherwise followed
        /// moment by moment, sampled, as SVG can't place a mark at a dash's end.
        private func line(_ line: Layer.Line, identity: Identity, timing: Timing) -> String {
            let isStill = line.points.allSatisfy { $0.constant != nil }
            let drawings =
                isStill && line.arrows == nil && line.coat.stroke?.width.isConstant ?? true
                ? .constant(line.drawing(at: .start, scene: .start, inputs))
                : keying.sampled(at: line.changes(timing, until: end, inputs)) { moment in
                    line.drawing(at: timing.own(moment, inputs), scene: moment, inputs)
                }
            let areas = drawings.map(\.area)
            let area = Area(frame: areas, drawn: areas)
            let (definition, paint) = painted(line.coat, identity: identity, area: area, timing: timing)
            let look = paint + [.plain("pathLength=\"1\"")]
            if isStill, line.arrows == nil {
                let path = line.drawing(at: .start, scene: .start, inputs).path
                let length = path.length
                let (before, after) = (line.insets.start.points, line.insets.end.points)
                let usable = max(0, length - before - after)
                func shown(_ fraction: Animated<Double>) -> Animated<Double> {
                    fraction.map { length > 0 ? (before + min(1, max(0, $0)) * usable) / length : 0 }
                }
                let (from, to) = (shown(line.trim.from), shown(line.trim.to))
                let dash: Animated<Double> =
                    if case .constant(let fixed) = from {
                        to.mapLinearly { $0 - fixed }
                    } else if case .constant(let fixed) = to {
                        from.mapLinearly { fixed - $0 }
                    } else {
                        .function(changing: to.changes.union(from.changes)) { moment, inputs in
                            to.value(at: moment, inputs) - from.value(at: moment, inputs)
                        }
                    }
                let shown = keys(dash, timing: timing)
                return definition
                    + element(
                        "path",
                        look + showing(shown) + [
                            .plain("d=\"\(Format.path(path))\""),
                            attribute("stroke-dasharray", shown.map { "\(Format.number($0, decimals: 4)) 1" }),
                            attribute(
                                "stroke-dashoffset", keys(from, timing: timing).map { Format.number(-$0, decimals: 4) }),
                        ])
            }
            let stroke = element(
                "path",
                look + showing(drawings.map { $0.to - $0.from }) + [
                    attribute("d", drawings.map { Format.path($0.path) }),
                    attribute("stroke-dasharray", drawings.map { "\(Format.number($0.to - $0.from, decimals: 4)) 1" }),
                    attribute("stroke-dashoffset", drawings.map { Format.number(-$0.from, decimals: 4) }),
                ])
            guard let arrows = line.arrows else { return definition + stroke }
            // Each arrowhead as a triangle following its end; one that doesn't show is folded to a point.
            let fill = painted(line.coat.paint, as: "fill", identity: identity, area: area, timing: timing).attributes
            let ends: [(Layer.Drawing) -> [Point]?] =
                switch arrows.ends {
                case .start: [\.startArrowhead]
                case .end: [\.endArrowhead]
                case .both: [\.startArrowhead, \.endArrowhead]
                }
            let heads = ends.map { head in
                element(
                    "polygon",
                    fill + [
                        attribute(
                            "points",
                            drawings.map { drawing in
                                (head(drawing) ?? Array(repeating: drawing.path.start, count: 3)).map(Format.point)
                                    .joined(separator: " ")
                            })
                    ])
            }
            return definition + stroke + heads.joined()
        }

        // MARK: Attributes

        func attribute(_ name: String, _ course: Keys<String>) -> Attribute {
            let keys = collapsed(course)
            return Attribute(
                fixed: "\(name)=\"\(keys.values[0])\"",
                animation: keys.values.count > 1
                    ? moving(name, keys) { "<animate attributeName=\"\(name)\"\(timing(keys))/>" } : nil)
        }

        func transform(_ type: String, _ course: Keys<String>) -> Attribute {
            let keys = collapsed(course)
            return Attribute(
                fixed: "transform=\"\(type)(\(keys.values[0]))\"",
                animation: keys.values.count > 1
                    ? moving("transform", as: type, keys) {
                        "<animateTransform attributeName=\"transform\" type=\"\(type)\"\(timing(keys))/>"
                    } : nil)
        }

        /// A course as SVG's own animation, or as CSS when it follows a page's scrolling.
        private func moving(
            _ name: String, as transform: String? = nil, _ keys: Keys<String>, element: () -> String
        ) -> Attribute.Animation {
            guard let scrolling else { return .element(element()) }
            return .scrolled(
                CSSCourse(name, transform: transform, keys, length: length, layer: layer), with: scrolling)
        }

        /// When a drawing that plays is hidden, all of it, and when it's there: hidden wherever nothing of its scene
        /// lives. A browser keeps a surface as big as a drawing for one that's only empty, and none for one that's
        /// hidden: its place in the page stays. Measured in Safari. One step, there, for a drawing that has something
        /// from its start to its end, for one that never has, and for a still.
        func there(_ shown: [ClosedRange<Moment>]) -> [(Moment, String)] {
            guard still == nil, let first = shown.first else { return [(.start, "visible")] }
            var steps = first.lowerBound > .start ? [(Moment.start, "hidden")] : []
            for stretch in shown {
                steps.append((stretch.lowerBound, "visible"))
                if stretch.upperBound < end { steps.append((stretch.upperBound, "hidden")) }
            }
            return steps
        }

        /// A typeface drawn with from a drawing's first frame, by one of its letters nobody sees, until the scene's own text
        /// in it shows. A browser gets a typeface ready the first time it draws with it, which takes it longer than a
        /// frame: text that only shows later, as a run's does, would cost the frame it first shows in. Asking a browser
        /// to load the typeface doesn't do it, nor does text that's hidden or has no fill: only a letter that's drawn.
        /// Measured in Safari. Nothing for a typeface whose text shows from the start, nor in a still.
        func ready(_ face: Typeface, used: Composition.Glyphs, in composition: Composition) -> String {
            var comes: [Moment] = []
            composition.visitLayers { layer in
                let text = if case .text(let text) = layer.content { text } else { layer.says }
                if case .typeface(face) = text?.font.face, let first = lives[layer.identity]?.first {
                    comes.append(first.from)
                }
            }
            guard still == nil, let letter = used.drawn, let first = comes.min(), first > .start else { return "" }
            return element(
                "text",
                [
                    .plain(
                        "font-family=\"\(face.name)\" font-size=\"1\" opacity=\"0\" aria-hidden=\"true\" "
                            + "style=\"user-select:none\""),
                    stepping("display", [(.start, "inline"), (first, "none")]),
                ], holding: Format.escaped(String(letter)))
        }

        /// An attribute that has each value from its moment on.
        func stepping(_ name: String, _ steps: [(Moment, String)]) -> Attribute {
            if let scrolling, steps.count > 1 {
                // Browsers don't run the animation of an element that says itself it isn't displayed, so it would never
                // show: only its keyframes, which hold from the start, say so.
                return Attribute(
                    fixed: name == "display" ? "" : "\(name)=\"\(steps[0].1)\"",
                    animation: .scrolled(
                        CSSCourse(stepping: name, steps, length: length, layer: layer), with: scrolling))
            }
            return Attribute(
                fixed: "\(name)=\"\(steps[0].1)\"",
                animation: steps.count == 1
                    ? nil
                    : .element(
                        "<animate attributeName=\"\(name)\" values=\"\(steps.map(\.1).joined(separator: ";"))\" "
                            + "keyTimes=\"\(steps.map { keyTime($0.0) }.joined(separator: ";"))\" calcMode=\"discrete\""
                            + duration + "/>"))
        }

        /// A line's stroke shown only while some of it shows: at each key, if some shows there or in the stretch
        /// after it, switching at the key and never fading. A dash of nothing with round caps would draw a dot.
        private func showing(_ shown: Keys<Double>) -> [Attribute] {
            let some = shown.values.map { $0 > 0.00001 }
            let visible = some.indices.map { some[$0] || ($0 + 1 < some.count && some[$0 + 1]) }
            return stepping("visibility", shown.with(visible.map { $0 ? "visible" : "hidden" }), none: "visible")
        }

        /// An attribute that has each key's value from that key on; none when it's always `none`, as it is without it.
        private func stepping(_ name: String, _ keys: Keys<String>, none: String) -> [Attribute] {
            let steps = zip(keys.moments, keys.values).reduce(into: [(Moment, String)]()) { steps, key in
                if steps.last?.1 != key.1 { steps.append(key) }
            }
            return steps.count == 1 && steps[0].1 == none ? [] : [stepping(name, steps)]
        }

        /// An animation's values and when it has them, saying only what SVG wouldn't take for granted: evenly spaced and
        /// joined by straight lines.
        func timing(_ keys: Keys<String>) -> String {
            let values = " values=\"\(keys.values.joined(separator: ";"))\""
            if keys.isEven { return values + duration }
            let times = " keyTimes=\"\(keys.moments.map(keyTime).joined(separator: ";"))\""
            if keys.curves.allSatisfy({ $0 == .linear }) { return values + times + duration }
            return values + times
                + " keySplines=\"\(keys.curves.map(Format.spline).joined(separator: ";"))\" calcMode=\"spline\""
                + duration
        }

        /// How long an animation lasts, the scene's length, and what it does then.
        var duration: String {
            let ends =
                switch showing {
                case .playing(.once): "fill=\"freeze\""
                case .playing(.loop), .playing(.scrolling), .still: "repeatCount=\"indefinite\""
                }
            return " dur=\"\(Format.number(length.seconds))s\" \(ends)"
        }

        /// A moment as a share of the scene, written finely enough to tell two an instant apart, however long it is.
        func keyTime(_ moment: Moment) -> String {
            var (decimals, shares) = (4, 10_000.0)
            while shares < length.seconds / Keying.instant.seconds { (decimals, shares) = (decimals + 1, shares * 10) }
            return Format.number(length.seconds > 0 ? min(1, moment.seconds / length.seconds) : 0, decimals: decimals)
        }

        /// A course that never changes, as its one value.
        func collapsed(_ keys: Keys<String>) -> Keys<String> {
            keys.collapsed
        }

        // MARK: Courses

        /// A course layout worked out, over the scene: one on the layer's own time as any property's, one that follows
        /// other elements sampled at the scene's own moments.
        func keys<Value>(_ course: Course<Value>, timing: Timing) -> Keys<Value> {
            let resolved = course.resolved(on: timing, inputs: inputs)
            return keys(resolved.animation, timing: resolved.timing)
        }

        func keys<Value>(_ animated: Animated<Value>, sampling drawn: Animated<Value>? = nil, timing: Timing) -> Keys<
            Value
        > { keying.keys(animated, sampling: drawn, timing: timing) }
        /// Something made of courses on one layer's time, read moment by moment and where any of them changes.
        func sampled<Value>(at changes: [Changes], on timing: Timing, _ value: (Moment) -> Value) -> Keys<Value> {
            keying.sampled(at: timing.onScene(.union(changes), until: end, inputs), value)
        }
    }

}
