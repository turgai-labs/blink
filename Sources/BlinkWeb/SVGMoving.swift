@_spi(Reading) import BlinkLayout

/// A scene in a page, cut where something moves: what never changes is drawn once, and each shape that does is a drawing
/// of its own over it. Safari draws all of a drawing again when anything in it changes, so on its own a shape that moves
/// is only moved, and one that changes its colour is all that's drawn again.
///
/// A filled shape that keeps its outline and size is cut out, in the scene or in a group that only holds it in place, and
/// so is anything that only moves, whatever it holds: a chip of text on its background is drawn once and moved. Anything
/// else stays in the drawing around it, which plays as it does in a file.
///
/// In a scene that follows the page's scrolling, it's what only fades that's apart, however much it holds: a page fades
/// a drawing it has, where inside a drawing Safari draws all of it again, seen or not, whenever something moves.
extension SVGRenderer.Drawing {
    /// A scene in pieces, cut where a shape changes.
    func parted(_ composition: Composition) -> [Piece] {
        let pieces = composition.pieces(apart: scrolling == nil ? canBeApart : onlyFades)
        return pieces.indices.map { index in
            let piece = pieces[index]
            guard scrolling != nil else {
                guard !piece.isStill else { return .drawn(piece.layers.map(drawn).joined()) }
                return isOneShape(piece.layers[0].layer)
                    ? moving(piece.layers[0].layer, from: piece.layers[0].corner)
                    : carried(piece.layers[0], in: composition)
            }
            // The first is behind all the others, and holds what they're drawn with: it's always there.
            if index == 0, piece.isStill { return .drawn(piece.layers.map(drawn).joined()) }
            let stretches = lives(of: piece.layers.map(\.layer))
            guard !stretches.isEmpty else { return .drawn("") }
            // The page has the piece for those stretches, so what's in it says when it's there only where that's less.
            var inside = self
            inside.around = stretches
            return .shown(
                piece.isStill
                    ? "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 "
                        + "\(Format.number(scene.size.width.points)) \(Format.number(scene.size.height.points))\"\(turns(stretches))>"
                        + piece.layers.map(inside.drawn).joined() + "</svg>"
                    : inside.fading(piece.layers[0], in: composition, turns(stretches)))
        }
    }

    /// When a page's script has a drawing in the page, for what follows its scrolling: how far through that it comes, goes,
    /// comes again. It comes a little before it's seen, to be drawn by then. Nothing for one that's always there.
    private func turns(_ seen: [ClosedRange<Moment>]) -> String {
        let end = Moment.start + length
        var turns: [Moment] = []
        for stretch in seen {
            let (comes, goes) = (stretch.lowerBound.advanced(by: .zero - Self.lead), stretch.upperBound)
            // Gone for less than it takes to come, it stays.
            if let last = turns.last, !(last < comes) { turns.removeLast() } else { turns.append(max(.start, comes)) }
            turns.append(goes.advanced(by: Self.lead))
        }
        if let last = turns.last, !(last < end) { turns.removeLast() }
        guard turns != [.start] else { return "" }
        let shares = turns.map { Format.number($0.seconds / length.seconds, decimals: 4) }
        return " data-blink-seen=\"\(shares.joined(separator: " "))\""
    }
    /// How long before it's seen a drawing comes, and after it was, it goes.
    private static var lead: Duration { .milliseconds(250) }

    /// A layer where the groups that hold it put it.
    private func drawn(_ held: Composition.Held) -> String {
        held.groups.reversed().reduce(layer(held.layer, timing: .scene)) { drawn, group in
            placed(drawn, by: moves(of: group, timing: .scene), opacity: .constant("1"))
        }
    }

    /// Whether a layer is one drawing in one place all through the scene, and only how opaque it is changes.
    private func onlyFades(_ layer: Layer) -> Bool {
        layer.windows.isEmpty && layer.change(during: .start...(.start + length)) == .moved
            && moves(of: layer, timing: .scene).allSatisfy { $0.keys.values.count == 1 }
    }

    /// A layer that only fades, as a drawing of its own that the page fades. It's a property of its own that follows the
    /// scrolling: Safari moves an opacity that does by itself, apart from the page, and can leave it where the page no
    /// longer is. The page keeps what's drawn, for that to cost no more, so it's only as big as what it draws: the page
    /// keeps every pixel of it, clear or not, all the time.
    private func fading(_ held: Composition.Held, in composition: Composition, _ turns: String) -> String {
        guard let scrolling else { preconditionFailure("\(held.layer.identity) doesn't follow a page's scrolling") }
        let solid = Composition.Held(layer: held.layer.solid, groups: held.groups, corner: held.corner)
        let items = composition.picture(of: [solid], at: .start, keying.inputs).items.all
        guard let reach = Picture.reach(of: items), reach.size.width > .zero, reach.size.height > .zero
        else { return "" }
        let (left, top) = (reach.origin.x, reach.origin.y)
        let (width, height) = (reach.size.width.points, reach.size.height.points)
        let opacity = keys(held.layer.opacity, timing: .scene).map { Format.number($0.value) }.collapsed
        let name = scrolling.name(
            of: CSSCourse(CSSCourse.shown, opacity, length: length, layer: held.layer.identity), on: "svg")
        let style = [
            "width:\(share(width, scene.size.width.points))", "height:\(share(height, scene.size.height.points))",
            "translate:\(share(left, width)) \(share(top, height))", "\(CSSCourse.shown):\(opacity.values[0])",
            "opacity:var(\(CSSCourse.shown))", "will-change:opacity", "animation-name:\(name)",
        ]
        let box = [left, top, width, height].map { Format.number($0, decimals: 4) }.joined(separator: " ")
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(box)\" class=\"\(scrolling.className)\" "
            + "style=\"\(style.joined(separator: ";"))\"\(turns)>\(drawn(solid))</svg>"
    }

    /// A part of a whole as CSS writes it.
    private func share(_ part: Double, _ whole: Double) -> String {
        Format.number(part / whole * 100, decimals: 4) + "%"
    }

    private func canBeApart(_ layer: Layer) -> Bool {
        // One shape, however it changes; or anything at all that's the same drawing all through, only somewhere else.
        isOneShape(layer)
            || layer.filters.isEmpty && keys(layer.anchor, timing: .scene).values.count == 1
                && layer.resting(during: .start...(.start + length)) != nil
    }

    private func isOneShape(_ layer: Layer) -> Bool {
        guard layer.windows.isEmpty, let (shape, _) = lone(layer), case .constant = shape.outline,
            case .constant(let size) = layer.size, size.width > .zero, size.height > .zero
        else { return false }
        return keys(layer.anchor, timing: .scene).values.count == 1
            && keys(layer.scale, timing: .scene).values.count == 1
    }

    /// A shape that changes and can be apart, as a drawing as big as its frame. The page moves it by CSS, in shares of its
    /// own size, so it's right however wide the scene is.
    private func moving(_ layer: Layer, from corner: Point) -> Piece {
        guard let (shape, coat) = lone(layer), case .constant(let size) = layer.size else {
            preconditionFailure("\(layer.identity) can't be apart")
        }
        let (places, anchors) = (keys(layer.position, timing: .scene), keys(layer.anchor, timing: .scene).values)
        let scales = keys(layer.scale, timing: .scene).values
        let (width, height) = (size.width.points, size.height.points)
        // From the scene's corner by its move alone: a browser puts an element's own place on whole pixels.
        let anchor = anchors[0]
        let (left, top) = (corner.x - anchor.x, corner.y - anchor.y)
        let courses: [(property: String, keys: Keys<String>, none: String)] = [
            ("translate", places.map { share(left + $0.x, width) + " " + share(top + $0.y, height) }, "0% 0%"),
            (
                "rotate", keys(layer.rotation, timing: .scene).map { Format.number($0.degrees, decimals: 3) + "deg" },
                "0deg"
            ),
            ("scale", .constant(Format.number(scales[0].factor, decimals: 4)), "1"),
            ("opacity", keys(layer.opacity, timing: .scene).map { Format.number($0.value) }, "1"),
        ].map { ($0.0, $0.1.collapsed, $0.2) }
        let changing = courses.filter { $0.keys.values.count > 1 }
            .map { CSSCourse($0.property, $0.keys, length: length, layer: layer.identity).keyframes(on: "svg") }

        var style = [
            "left:0", "top:0",
            "width:\(share(width, scene.size.width.points))", "height:\(share(height, scene.size.height.points))",
            "overflow:visible", "transform-origin:\(share(anchor.x, width)) \(share(anchor.y, height))",
        ]
        style += courses.filter { $0.keys.values.count == 1 && $0.keys.values != [$0.none] }
            .map { "\($0.property):\($0.keys.values[0])" }
        if !changing.isEmpty {
            let ends = if case .playing(.once) = showing { "both" } else { "infinite both" }
            style.append("animation:\(Format.number(length.seconds))s linear \(ends)")
            style.append("animation-name:\(changing.map(\.name).joined(separator: ","))")
        }
        var drawing = self
        drawing.layer = layer.identity
        let drawn = drawing.shape(shape, coat, identity: layer.identity, size: layer.size, timing: .scene)
        return .moving(
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(Format.number(width)) \(Format.number(height))\" "
                + "style=\"\(style.joined(separator: ";"))\">\(drawn)</svg>", keyframes: changing.map(\.rule))
    }

    /// Anything that only moves, as a drawing of its own as big as what it draws, drawn once: the page moves it, turns it
    /// around its anchor and fades it by CSS, in shares of its own size, so it's right however wide the scene is.
    private func carried(_ held: Composition.Held, in composition: Composition) -> Piece {
        let layer = held.layer
        guard let rest = layer.resting(during: .start...(.start + length)) else {
            preconditionFailure("\(layer.identity) is more than a drawing that moves")
        }
        // What it draws, around its anchor, which is at the origin while it rests.
        let items = composition.picture(of: [Composition.Held(layer: rest)], at: .start, keying.inputs).items.all
        guard let reach = Picture.reach(of: items), reach.size.width > .zero, reach.size.height > .zero
        else { return .drawn("") }
        let (left, top) = (reach.origin.x, reach.origin.y)
        let (width, height) = (reach.size.width.points, reach.size.height.points)
        let courses: [(property: String, keys: Keys<String>, none: String)] = [
            (
                "translate",
                keys(layer.position, timing: .scene).map {
                    share(held.corner.x + $0.x + left, width) + " " + share(held.corner.y + $0.y + top, height)
                }, "0% 0%"
            ),
            (
                "rotate", keys(layer.rotation, timing: .scene).map { Format.number($0.degrees, decimals: 3) + "deg" },
                "0deg"
            ),
            ("opacity", keys(layer.opacity, timing: .scene).map { Format.number($0.value) }, "1"),
        ].map { ($0.0, $0.1.collapsed, $0.2) }
        let changing = courses.filter { $0.keys.values.count > 1 }
            .map { CSSCourse($0.property, $0.keys, length: length, layer: layer.identity).keyframes(on: "svg") }
        var style = [
            "left:0", "top:0",
            "width:\(share(width, scene.size.width.points))", "height:\(share(height, scene.size.height.points))",
            "overflow:visible", "transform-origin:\(share(-left, width)) \(share(-top, height))",
        ]
        style += courses.filter { $0.keys.values.count == 1 && $0.keys.values != [$0.none] }
            .map { "\($0.property):\($0.keys.values[0])" }
        if !changing.isEmpty {
            let ends = if case .playing(.once) = showing { "both" } else { "infinite both" }
            style.append("animation:\(Format.number(length.seconds))s linear \(ends)")
            style.append("animation-name:\(changing.map(\.name).joined(separator: ","))")
        }
        let box = [left, top, width, height].map { Format.number($0, decimals: 4) }.joined(separator: " ")
        return .moving(
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(box)\" style=\"\(style.joined(separator: ";"))\">"
                + self.layer(rest, timing: .scene) + "</svg>", keyframes: changing.map(\.rule))
    }

    /// Pieces with drawings that follow each other made one.
    static func joined(_ pieces: [Piece]) -> [Piece] {
        pieces.reduce(into: []) { pieces, piece in
            if case .drawn(let more) = piece, case .drawn(let drawn) = pieces.last {
                pieces[pieces.count - 1] = .drawn(drawn + more)
            } else {
                pieces.append(piece)
            }
        }
    }
}
