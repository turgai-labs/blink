extension SVGRenderer.Drawing {
    /// A mask that, whenever it's opaque, only cuts: everything is either in it or out. SVG then clips to its outline,
    /// which Safari draws far faster than it blends a mask, as long as the outline is one shape.
    private struct Cut {
        /// The layers what cuts is in, the outermost first, its own last.
        let layers: [Layer]
        let outline: Outline
        /// How opaque each piece of it is.
        let opacities: [Animated<Opacity>]

        enum Outline {
            case shape(Layer.Shape)
            /// The letters of a text, each piece's outline in the frame of the text.
            case letters([Layer.Path])
        }
    }

    /// What a mask cuts by: one filled shape, or a text's letters; none when it's anything else, or soft, or see-through
    /// for another reason than that it's fading.
    private func cut(_ mask: [Layer], in holders: [Layer] = []) -> Cut? {
        guard mask.count == 1, let layer = mask.first, layer.windows.isEmpty, layer.filters.isEmpty else { return nil }
        let layers = holders + [layer]
        switch layer.content {
        case .shape(let shape):
            guard Self.isSolid(shape) else { return nil }
            return Cut(layers: layers, outline: .shape(shape), opacities: [layer.opacity])
        case .group(let held):
            guard case .constant(.solid) = layer.opacity else { return nil }
            guard held.count > 1 else { return cut(held, in: layers) }
            // Letters painted as shapes, a layer for each piece they're revealed in.
            let letters = held.compactMap { piece -> Layer.Path? in
                guard piece.isPieceOfText, case .shape(let shape) = piece.content, Self.isSolid(shape),
                    case .constant(let outline) = shape.outline, case .constant(let size) = piece.size
                else { return nil }
                return Layer.Path(outline.path(in: size))
            }
            guard letters.count == held.count else { return nil }
            return Cut(layers: layers, outline: .letters(letters), opacities: held.map(\.opacity))
        case .text(let text):
            // An emoji is a picture, with no outline.
            guard case .constant(.solid) = layer.opacity, text.path == nil, Self.isOpaque(text.color),
                text.lines.allSatisfy({ !$0.glyphs.isEmpty }),
                !text.string.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xFE0F })
            else { return nil }
            let count = text.revealedPieces
            return Cut(
                layers: layers, outline: .letters(text.lettering { outlines[$0] }.paths(startingAt: 0)),
                opacities: text.reveal.map { reveal in
                    (0..<count).map { place in
                        reveal.fraction.map { Layer.Text.opacity(ofPieceAt: place, of: count, showing: $0) }
                    }
                } ?? [.constant(.solid)])
        case .line, .masked: return nil
        }
    }

    /// What a mask cuts by in this drawing: one that follows scrolling blends one that moves or changes, as Safari
    /// doesn't move what's in a clip with CSS.
    private func cut(_ mask: [Layer], timing: Timing) -> Cut? {
        guard let cut = cut(mask) else { return nil }
        guard scrolling != nil else { return cut }
        let isStill = cut.layers.allSatisfy { layer in
            layer.size.isConstant && moves(of: layer, timing: timing).allSatisfy { $0.keys.values.count == 1 }
        }
        guard isStill else { return nil }
        if case .shape(let shape) = cut.outline, !shape.outline.isConstant { return nil }
        return cut
    }

    private static func isSolid(_ shape: Layer.Shape) -> Bool {
        shape.coats.allSatisfy { $0.stroke == nil }
            && shape.coats.contains { coat in
                switch coat.paint {
                case .color(let color): isOpaque(color)
                case .gradient(let gradient): gradient.stops.allSatisfy { isOpaque($0.color) }
                case .picture: false
                }
            }
    }
    private static func isOpaque(_ color: Animated<Blink.Color>) -> Bool {
        if case .constant(let color) = color { color.alpha == .solid } else { false }
    }

    /// How what's masked is drawn for a while: not at all, blended through the mask, or clipped to its outline.
    private enum Masking { case hidden, blended, clipped }

    /// How it's drawn from each moment on: clipped while all of what cuts is opaque, hidden while none of it shows.
    private func maskings(of cut: Cut?, timing: Timing) -> [(from: Moment, Masking)] {
        guard let cut else { return [(.start, .blended)] }
        let isStill = cut.opacities.allSatisfy(\.isConstant)
        func opacities(at moment: Moment) -> [Opacity] {
            cut.opacities.map { $0.value(at: timing.own(moment, inputs), inputs) }
        }
        let shown =
            isStill
            ? .constant(opacities(at: .start)) : sampled(at: cut.opacities.map(\.changes), on: timing, opacities)
        return shown.moments.indices.dropLast(shown.moments.count > 1 ? 1 : 0).reduce(into: []) { maskings, index in
            let opacities = shown.values[index] + shown.values[min(index + 1, shown.values.count - 1)]
            let masking: Masking =
                opacities.allSatisfy { $0 == .solid } ? .clipped : opacities.allSatisfy { $0 == 0 } ? .hidden : .blended
            if maskings.last?.1 != masking { maskings.append((shown.moments[index], masking)) }
        }
    }

    /// What's drawn through a layer's mask, drawn so.
    func masked(_ drawn: String, through mask: [Layer], of identity: Identity, timing: Timing) -> String {
        let maskings = maskings(of: cut(mask, timing: timing), timing: timing)
        func attribute(_ name: String, _ value: (Masking) -> String, none: String) -> [SVGRenderer.Attribute] {
            let steps = maskings.reduce(into: [(Moment, String)]()) { steps, masking in
                if steps.last?.1 != value(masking.1) { steps.append((masking.from, value(masking.1))) }
            }
            return steps.allSatisfy { $0.1 == none } ? [] : [stepping(name, steps)]
        }
        return SVGRenderer.element(
            "g",
            attribute("display", { $0 == .hidden ? "none" : "inline" }, none: "inline")
                + attribute("mask", { $0 == .blended ? "url(#\(Self.id("mask", identity)))" : "none" }, none: "none")
                + attribute(
                    "clip-path", { $0 == .clipped ? "url(#\(Self.id("clip", identity)))" : "none" }, none: "none"),
            holding: drawn)
    }

    /// The mask and the clip that's drawn through, those of them it ever is.
    func definitions(of mask: [Layer], of identity: Identity, timing: Timing) -> String {
        let cut = cut(mask, timing: timing)
        let maskings = maskings(of: cut, timing: timing).map(\.1)
        // An alpha mask in the layer's own space, reaching past any frame: what it holds shows through it.
        let blended = SVGRenderer.element(
            "mask",
            [
                .plain(
                    "id=\"\(Self.id("mask", identity))\" mask-type=\"alpha\" maskUnits=\"userSpaceOnUse\" "
                        + "x=\"-100000\" y=\"-100000\" width=\"200000\" height=\"200000\"")
            ], holding: faded(cut, timing: timing) ?? mask.map { layer($0, timing: timing) }.joined())
        let clipped = cut.map { cut in
            SVGRenderer.element(
                "clipPath", [.plain("id=\"\(Self.id("clip", identity))\"")], holding: outline(of: cut, timing: timing))
        }
        return (maskings.contains(.blended) ? blended : "") + (maskings.contains(.clipped) ? clipped ?? "" : "")
    }

    private static func id(_ kind: String, _ identity: Identity) -> String {
        Format.id("blink-\(kind)", identity)
    }

    /// A text's letters while they fade, by the outlines they're clipped to once they've come: a browser sets text a
    /// little apart from its outlines, so they would jump as one turns into the other. None for what isn't letters.
    private func faded(_ cut: Cut?, timing: Timing) -> String? {
        guard let cut, case .letters(let letters) = cut.outline, letters.count == cut.opacities.count else {
            return nil
        }
        let moves = cut.layers.flatMap { self.moves(of: $0, timing: timing) }
        let pieces = zip(letters, cut.opacities).map { letter, opacity in
            SVGRenderer.element(
                "path",
                [
                    .plain("d=\"\(Format.path(letter))\""),
                    attribute(
                        "opacity", keys(opacity, timing: timing).map { Format.number($0.value) }),
                ])
        }
        return SVGRenderer.element("g", moves.isEmpty ? [] : [transform(moves)], holding: pieces.joined())
    }

    /// What cuts as one shape. A clip holds no groups, so the shape carries the moves of every layer it's in.
    private func outline(of cut: Cut, timing: Timing) -> String {
        let moves = cut.layers.flatMap { self.moves(of: $0, timing: timing) }
        let moved = moves.isEmpty ? [] : [transform(moves)]
        let own = cut.layers[cut.layers.count - 1]
        return switch cut.outline {
        case .shape(let shape):
            self.shape(
                shape, Drawn.Coat(.color(.constant(.white))), identity: own.identity, size: own.size,
                timing: timing, moved: moved)
        case .letters(let letters):
            SVGRenderer.element(
                "path", [.plain("d=\"\(letters.map(Format.path).joined(separator: " "))\"")] + moved)
        }
    }

    /// Moves one after another on one element: from the first that changes on, each is added after those before it.
    private func transform(_ moves: [Move]) -> SVGRenderer.Attribute {
        let still = moves.prefix { $0.keys.values.count == 1 }
        let changing = moves.dropFirst(still.count).map { move in
            var keys = move.keys
            if keys.values.count == 1 { keys.add(end, keys.values[0], .linear) }
            return
                "<animateTransform attributeName=\"transform\" type=\"\(move.type)\" additive=\"sum\"\(timing(keys))/>"
        }
        let fixed = still.map { "\($0.type)(\($0.keys.values[0]))" }.joined(separator: " ")
        return SVGRenderer.Attribute(
            fixed: "transform=\"\(fixed)\"", animation: changing.isEmpty ? nil : .element(changing.joined()))
    }
}
