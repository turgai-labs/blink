internal import BlinkGlassMap
@_spi(Reading) internal import BlinkLayout

extension SVGRenderer {
    /// What a glass sees behind it in a drawing, which SVG can't read: the layers drawn before it that ever pass
    /// under its area while both show, copied, level by level from the scene down to the glass's own holder.
    struct Backdrop {
        /// The layers holding the glass, from the scene's outermost, then the glass's own.
        let chain: [Layer]
        /// At each level, the layers before the next of the chain that pass under the glass, in order: the scene's
        /// first, then each holder's.
        let levels: [Level]

        struct Level {
            let copied: [Layer]
        }

        /// Every glass's backdrop in a composition: found by laying out each of its frames, so what's copied is what
        /// passes under the glass at some frame.
        static func all(in composition: Composition, inputs: Inputs) -> [Identity: Backdrop] {
            // Each glass's chain of holders, and the layers before each link.
            var found: [(chain: [Layer], before: [[Layer]])] = []
            func walk(_ layers: [Layer], chain: [Layer], before: [[Layer]]) {
                for (index, layer) in layers.enumerated() {
                    // Only what glass is, or is in, needs what's before it.
                    guard layer.contains(where: { $0.isGlass }) else { continue }
                    let (here, earlier) = (chain + [layer], before + [Array(layers[..<index])])
                    if layer.isGlass {
                        found.append((here, earlier))
                    }
                    switch layer.content {
                    case .group(let held), .masked(let held, mask: _): walk(held, chain: here, before: earlier)
                    case .text, .line, .shape: break
                    }
                }
            }
            walk(composition.layers, chain: [], before: [])
            guard !found.isEmpty else { return [:] }
            func identities(_ layer: Layer) -> Set<Identity> {
                var identities: Set<Identity> = []
                layer.visit { identities.insert($0.identity) }
                return identities
            }
            let candidates = found.map { $0.before.map { $0.map(identities) } }
            var passes = found.map { $0.before.map { Array(repeating: false, count: $0.count) } }
            for frame in composition.scene.frames {
                let picture = composition.picture(at: frame, inputs)
                var panes: [(filtered: Picture.Filtered, look: Picture.Glass)] = []
                picture.visit { item in
                    if case .filtered(let filtered) = item, case .glass(let look) = filtered.filter {
                        panes.append((filtered, look))
                    }
                }
                for (glass, (chain, _)) in found.enumerated() {
                    let identity = chain[chain.count - 1].identity
                    let pane = panes.first { pane in
                        pane.filtered.items.all.contains {
                            $0.contains { $0.identity.steps.starts(with: identity.steps) }
                        }
                    }
                    guard let pane, let area = Picture.area(of: pane.filtered, pane.look) else { continue }
                    // What's behind the glass within its area, as the picture says it: each thing of it that's drawn
                    // itself there.
                    var under: [Identity] = []
                    for item in picture.behind(pane.filtered.identity) {
                        item.visit { held in
                            switch held {
                            case .rectangle, .text, .path: if held.reaches(into: area) { under.append(held.identity) }
                            case .masked, .filtered: break
                            }
                        }
                    }
                    for (level, layers) in candidates[glass].enumerated() {
                        for (index, held) in layers.enumerated() where !passes[glass][level][index] {
                            // An item of a layer is known by the layer's identity, or one under it, as a text's pieces are.
                            passes[glass][level][index] = under.contains { identity in
                                held.contains { identity.steps.starts(with: $0.steps) }
                            }
                        }
                    }
                }
            }
            return Dictionary(
                uniqueKeysWithValues: found.enumerated().map { glass, link in
                    (
                        link.chain[link.chain.count - 1].identity,
                        Backdrop(
                            chain: link.chain,
                            levels: link.before.enumerated().map { level, layers in
                                Level(copied: layers.indices.filter { passes[glass][level][$0] }.map { layers[$0] })
                            })
                    )
                })
        }
    }
}

extension Layer {
    fileprivate var isGlass: Bool { filters.contains { if case .glass = $0 { true } else { false } } }
}

extension SVGRenderer.Drawing {
    /// The corners' radius of a shape over the scene, while it's a rounded rectangle filling its frame; none when it's
    /// ever anything else.
    private func filling(_ shape: Layer.Shape, layer: Layer, timing: Timing) -> Keys<Distance>? {
        guard shape.coats.count == 1, shape.coats[0].stroke == nil,
            let rects = rectangles(shape.outline, size: layer.size, timing: timing),
            rects.moments.indices.allSatisfy({ index in
                rects.values[index].origin == .zero
                    && rects.values[index].size
                        == layer.size.value(at: timing.own(rects.moments[index], inputs), inputs)
            })
        else { return nil }
        let radii = rects.map(\.radius)
        return Set(radii.values).count == 1 ? .constant(radii.values[0]) : radii
    }

    /// A box's radius, or a rounded rectangle's, at a moment of its own.
    private func outline(of layer: Layer) -> Changes {
        if case .shape(let shape) = layer.content { shape.outline.changes } else { .none }
    }
    private func radius(of layer: Layer, at own: Moment) -> Distance {
        switch layer.content {
        case .shape(let shape):
            let geometry = shape.outline.value(at: own, inputs).geometry(in: layer.size.value(at: own, inputs))
            if case .rect(_, _, let radius) = geometry { return radius }
            return .zero
        default: return .zero
        }
    }

    /// Glass, in its layer's own space, so it moves, scales and turns with it: what's behind it copied and turned
    /// back into the scene's space, then softened, bent at its rim by a map of its shape, coloured as Apple's glass
    /// colours, tinted and lit, through its shape; under it its shadow, around it its outline. A box's map is in nine
    /// pieces, exact as it grows; any other's is made from what its drawing covers, as the pixel renderers make theirs.
    func glass(_ look: Glass, over shape: String, layer: Layer, filter index: Int, timing: Timing) -> String {
        let optics = GlassOptics(look.variant)
        let name = "\(Format.id("blink-glass", layer.identity))-\(index)"
        let sizes = keys(layer.size, timing: timing)
        // The corners' radius of a box, or of a shape that's one: a rounded rectangle always filling its frame.
        let box: Keys<Distance>? =
            switch layer.content {
            case .shape(let shape): filling(shape, layer: layer, timing: timing)
            default: nil
            }
        let (width, height) = (
            sizes.values.map(\.width.points).max() ?? 0, sizes.values.map(\.height.points).max() ?? 0
        )
        // Its shape's measures over time: one, or followed moment by moment while its corners or its size across
        // change, as its map changes with them.
        let measures: Keys<Measures> =
            box.map { box in
                let fixed =
                    box.values.count == 1
                    && Set(sizes.values.map { min($0.width.points, $0.height.points) }).count == 1
                return fixed
                    ? .constant(Measures(size: sizes.values[0], radius: box.values[0]))
                    : sampled(at: [layer.size.changes, outline(of: layer)], on: timing) { moment in
                        Measures(
                            size: layer.size.value(at: timing.own(moment, inputs), inputs),
                            radius: radius(of: layer, at: timing.own(moment, inputs)))
                    }
            } ?? .constant(Measures(size: sizes.values[0], radius: .zero))
        let softness = measures.map { optics.softness(inner: $0.inner) }
        let halo = measures.map { optics.halo(inner: $0.inner) }
        // A box whose size or corners move gets its map in nine pieces, which stay exact as it grows; any other glass
        // gets its whole map at once, one picture, made once: far less for a browser to do each frame.
        let stretches = box != nil && (Set(sizes.values).count > 1 || measures.values.count > 1)
        // The whole map is of what the glass covers and no more: a shape that leaves much of its frame empty is as
        // little to work out as it is.
        let whole =
            stretches
            ? nil
            : firstShown(layer).flatMap { own in
                GlassMap(
                    covered(layer, own: own, width: width, height: height).trimmed(keeping: Self.around),
                    optics: optics)
            }
        let drawn = whole.map { map in
            Rect(
                origin: Point(x: map.origin.x + Self.around, y: map.origin.y + Self.around),
                size: Size(
                    width: Distance(clamping: map.size.width.points - 2 * Self.around),
                    height: Distance(clamping: map.size.height.points - 2 * Self.around)))
        }
        // As far around it as its softening reads at each size, and what bending reads from further in.
        let region =
            region(of: layer, over: drawn, reading: Map.reach) { size in
                let inner = box == nil ? measures.values[0].inner : min(size.width.points, size.height.points) / 2
                return 3 * max(optics.softness(inner: inner), optics.halo(inner: inner).softness) + 2
            } + [.plain("primitiveUnits=\"userSpaceOnUse\" color-interpolation-filters=\"sRGB\"")]
        // What's behind softened as Apple's glass softens it: by its core, then lightened towards its halo, softened
        // wide, as much as its share of the difference where the halo's lighter.
        let lightens = halo.values.contains { $0.share > 0 }
        var primitives = [
            SVGRenderer.element(
                "feGaussianBlur",
                [
                    attribute("stdDeviation", softness.map { Format.number($0) }),
                    .plain("in=\"SourceGraphic\" result=\"\(lightens ? "core" : "soft")\""),
                ])
        ]
        if lightens {
            primitives.append(
                SVGRenderer.element(
                    "feGaussianBlur",
                    [
                        attribute("stdDeviation", halo.map { Format.number($0.softness) }),
                        .plain("in=\"SourceGraphic\" result=\"halo\""),
                    ])
                    + "<feBlend in=\"halo\" in2=\"core\" mode=\"lighten\" result=\"lighter\"/>"
                    + SVGRenderer.element(
                        "feComposite",
                        [
                            .plain("in=\"core\" in2=\"lighter\" operator=\"arithmetic\" k1=\"0\" k4=\"0\""),
                            attribute("k2", halo.map { Format.number(1 - $0.share) }),
                            attribute("k3", halo.map { Format.number($0.share) }),
                            .plain("result=\"soft\""),
                        ]))
        }
        // Bending: what's behind read from further in, by the map of its shape.
        var lit = false
        var drawnOutline = ""
        var drawnLight = ""
        let bend =
            "<feDisplacementMap in=\"soft\" in2=\"map\" scale=\"\(Format.number(Map.reach * 2))\" "
            + "xChannelSelector=\"R\" yChannelSelector=\"G\" result=\"seen\"/>"
        // Frosted glass isn't bent: a box whose map is in pieces then needs none, and any other glass's map gives only
        // its light and outline.
        let bends = glassDrawing == .exact
        if stretches {
            if bends {
                primitives.append(map(measures: measures, sizes: sizes, optics: optics) + bend)
                lit = true
            }
        } else if let built = whole {
            let pictures = Self.pictures(of: built)
            // Its whole map at once, and its outline beside it unless it's a box, whose outline is drawn as a line.
            let f = Format.number
            let place =
                "x=\"\(f(pictures.origin.x, 3))\" y=\"\(f(pictures.origin.y, 3))\" "
                + "width=\"\(f(pictures.size.width, 3))\" height=\"\(f(pictures.size.height, 3))\""
            if bends {
                primitives.append(
                    "<feImage href=\"\(pictures.map)\" \(place) preserveAspectRatio=\"none\" result=\"map\"/>" + bend)
                lit = true
            }
            if box == nil {
                drawnOutline = "<image href=\"\(pictures.outline)\" \(place) preserveAspectRatio=\"none\"/>"
            }
            // Its light added over it, as a picture: what's behind doesn't change it, so it needn't be a filter's.
            drawnLight =
                "<image href=\"\(Self.light(of: built))\" \(place) preserveAspectRatio=\"none\" "
                + "style=\"mix-blend-mode:plus-lighter\"/>"
        }
        let seen = lit ? "seen" : "soft"
        // Bending in one filter, colour in another around it: Safari draws the two apart in about half the time it
        // draws them as one. Not for a box whose map is in pieces, whose light is a filter's.
        let split = lit && !stretches
        let bending = primitives.count
        let colourFrom = split ? "SourceGraphic" : seen
        // Its colour, as one matrix on sRGB's stored values: Apple's glass works it out in P3, which a filter would
        // reach only through the browser's conversions into linear light and back, and Safari, filtering on the CPU,
        // moves glass a third slower for them. A lightness, sRGB's, lifted on a line, each channel's distance from it
        // kept times a saturation, fitted to the same colours; for glass of each size it takes. It clamps, as a screen
        // does.
        func n(_ value: Double) -> String { Format.number(value, decimals: 5) }
        let weights = [0.2126, 0.7152, 0.0722]
        let luma = (0..<3).map { _ in weights.map(n).joined(separator: " ") + " 0 0" }.joined(separator: " ")
        func matrix(_ rows: [[Double]], plus offset: Double = 0) -> String {
            rows.map { $0.map(n).joined(separator: " ") + " 0 " + n(offset) }.joined(separator: " ") + " 0 0 0 1 0"
        }
        let rule = measures.map { measure in
            let colour = optics.sRGBColour(inner: measure.inner)
            let rows = (0..<3).map { row in
                (0..<3).map {
                    (row == $0 ? colour.saturation : 0) + (colour.lift.slope - colour.saturation) * weights[$0]
                }
            }
            return matrix(rows, plus: colour.lift.base)
        }
        primitives.append(
            SVGRenderer.element(
                "feColorMatrix",
                [.plain("in=\"\(colourFrom)\" type=\"matrix\" result=\"coloured\""), attribute("values", rule)]))
        var last = "coloured"
        // Its tint, as Apple's glass makes it: what's behind read as its lightness, or each of its channels for a grey
        // tint, through the tint's table, mixed in as much as the tint is opaque.
        if let tint = look.tint {
            let tinting = keys(tint, timing: timing).map { GlassOptics.Tinting($0, in: .sRGB) }
            let identity = (0..<3).map { row in (0..<5).map { $0 == row ? "1" : "0" }.joined(separator: " ") }
                .joined(separator: " ")
            func table(_ channel: KeyPath<ColorSpace.Components, Double>) -> SVGRenderer.Attribute {
                attribute(
                    "tableValues", tinting.map { $0.table.map { n($0[keyPath: channel]) }.joined(separator: " ") })
            }
            primitives.append(
                SVGRenderer.element(
                    "feColorMatrix",
                    [
                        .plain("in=\"\(colourFrom)\" type=\"matrix\" result=\"read\""),
                        attribute(
                            "values",
                            tinting.map { ($0.reads == .channels ? identity : luma) + " 0 0 0 1 0" }),
                    ])
                    + SVGRenderer.element(
                        "feComponentTransfer", [.plain("in=\"read\" result=\"tint\"")],
                        holding: SVGRenderer.element("feFuncR", [.plain("type=\"table\""), table(\.red)])
                            + SVGRenderer.element("feFuncG", [.plain("type=\"table\""), table(\.green)])
                            + SVGRenderer.element("feFuncB", [.plain("type=\"table\""), table(\.blue)]))
                    + SVGRenderer.element(
                        "feComposite",
                        [
                            .plain("in=\"coloured\" in2=\"tint\" operator=\"arithmetic\" k1=\"0\" k4=\"0\""),
                            attribute("k2", tinting.map { n(1 - $0.amount) }),
                            attribute("k3", tinting.map { n($0.amount) }), .plain("result=\"tinted\""),
                        ]))
            last = "tinted"
        }
        // Light along its top and bottom edges, which the map holds in its blue, doubled: here only for a box whose map
        // is in pieces; any other's is drawn over it.
        if lit && !split {
            let s = n(0.5)
            primitives.append(
                "<feColorMatrix in=\"map\" type=\"matrix\" values=\"0 0 \(s) 0 0 0 0 \(s) 0 0 0 0 \(s) 0 0 0 0 0 0 1\" "
                    + "result=\"light\"/><feComposite in=\"\(last)\" in2=\"light\" operator=\"arithmetic\" k1=\"0\" "
                    + "k2=\"1\" k3=\"1\" k4=\"0\"/>")
        }
        let filter =
            split
            ? SVGRenderer.element(
                "filter", [.plain("id=\"\(name)\"")] + region, holding: primitives[..<bending].joined())
                + SVGRenderer.element(
                    "filter", [.plain("id=\"\(name)-colour\"")] + region, holding: primitives[bending...].joined())
            : SVGRenderer.element("filter", [.plain("id=\"\(name)\"")] + region, holding: primitives.joined())
        let bent = SVGRenderer.element("g", [.plain("filter=\"url(#\(name))\"")], holding: behind(layer.identity))
        let mask = SVGRenderer.element(
            "mask",
            [
                .plain(
                    "id=\"\(name)-shape\" mask-type=\"alpha\" maskUnits=\"userSpaceOnUse\" "
                        + "x=\"-100000\" y=\"-100000\" width=\"200000\" height=\"200000\"")
            ], holding: shape)
        let glass = SVGRenderer.element(
            "g", [.plain("mask=\"url(#\(name)-shape)\"")],
            holding: split ? SVGRenderer.element("g", [.plain("filter=\"url(#\(name)-colour)\"")], holding: bent) : bent
        )
        return filter + mask + shadow(optics, of: layer, over: shape, drawn: drawn, name: name) + glass
            + drawnLight
            + (box == nil ? drawnOutline : outline(name: name, measures: measures, sizes: sizes, timing: timing))
    }

    /// Its shadow: its shape blurred, a little below, as dark as measured; under the glass, so it shows only outside.
    private func shadow(_ optics: GlassOptics, of layer: Layer, over shape: String, drawn: Rect?, name: String)
        -> String
    {
        let (darkness, softness, drop) = optics.shadow
        guard darkness > 0 else { return "" }
        let f = Format.number
        return SVGRenderer.element(
            "filter",
            [.plain("id=\"\(name)-shadow\"")]
                + region(of: layer, over: drawn, reading: 0) { _ in 3 * softness + drop },
            holding: "<feFlood flood-color=\"black\" flood-opacity=\"\(f(darkness, 4))\"/>"
                + "<feComposite in2=\"SourceAlpha\" operator=\"in\"/>"
                + "<feGaussianBlur stdDeviation=\"\(f(softness, 2))\"/><feOffset dy=\"\(f(drop, 2))\"/>")
            + "<g filter=\"url(#\(name)-shadow)\">\(shape)</g>"
    }

    /// Where a glass's filter works, in the glass's own space: what it covers of its frame, or its frame when that
    /// isn't known, and a margin around it, as far as the scene shows it and what it reads there. A filter costs a browser as much as it covers, so it follows the glass as it
    /// grows and leaves the scene, in whole points, each time covering all it does until the next.
    private func region(of glass: Layer, over drawn: Rect?, reading: Double, margin: (Size) -> Double)
        -> [SVGRenderer.Attribute]
    {
        let chain = backdrops[glass.identity]?.chain ?? [glass]
        let timings = timings(along: chain)
        /// A point of the scene's in the glass's own space.
        func own(_ point: Point, at moment: Moment) -> Point {
            zip(chain, timings).reduce(point) { point, link in
                let (layer, own) = (link.0, link.1.own(moment, inputs))
                let position = layer.position.value(own: own, scene: moment, inputs)
                let anchor = layer.anchor.value(own: own, scene: moment, inputs)
                let (x, y) = (point.x - position.x, point.y - position.y)
                let turn = layer.rotation.value(at: own, inputs)
                let scale = max(layer.scale.value(at: own, inputs).factor, 0.000001)
                return Point(
                    x: (turn.cosine * x + turn.sine * y) / scale + anchor.x,
                    y: (turn.cosine * y - turn.sine * x) / scale + anchor.y)
            }
        }
        typealias Sides = (left: Double, top: Double, right: Double, bottom: Double)
        let changes = zip(chain, timings).reduce(Changes.none) { all, link in
            let (layer, timing) = link
            let own = layer.rotation.changes.union(layer.scale.changes).union(layer.size.changes)
            return .union([
                all, timing.onScene(own, until: end, inputs), layer.position.changes(timing, until: end, inputs),
                layer.anchor.changes(timing, until: end, inputs),
            ])
        }
        let sides = keying.sampled(at: changes) { moment -> Sides in
            let size = glass.size.value(at: timings[timings.count - 1].own(moment, inputs), inputs)
            let (width, height) = (scene.size.width.points, scene.size.height.points)
            let corners = [(0, 0), (width, 0), (0, height), (width, height)].map {
                own(Point(x: $0, y: $1), at: moment)
            }
            let (xs, ys, around) = (corners.map(\.x), corners.map(\.y), margin(size))
            let reach = around + reading
            func within(_ value: Double, _ all: [Double]) -> Double {
                min(max(value, all.min()! - reach), all.max()! + reach)
            }
            let covered = drawn ?? Rect(origin: .zero, size: size)
            return (
                within(covered.origin.x - around, xs).rounded(.down),
                within(covered.origin.y - around, ys).rounded(.down),
                within(covered.origin.x + covered.size.width.points + around, xs).rounded(.up),
                within(covered.origin.y + covered.size.height.points + around, ys).rounded(.up)
            )
        }
        let held = sides.values.indices.map { index -> Sides in
            let (now, next) = (sides.values[index], sides.values[min(index + 1, sides.values.count - 1)])
            return (
                min(now.left, next.left), min(now.top, next.top), max(now.right, next.right),
                max(now.bottom, next.bottom)
            )
        }
        func attribute(_ name: String, _ value: (Sides) -> Double) -> SVGRenderer.Attribute {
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

    /// The dark half-point line just outside a box's edge, as dark as measured by which way the edge faces: darkest
    /// at its sides, lighter at its top and bottom. Along a rounded box's edge the way it faces up or down follows
    /// only how high the edge is, so a gradient top to bottom draws it.
    private func outline(
        name: String, measures: Keys<Measures>, sizes: Keys<Size>, timing: Timing
    ) -> String {
        let first = measures.values[0]
        let (h, r) = (first.size.height.points, first.corner)
        func n(_ value: Double) -> String { Format.number(value, decimals: 4) }
        var stops: [(Double, Double)] = []
        if r < 0.5 {
            stops = [
                (0, GlassOptics.outline(facing: -1)), (0.0001, GlassOptics.outline(facing: 0)),
                (0.9999, GlassOptics.outline(facing: 0)), (1, GlassOptics.outline(facing: 1)),
            ]
        } else {
            for step in 0...8 {
                let y = r * Double(step) / 8
                stops.append((y / h, GlassOptics.outline(facing: (y - r) / r)))
            }
            for step in 0...8 {
                let y = h - r + r * Double(step) / 8
                stops.append((y / h, GlassOptics.outline(facing: (y - (h - r)) / r)))
            }
        }
        let gradient = "\(name)-outline"
        let gradientMarkup = SVGRenderer.element(
            "linearGradient",
            [
                .plain("id=\"\(gradient)\" gradientUnits=\"userSpaceOnUse\" x1=\"0\" x2=\"0\" y1=\"0\""),
                attribute("y2", sizes.map { n($0.height.points) }),
            ],
            holding: stops.map { "<stop offset=\"\(n($0.0))\" stop-color=\"black\" stop-opacity=\"\(n($0.1))\"/>" }
                .joined())
        return gradientMarkup
            + SVGRenderer.element(
                "rect",
                [
                    .plain("x=\"-0.25\" y=\"-0.25\" fill=\"none\" stroke=\"url(#\(gradient))\" stroke-width=\"0.5\""),
                    attribute("width", sizes.map { n($0.width.points + 0.5) }),
                    attribute("height", sizes.map { n($0.height.points + 0.5) }),
                    attribute("rx", measures.map { n($0.corner + 0.25) }),
                ])
    }

    /// The first moment a glass shows, as its own time and the scene's: what its map is drawn at.
    private func firstShown(_ layer: Layer) -> (own: Moment, scene: Moment)? {
        let chain = backdrops[layer.identity]?.chain ?? [layer]
        let count = max(1, Int((length.seconds * Double(sampling.count)).rounded(.up)))
        let evenly = (0...count).map { Moment.seconds(Double($0) / Double(sampling.count)) }
        // Where the runs it's in start, too: one can come and go between two samples.
        var holder = Timing.scene
        var starts = Changes.none
        for window in chain.flatMap({ $0.windows.reversed() }) {
            starts = starts.union(holder.onScene(window.showing, until: end, inputs))
            holder = holder.inside(window)
        }
        for scene in still.map({ [$0] }) ?? Changes(moments: evenly).union(starts).moments {
            if let own = chain.reduce(
                Optional(scene), { holder, link in holder.flatMap { link.moment(at: $0, inputs) } })
            {
                return (own, scene)
            }
        }
        return nil
    }

    /// How far around what a glass covers its map goes, in points.
    private static var around: Double { 2 }

    /// What a glass's own layer covers, drawn into pixels over its frame and a margin around it.
    private func covered(_ layer: Layer, own: (own: Moment, scene: Moment), width: Double, height: Double)
        -> Coverage
    {
        var coverage = Coverage(
            origin: Point(x: -Self.around, y: -Self.around), width: width + 2 * Self.around,
            height: height + 2 * Self.around, pixels: Map.pixels)
        if let outline = layer.outline(own: own.own, scene: own.scene, inputs, glyphs: outlines) {
            coverage.draw(outline)
        }
        return coverage
    }

    /// A glass map's light as a picture to add over the glass: white, as opaque as the light is, as much as the
    /// glass has of it.
    private static func light(of map: GlassMap) -> String {
        var pixels = [UInt8](repeating: 255, count: map.columns * map.rows * 4)
        for index in 0..<(map.columns * map.rows) {
            pixels[index * 4 + 3] = UInt8(min(255, (Double(map.bending[index * 3 + 2]) / 2).rounded()))
        }
        return "data:image/png;base64,"
            + Format.base64(
                SVGRenderer.PNG.file(width: map.columns, height: map.rows, channels: 4, pixels: pixels))
    }

    /// A glass map as the pictures a drawing embeds: its bending as an RGB PNG, its outline as a black one whose
    /// opacity is the line's darkness; where they go, and how big they are, in points.
    private static func pictures(of map: GlassMap) -> (
        map: String, outline: String, origin: Point, size: (width: Double, height: Double)
    ) {
        var outline = [UInt8](repeating: 0, count: map.columns * map.rows * 4)
        for (index, darkness) in map.outline.enumerated() { outline[index * 4 + 3] = darkness }
        func url(_ file: [UInt8]) -> String { "data:image/png;base64," + Format.base64(file) }
        return (
            url(SVGRenderer.PNG.file(width: map.columns, height: map.rows, pixels: map.bending)),
            url(SVGRenderer.PNG.file(width: map.columns, height: map.rows, channels: 4, pixels: outline)), map.origin,
            (map.size.width.points, map.size.height.points)
        )
    }

    // MARK: What's behind

    /// The timing of each layer along a glass's holders.
    private func timings(along chain: [Layer]) -> [Timing] {
        chain.reduce(into: []) { timings, layer in
            timings.append(layer.windows.reversed().reduce(timings.last ?? .scene) { $0.inside($1) })
        }
    }

    /// The copy of what's behind a glass, in its own space: each level of its holders turned back from its own space
    /// into its holder's, what's before it at that level drawn there, as its holder draws it.
    private func behind(_ glass: Identity) -> String {
        guard let backdrop = backdrops[glass] else { return "" }
        let timings = timings(along: backdrop.chain)
        func copies(_ level: Int) -> String {
            backdrop.levels[level].copied.map {
                "<use href=\"#\(Format.id("blink-layer", $0.identity))\"/>"
            }.joined()
        }
        let f = Format.number
        var context =
            "<rect width=\"\(f(scene.size.width.points, 2))\" height=\"\(f(scene.size.height.points, 2))\" "
            + "fill=\"\(Format.color(scene.background))\"/>" + copies(0)
        for level in 1..<backdrop.chain.count {
            let holder = backdrop.chain[level - 1]
            context =
                inverse(holder, timing: timings[level - 1], holding: context)
                + held(copies(level), by: holder, timing: timings[level - 1])
        }
        return inverse(backdrop.chain[backdrop.chain.count - 1], timing: timings[timings.count - 1], holding: context)
    }

    /// What's in a layer's own space turned back into its holder's: the inverse of its placement, moment by moment
    /// as exact as it is, its scale's inverse followed sample by sample, as 1/s isn't a curve between keys.
    private func inverse(_ layer: Layer, timing: Timing, holding content: String) -> String {
        let scale = keys(layer.scale, timing: timing)
        let inverseScale: Keys<String> =
            scale.values.count == 1
            ? .constant(Format.number(1 / scale.values[0].factor, decimals: 6))
            : keys(
                Animated<Double>.function(changing: layer.scale.changes) { 1 / layer.scale.value(at: $0, $1).factor },
                timing: timing
            ).map { Format.number($0, decimals: 6) }
        let parts: [(String, Keys<String>, String)] = [
            ("translate", keys(layer.anchor, timing: timing).map(Format.point), "0,0"),
            ("scale", inverseScale, "1"),
            (
                "rotate",
                keys(layer.rotation, timing: timing).map { Format.number(-$0.degrees, decimals: 3) }, "0"
            ),
            (
                "translate",
                keys(layer.position, timing: timing).map { Format.point(Point(x: -$0.x, y: -$0.y)) },
                "0,0"
            ),
        ]
        return parts.reversed().reduce(content) { inner, part in
            let course = collapsed(part.1)
            return course.values == [part.2]
                ? inner : SVGRenderer.element("g", [transform(part.0, course)], holding: inner)
        }
    }

    /// Copies of what a layer holds, as it draws what it holds: through its mask, its filters and at its opacity.
    private func held(_ content: String, by holder: Layer, timing: Timing) -> String {
        guard !content.isEmpty else { return "" }
        var drawn = content
        if case .masked(_, let mask) = holder.content {
            drawn = masked(drawn, through: mask, of: holder.identity, timing: timing)
        }
        for (offset, filter) in holder.filters.enumerated() {
            if case .glass = filter { continue }
            drawn = SVGRenderer.element(
                "g", [.plain("filter=\"url(#\(Format.id("blink-filter", holder.identity))-\(offset))\"")],
                holding: drawn)
        }
        let opacity = collapsed(keys(holder.opacity, timing: timing).map { Format.number($0.value) })
        return opacity.values == ["1"]
            ? drawn : SVGRenderer.element("g", [attribute("opacity", opacity)], holding: drawn)
    }

    // MARK: The map

    /// A box's measures that its map follows: its size, and its corners' radius, as far as the box allows.
    struct Measures: Hashable {
        let size: Size
        let radius: Distance

        /// Its corners' radius, at most half its width or height, as SVG draws them.
        var corner: Double { min(radius.points, size.width.points / 2, size.height.points / 2) }
        /// The radius of the biggest circle inside it.
        var inner: Double { min(size.width.points, size.height.points) / 2 }
        /// Its map's pieces only change while these do.
        var pieces: Map.Pieces { Map.Pieces(corner: corner, inner: inner) }
    }

    /// The map of a box's bending and light, in nine pieces, so it stays exact while the box grows: four corners
    /// that keep their size, four edges that stretch along themselves, as bending across an edge doesn't change along
    /// it, and a middle that doesn't bend.
    private func map(measures: Keys<Measures>, sizes: Keys<Size>, optics: GlassOptics) -> String {
        // While the pieces hold, they're placed by the box's size as it moves; else moment by moment.
        let pieces = measures.map(\.pieces)
        let steady = Set(pieces.values).count == 1
        let places: Keys<Size> = steady ? sizes : measures.map(\.size)
        let made = Dictionary(Set(pieces.values).map { ($0, Map.Rim($0, optics: optics)) }) { first, _ in first }
        func number(_ value: Double) -> String { Format.number(value, decimals: 3) }
        func place(_ piece: Map.Piece, _ part: (Size, Map.Pieces) -> Double) -> Keys<String> {
            if steady { return places.map { number(part($0, pieces.values[0])) } }
            return measures.map { number(part($0.size, $0.pieces)) }
        }
        let flat = SVGRenderer.element(
            "feFlood",
            [
                .plain("flood-color=\"rgb(128,128,0)\" x=\"0\" y=\"0\" result=\"flat\""),
                attribute("width", places.map { number($0.width.points) }),
                attribute("height", places.map { number($0.height.points) }),
            ])
        // A piece with no area all along is left out, and one that loses its area only for a while keeps a sliver of
        // it: WebKit drops a whole filter one of whose pictures has none.
        func extent(_ piece: Map.Piece, _ side: @escaping (Size, Map.Pieces) -> Double) -> [Double] {
            steady
                ? places.values.map { side($0, pieces.values[0]) } : measures.values.map { side($0.size, $0.pieces) }
        }
        let shown = Map.Piece.allCases.filter { piece in
            zip(extent(piece) { piece.frame($0, $1).width }, extent(piece) { piece.frame($0, $1).height })
                .contains { $0 > 0.0005 && $1 > 0.0005 }
        }
        let images = shown.map { piece in
            let hrefs = pieces.map { made[$0]!.picture(of: piece) }
            let href: SVGRenderer.Attribute =
                Set(hrefs.values).count == 1
                ? .plain("href=\"\(hrefs.values[0])\"")
                : SVGRenderer.Attribute(
                    fixed: "href=\"\(hrefs.values[0])\"",
                    animation: .element(
                        "<animate attributeName=\"href\" values=\"\(hrefs.values.joined(separator: ";"))\" "
                            + "keyTimes=\"\(hrefs.moments.map(keyTime).joined(separator: ";"))\" calcMode=\"discrete\""
                            + duration + "/>"))
            return SVGRenderer.element(
                "feImage",
                [
                    href, .plain("preserveAspectRatio=\"none\" result=\"\(piece)\""),
                    attribute("x", place(piece) { piece.frame($0, $1).x }),
                    attribute("y", place(piece) { piece.frame($0, $1).y }),
                    attribute("width", place(piece) { max(0.001, piece.frame($0, $1).width) }),
                    attribute("height", place(piece) { max(0.001, piece.frame($0, $1).height) }),
                ])
        }
        let merged =
            "<feMerge result=\"map\"><feMergeNode in=\"flat\"/>"
            + shown.map { "<feMergeNode in=\"\($0)\"/>" }.joined() + "</feMerge>"
        return flat + images.joined() + merged
    }

    enum Map {
        /// How far in, in points, bending can read at most: twice it is the displacement's scale.
        static var reach: Double { GlassMap.reach }
        /// How deep, in points, a box's edge bends or is lit: past this its map is flat.
        static var band: Double {
            max(
                GlassOptics.bendingDepth, GlassOptics(.clear).rimLightTable.last?.0 ?? 0,
                GlassOptics(.regular).rimLightTable.last?.0 ?? 0)
        }
        /// Pixels a point in its pictures.
        static let pixels: Double = 2

        /// What the pieces of a box's map depend on, rounded to a hundredth of a point.
        struct Pieces: Hashable {
            let corner: Double
            let inner: Double

            init(corner: Double, inner: Double) {
                (self.corner, self.inner) = ((corner * 100).rounded() / 100, (inner * 100).rounded() / 100)
            }
            /// A corner piece's side: its rounding, or as far as the edge bends, within half the box.
            var side: Double { max(corner, min(Map.band, inner)) }
            /// How deep an edge piece is: as far as the edge bends, within half the box.
            var depth: Double { min(Map.band, inner) }
        }

        enum Piece: CaseIterable {
            case topLeft, topRight, bottomLeft, bottomRight, top, bottom, left, right

            /// Where it goes in a box of a size.
            func frame(_ size: Size, _ pieces: Pieces) -> (x: Double, y: Double, width: Double, height: Double) {
                let (w, h, k, d) = (size.width.points, size.height.points, pieces.side, pieces.depth)
                return switch self {
                case .topLeft: (0, 0, k, k)
                case .topRight: (w - k, 0, k, k)
                case .bottomLeft: (0, h - k, k, k)
                case .bottomRight: (w - k, h - k, k, k)
                case .top: (k, 0, max(0, w - 2 * k), d)
                case .bottom: (k, h - d, max(0, w - 2 * k), d)
                case .left: (0, k, d, max(0, h - 2 * k))
                case .right: (w - d, k, d, max(0, h - 2 * k))
                }
            }
        }
    }
}

extension Layer.Path {
    /// The same path, every point moved by an amount.
    func moved(by amount: Point) -> Layer.Path {
        func move(_ point: Point) -> Point { Point(x: point.x + amount.x, y: point.y + amount.y) }
        return Layer.Path(
            start: move(start),
            segments: segments.map { segment in
                switch segment {
                case .move(let to): .move(to: move(to))
                case .line(let to): .line(to: move(to))
                case .quadratic(let control, let to): .quadratic(control: move(control), to: move(to))
                case .cubic(let control1, let control2, let to):
                    .cubic(control1: move(control1), control2: move(control2), to: move(to))
                case .close: .close
                }
            })
    }
}
