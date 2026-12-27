/// A scene cut where something changes, for an output that keeps what it drew: what never changes is drawn once, and what
/// does is apart from it.
extension Composition {
    /// A layer, and the groups that hold it in place, the outermost first: all they do is hold it there.
    package struct Held {
        package let layer: Layer
        package let groups: [Layer]
        /// Where the innermost group's top left is in the scene.
        package let corner: Point

        package init(layer: Layer, groups: [Layer] = [], corner: Point = .zero) {
            (self.layer, self.groups, self.corner) = (layer, groups, corner)
        }
    }

    /// Layers drawn together, back to front.
    package struct Piece {
        package var layers: [Held]
        /// Whether it looks the same through the whole scene.
        package let isStill: Bool
        /// All of the scene it ever covers; none when that isn't known.
        package var area: Rect?
    }

    /// All of the scene's time.
    package var whole: ClosedRange<Moment> { .start...(.start + scene.length) }

    /// The scene in pieces, back to front. A layer that changes is a piece of its own where the output can hold it apart;
    /// one it can't is drawn with what's still. What's still joins what's still behind it, unless something that changes
    /// between them could touch it.
    package func pieces(apart canBeApart: (Layer) -> Bool) -> [Piece] {
        func cut(_ layers: [Layer], in groups: [Layer], from corner: Point) -> [Piece] {
            layers.flatMap { layer -> [Piece] in
                // What a group only holds in place is apart by itself, not with all the group holds.
                if case .group(let held) = layer.content, layer.windows.isEmpty, layer.says == nil,
                    case .constant(.solid) = layer.opacity, let inner = layer.corner(during: whole)
                {
                    return cut(held, in: groups + [layer], from: Point(x: corner.x + inner.x, y: corner.y + inner.y))
                }
                let isApart = layer.change(during: whole) != .none && canBeApart(layer)
                let area = layer.area(during: whole).map { $0.moved(x: corner.x, y: corner.y) }
                return [
                    Piece(layers: [Held(layer: layer, groups: groups, corner: corner)], isStill: !isApart, area: area)
                ]
            }
        }
        return cut(layers, in: [], from: .zero).reduce(into: []) { pieces, next in
            guard next.isStill else { return pieces.append(next) }
            for index in pieces.indices.reversed() {
                if pieces[index].isStill {
                    pieces[index].layers += next.layers
                    pieces[index].area = nil
                    return
                }
                guard let changing = pieces[index].area, let still = next.area, changing.shared(still) == nil else {
                    break
                }
            }
            pieces.append(next)
        }
    }

    /// What some layers draw at a moment, back to front, where they are in the scene.
    package func picture(of layers: [Held], at moment: Moment, _ inputs: Inputs = .none) -> Picture {
        var evaluation = Evaluation(in: space, inputs)
        return Picture(
            size: scene.size, background: scene.background,
            items: Picture.uncovered(
                layers.flatMap { held in
                    Picture.items(
                        [held.layer], at: moment, scene: moment, &evaluation,
                        in: Picture.Space(origin: held.corner, scale: .none, rotation: .zero, opacity: .solid))
                }, in: nil))
    }

    /// The stretches of the scene some layers change in, in order and apart: to an eighth of a second, never too short.
    package func stretches(changing layers: [Held]) -> [ClosedRange<Moment>] {
        stretches { stretch in layers.contains { $0.layer.change(during: stretch) != .none } }
    }

    /// The stretches of the scene any of some layers can be seen in, as finely.
    package func stretches(showing layers: [Held]) -> [ClosedRange<Moment>] {
        stretches { stretch in layers.contains { !$0.layer.isUnseen(during: stretch) } }
    }

    /// The stretches of the scene something of it can be seen in, in order and apart, to an eighth of a second: all of it
    /// for a scene with a background, none for one where nothing ever shows. What an output goes by to have nothing of
    /// a scene while there's nothing of it to see, and what holds a scene's drawing to do the same with what's its own.
    public var shown: [ClosedRange<Moment>] {
        scene.background.alpha == .unseen ? stretches(showing: layers.map { Held(layer: $0) }) : [whole]
    }

    private func stretches(where holds: (ClosedRange<Moment>) -> Bool) -> [ClosedRange<Moment>] {
        var stretches: [ClosedRange<Moment>] = []
        func add(_ stretch: ClosedRange<Moment>) {
            guard holds(stretch) else { return }
            let length = stretch.upperBound.since(stretch.lowerBound)
            guard length <= .milliseconds(125) else {
                let middle = stretch.lowerBound.advanced(by: length / 2)
                add(stretch.lowerBound...middle)
                add(middle...stretch.upperBound)
                return
            }
            if let last = stretches.last, last.upperBound == stretch.lowerBound {
                stretches[stretches.count - 1] = last.lowerBound...stretch.upperBound
            } else {
                stretches.append(stretch)
            }
        }
        add(whole)
        return stretches
    }
}

/// A layer that only moves, for an output that draws it once and then moves what it drew.
extension Layer {
    /// Where its anchor is, how far it's turned around it, and how opaque it is, in the space of what holds it.
    package struct Place: Hashable {
        package let position: Point
        package let rotation: Angle
        package let opacity: Opacity
    }

    package func place(at moment: Moment, _ inputs: Inputs = .none) -> Place {
        let own = windows.reversed().reduce(Timing.scene) { $0.inside($1) }.own(moment, inputs)
        return Place(
            position: position.value(own: own, scene: moment, inputs), rotation: rotation.value(at: own, inputs),
            opacity: opacity.value(at: own, inputs))
    }

    /// The same layer, as opaque as what it holds.
    package var solid: Layer {
        Layer(
            identity: identity, content: content, position: position, anchor: anchor, size: size, scale: scale,
            rotation: rotation, opacity: .constant(.solid), filters: filters, windows: windows, says: says)
    }

    /// The same drawing with its anchor at the origin, unturned and solid, where all it covers is known; none when it
    /// isn't, or it's more than a drawing that moves.
    package func atRest(during stretch: ClosedRange<Moment>) -> Layer? {
        area(during: stretch) == nil ? nil : resting(during: stretch)
    }

    /// The same drawing with its anchor at the origin, unturned and solid, whatever it holds; none when it's more than
    /// a drawing that moves: one that's drawn again, grows, or comes and goes.
    package func resting(during stretch: ClosedRange<Moment>) -> Layer? {
        guard change(during: stretch) == .moved, windows.isEmpty, case .constant = scale else { return nil }
        return Layer(
            identity: identity, content: content, position: .own(.constant(.zero)), anchor: anchor, size: size,
            scale: scale, rotation: .constant(.zero), opacity: .constant(.solid), filters: filters, windows: windows,
            says: says)
    }
}
