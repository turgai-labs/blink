/// Placing elements: each gets a slot in what holds it and the room it's offered, and becomes a layer. Where each layer
/// ends up is worked out after, once every element is placed: see `LayerTree`.
extension Composition {
    /// Nodes stacked in a space, each offered all of it, placed by an alignment: in its middle unless said.
    static func stacked(
        _ nodes: [Node], in room: Size, alignment: Anchor = .center, under prefix: Identity, in parent: Identity?,
        startTime: Moment, font: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        nodes.enumerated().map { place, node in
            let frame = frame(node, offered: room, font: font, measure)
            let slot = Rect(
                origin: Point(
                    (room.width.points - frame.width.points) * alignment.x,
                    (room.height.points - frame.height.points) * alignment.y),
                size: frame)
            return layer(
                node, prefix.appending(node.step(at: place)), slot: slot, room: room, in: parent, startTime: startTime,
                font: font, measure, &tree)
        }
    }

    /// Nodes in a stack: on top of each other in its space, or one after another, `spacing` apart, side by side or one
    /// under another, lined up across it by its alignment, each offered no room.
    static func stack(
        _ nodes: [Node], _ direction: Stack.Direction, spacing: Distance, in size: Size, under prefix: Identity,
        in parent: Identity?, startTime: Moment, font: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        // Each node's place on a line: its top left corner, given its frame and how far along the line it starts.
        let corner: (Size, Double) -> Point
        // How far a node's frame reaches along the line.
        let length: (Size) -> Double
        switch direction {
        case .layered(let alignment):
            // In depth there's no room to lay out: they stack as anything in a space of its own does.
            return stacked(
                nodes, in: size, alignment: alignment, under: prefix, in: parent, startTime: startTime, font: font,
                measure, &tree)
        case .horizontal(let alignment):
            corner = { frame, along in Point(along, alignment.share * (size.height.points - frame.height.points)) }
            length = { $0.width.points }
        case .vertical(let alignment):
            corner = { frame, along in Point(alignment.share * (size.width.points - frame.width.points), along) }
            length = { $0.height.points }
        }
        var along = 0.0
        return nodes.enumerated().map { place, node in
            let frame = frame(node, offered: .zero, font: font, measure)
            defer { along += length(frame) + spacing.points }
            return layer(
                node, prefix.appending(node.step(at: place)), slot: Rect(origin: corner(frame, along), size: frame),
                room: .zero, in: parent, startTime: startTime, font: font, measure, &tree)
        }
    }

    /// A node as a layer, given its slot and the room it's offered, in the space of another layer, or the scene's.
    /// Padding and a background make it a group: the background, then what it is, inside its padding.
    static func layer(
        _ node: Node, _ identity: Identity, slot: Rect, room: Size, in parent: Identity?, startTime: Moment,
        font around: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> Layer {
        let font = node.font(around: around)
        // What it holds is offered the room inside its padding, as SwiftUI's padding offers.
        let inner = room.inset(node.padding)
        let start = natural(node, offered: inner, font: font, measure)
        let wrapped = node.padding != .zero || node.background != nil
        // The layer whose space what the node holds is in.
        let inside = wrapped ? identity.appending(.content) : identity
        let (content, natural): (Layer.Content, Animated<Size>) =
            switch node.content {
            case .box(let box): (.box(Layer.Box(box)), box.size.map { $0.size(filling: inner) })
            case .text(let text):
                (.text(lines(text, offered: inner, font: text.font ?? font, measure).text), .constant(start))
            case .group(let nodes), .part(_, let nodes):
                (
                    .group(
                        stacked(
                            nodes, in: start, under: identity, in: inside, startTime: startTime, font: font, measure,
                            &tree)),
                    .constant(start)
                )
            case .run(let window, let nodes):
                (
                    .run(
                        window,
                        stacked(
                            nodes, in: start, under: identity, in: inside,
                            startTime: startTime + window.start.sinceStart, font: font, measure, &tree)),
                    .constant(start)
                )
            case .frame(_, _, let alignment, let nodes):
                (
                    .group(
                        stacked(
                            nodes, in: start, alignment: alignment, under: identity, in: inside, startTime: startTime,
                            font: font, measure, &tree)),
                    .constant(start)
                )
            case .stack(let direction, let spacing, let nodes):
                (
                    .group(
                        stack(
                            nodes, direction, spacing: spacing, in: start, under: identity, in: inside,
                            startTime: startTime, font: font, measure, &tree)),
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
    static func natural(_ node: Node, offered room: Size, font around: Font, _ measure: Measure) -> Size {
        let font = node.font(around: around)
        switch node.content {
        case .box(let box): return box.size.value(at: .start, .none).size(filling: room)
        case .text(let text): return lines(text, offered: room, font: text.font ?? font, measure).size
        case .group(let nodes), .run(_, let nodes), .part(_, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, font: font, measure) }
            return Size(
                Distance(clamping: frames.map(\.width.points).max() ?? 0),
                Distance(clamping: frames.map(\.height.points).max() ?? 0))
        case .frame(let width, let height, _, let nodes):
            // A frame offers what it holds its own width and height, where it has them.
            let frames = nodes.map { frame($0, offered: Size(width ?? .zero, height ?? .zero), font: font, measure) }
            return Size(
                width ?? Distance(clamping: frames.map(\.width.points).max() ?? 0),
                height ?? Distance(clamping: frames.map(\.height.points).max() ?? 0))
        case .stack(let direction, let spacing, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, font: font, measure) }
            let spaces = spacing.points * Double(max(0, frames.count - 1))
            let (widths, heights) = (frames.map(\.width.points), frames.map(\.height.points))
            switch direction {
            case .layered:
                return Size(Distance(clamping: widths.max() ?? 0), Distance(clamping: heights.max() ?? 0))
            case .vertical:
                return Size(Distance(clamping: widths.max() ?? 0), Distance(clamping: heights.reduce(spaces, +)))
            case .horizontal:
                return Size(Distance(clamping: widths.reduce(spaces, +)), Distance(clamping: heights.max() ?? 0))
            }
        }
    }

    static func frame(_ node: Node, offered room: Size, font: Font, _ measure: Measure) -> Size {
        natural(node, offered: room.inset(node.padding), font: font, measure).padded(node.padding)
    }

    /// Text in a font broken into lines by the renderer's engine, wrapping to the width it's offered, if any, each line
    /// placed one under another by the text's alignment; and how big all of them are.
    static func lines(_ text: Text, offered room: Size, font: Font, _ measure: Measure) -> (
        text: Layer.Text, size: Size
    ) {
        let measured = measure.lines(text.string, font, room.width > .zero ? room.width : nil)
        let width = measured.map(\.size.width.points).max() ?? 0
        var top = 0.0
        let lines = measured.map { line in
            let (lineWidth, height) = (line.size.width.points, line.size.height.points)
            let x =
                switch text.alignment {
                case .leading: lineWidth / 2
                case .center: width / 2
                case .trailing: width - lineWidth / 2
                }
            defer { top += height + text.lineSpacing.points }
            return Layer.Text.Line(string: line.string, center: Point(x, top + height / 2), size: line.size)
        }
        let height = top - (lines.isEmpty ? 0 : text.lineSpacing.points)
        return (
            Layer.Text(string: text.string, font: font, color: text.color, lines: lines),
            Size(Distance(clamping: width), Distance(clamping: height))
        )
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

extension VerticalAlignment {
    /// How far down the room across a line it puts something: none at the top, all of it at the bottom.
    var share: Double {
        switch self {
        case .top: 0
        case .center: 0.5
        case .bottom: 1
        }
    }
}

extension HorizontalAlignment {
    /// How far across the room across a line it puts something: none at the leading edge, all of it at the trailing.
    var share: Double {
        switch self {
        case .leading: 0
        case .center: 0.5
        case .trailing: 1
        }
    }
}

extension Node {
    /// The font around everything in the node: its own if it has one, else the one around it, at its weight if it gives
    /// one.
    func font(around: Font) -> Font {
        let font = self.font ?? around
        return fontWeight.map(font.weight) ?? font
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
