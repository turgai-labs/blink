/// Placing elements: each gets a slot in what holds it and the room it's offered, and becomes a layer. Where each layer
/// ends up is worked out after, once every element is placed: see `LayerTree`.
extension Composition {
    /// Nodes stacked in a space, each offered all of it, placed by an alignment: in its middle unless said.
    static func stacked(
        _ nodes: [Node], in room: Size, alignment: Anchor = .center, under prefix: Identity, in parent: Identity?,
        startTime: Moment, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        nodes.enumerated().map { place, node in
            let frame = frame(node, offered: room, measure)
            let slot = Rect(
                origin: Point(
                    (room.width.points - frame.width.points) * alignment.x,
                    (room.height.points - frame.height.points) * alignment.y),
                size: frame)
            return layer(
                node, prefix.appending(node.step(at: place)), slot: slot, room: room, in: parent, startTime: startTime,
                measure, &tree)
        }
    }

    /// Nodes side by side, a gap apart, lined up across a row's height, each offered no room.
    static func row(
        _ nodes: [Node], _ arrangement: Row.Arrangement, height: Distance, under prefix: Identity, in parent: Identity?,
        startTime: Moment, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        var x = 0.0
        return nodes.enumerated().map { place, node in
            let frame = frame(node, offered: .zero, measure)
            let y =
                switch arrangement.alignment {
                case .top: 0.0
                case .center: (height.points - frame.height.points) / 2
                case .bottom: height.points - frame.height.points
                }
            defer { x += frame.width.points + arrangement.gap.points }
            return layer(
                node, prefix.appending(node.step(at: place)), slot: Rect(origin: Point(x, y), size: frame), room: .zero,
                in: parent, startTime: startTime, measure, &tree)
        }
    }

    /// A node as a layer, given its slot and the room it's offered, in the space of another layer, or the scene's.
    /// Padding and a background make it a group: the background, then what it is, inside its padding.
    static func layer(
        _ node: Node, _ identity: Identity, slot: Rect, room: Size, in parent: Identity?, startTime: Moment,
        _ measure: Measure, _ tree: inout LayerTree
    ) -> Layer {
        let start = natural(node, offered: room, measure)
        let wrapped = node.padding != .zero || node.background != nil
        // The layer whose space what the node holds is in.
        let inside = wrapped ? identity.appending(.content) : identity
        let (content, natural): (Layer.Content, Animated<Size>) =
            switch node.content {
            case .box(let box): (.box(Layer.Box(box)), box.size.map { $0.size(filling: room) })
            case .text(let text):
                (.text(Layer.Text(string: text.string, font: text.font, color: text.color)), .constant(start))
            case .group(let nodes), .part(_, let nodes):
                (
                    .group(
                        stacked(nodes, in: start, under: identity, in: inside, startTime: startTime, measure, &tree)),
                    .constant(start)
                )
            case .run(let window, let nodes):
                (
                    .run(
                        window,
                        stacked(
                            nodes, in: start, under: identity, in: inside,
                            startTime: startTime + window.start.sinceStart,
                            measure, &tree)),
                    .constant(start)
                )
            case .frame(_, _, let alignment, let nodes):
                (
                    .group(
                        stacked(
                            nodes, in: start, alignment: alignment, under: identity, in: inside, startTime: startTime,
                            measure, &tree)),
                    .constant(start)
                )
            case .row(let arrangement, let nodes):
                (
                    .group(
                        row(
                            nodes, arrangement, height: start.height, under: identity, in: inside, startTime: startTime,
                            measure, &tree)),
                    .constant(start)
                )
            }
        let padding = node.padding
        let frame = wrapped ? natural.map { $0.padded(padding) } : natural
        tree.add(
            identity, in: parent, slot: slot.point(at: node.anchor), placement: node.placement, anchor: node.anchor,
            size: frame, scale: node.scale, startTime: startTime, named: node.name)
        guard wrapped else {
            return Layer(
                identity: identity, content: content, position: .constant(.zero), anchor: node.anchor, size: natural,
                scale: node.scale, opacity: node.opacity)
        }

        let middle = natural.map {
            Point(padding.leading.points + $0.width.points / 2, padding.top.points + $0.height.points / 2)
        }
        tree.add(
            inside, in: identity, slot: .zero, placement: middle.map { Placement($0) }, anchor: .center, size: natural,
            scale: 1, startTime: startTime, named: nil)
        let held = Layer(
            identity: inside, content: content, position: .constant(.zero), anchor: .center, size: natural, scale: 1,
            opacity: 1)
        let background = node.background.map { box in
            let behind = identity.appending(.background)
            let size = filling(box.size, frame)
            tree.add(
                behind, in: identity, slot: .zero,
                placement: frame.map { Placement(Point($0.width.points / 2, $0.height.points / 2)) }, anchor: .center,
                size: size, scale: 1, startTime: startTime, named: nil)
            return Layer(
                identity: behind, content: .box(Layer.Box(box)), position: .constant(.zero), anchor: .center,
                size: size, scale: 1, opacity: 1)
        }
        return Layer(
            identity: identity, content: .group((background.map { [$0] } ?? []) + [held]), position: .constant(.zero),
            anchor: node.anchor, size: frame, scale: node.scale, opacity: node.opacity)
    }

    /// A node's own size as the scene starts, without padding, when it's offered some room.
    static func natural(_ node: Node, offered room: Size, _ measure: Measure) -> Size {
        switch node.content {
        case .box(let box): return box.size.value(at: .start, .none).size(filling: room)
        case .text(let text): return measure.size(text)
        case .group(let nodes), .run(_, let nodes), .part(_, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, measure) }
            return Size(
                Distance(clamping: frames.map(\.width.points).max() ?? 0),
                Distance(clamping: frames.map(\.height.points).max() ?? 0))
        case .frame(let width, let height, _, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, measure) }
            return Size(
                width ?? Distance(clamping: frames.map(\.width.points).max() ?? 0),
                height ?? Distance(clamping: frames.map(\.height.points).max() ?? 0))
        case .row(let arrangement, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, measure) }
            let gaps = arrangement.gap.points * Double(max(0, frames.count - 1))
            return Size(
                Distance(clamping: frames.map(\.width.points).reduce(gaps, +)),
                Distance(clamping: frames.map(\.height.points).max() ?? 0))
        }
    }

    static func frame(_ node: Node, offered room: Size, _ measure: Measure) -> Size {
        natural(node, offered: room, measure).padded(node.padding)
    }

    /// A background's size: its extent filling the frame it's behind. Either changing alone stays a track; both
    /// changing at once is followed moment by moment, and sampled where Swift can't run.
    static func filling(_ extent: Animated<Extent>, _ frame: Animated<Size>) -> Animated<Size> {
        switch (extent, frame) {
        case (.constant(let extent), _): frame.map { extent.size(filling: $0) }
        case (_, .constant(let frame)): extent.map { $0.size(filling: frame) }
        default: .function { extent.value(at: $0, .none).size(filling: frame.value(at: $0, .none)) }
        }
    }
}

extension Layer {
    /// The layer, and every layer inside it, at the position worked out for it.
    func positioned(_ position: (Identity) -> Animated<Point>) -> Layer {
        let content: Content =
            switch self.content {
            case .group(let layers): .group(layers.map { $0.positioned(position) })
            case .run(let window, let layers): .run(window, layers.map { $0.positioned(position) })
            case .box, .text: self.content
            }
        return Layer(
            identity: identity, content: content, position: position(identity), anchor: anchor, size: size,
            scale: scale, opacity: opacity)
    }
}
