import BlinkLayout

/// A scene in a page, cut where something moves: what never changes is drawn once, and each shape that does is a drawing
/// of its own over it. Safari draws all of a drawing again when anything in it changes, so on its own a shape that moves
/// is only moved, and one that changes its colour is all that's drawn again.
///
/// A filled shape that keeps its outline and size is cut out, in the scene or in a group that only holds it in place.
/// Anything else stays in the drawing around it, which plays as it does in a file.
///
/// In a scene that follows the page's scrolling, it's what only fades that's apart, however much it holds: a page fades
/// a drawing it has, where inside a drawing Safari draws all of it again, seen or not, whenever something moves.
extension SVGRenderer.Drawing {
    /// A scene in pieces, cut where a shape changes.
    func parted(_ composition: Composition) -> [Piece] {
        composition.pieces(apart: scrolling == nil ? canBeApart : onlyFades).map { piece in
            guard piece.isStill else {
                return scrolling == nil
                    ? moving(piece.layers[0].layer, from: piece.layers[0].corner) : fading(piece.layers[0])
            }
            return .drawn(piece.layers.map(drawn).joined())
        }
    }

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

    /// A layer that only fades, as a drawing of its own, as big as the scene, that the page fades. It's a property of its
    /// own that follows the scrolling: Safari moves an opacity that does by itself, apart from the page, and can leave it
    /// where the page no longer is. The page keeps what's drawn, for that to cost no more.
    private func fading(_ held: Composition.Held) -> Piece {
        guard let scrolling else { preconditionFailure("\(held.layer.identity) doesn't follow a page's scrolling") }
        let (width, height) = (Format.number(scene.size.width.points), Format.number(scene.size.height.points))
        let opacity = keys(held.layer.opacity, timing: .scene).map { Format.number($0.value) }.collapsed
        let name = scrolling.name(
            of: CSSCourse(CSSCourse.shown, opacity, length: length, layer: held.layer.identity), on: "svg")
        let solid = Composition.Held(layer: held.layer.solid, groups: held.groups, corner: held.corner)
        return .fading(
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(width) \(height)\" "
                + "class=\"\(scrolling.className)\" style=\"\(CSSCourse.shown):\(opacity.values[0]);"
                + "opacity:var(\(CSSCourse.shown));will-change:opacity;animation-name:\(name)\">\(drawn(solid))</svg>")
    }

    private func canBeApart(_ layer: Layer) -> Bool {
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
        func share(_ part: Double, _ whole: Double) -> String { Format.number(part / whole * 100, decimals: 4) + "%" }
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
