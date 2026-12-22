/// Placing elements: each gets a slot in what holds it and the room it's offered, and becomes a layer. Where each layer
/// ends up is worked out after, once every element is placed: see `LayerTree`.
extension Composition {
    /// Nodes stacked in a space, each offered all of it, placed by an alignment: in its middle unless said.
    static func stacked(
        _ nodes: [Node], in room: Size, alignment: Anchor = .center, under prefix: Identity, in parent: Identity?,
        timing: Timing, loudness: Loudness, font: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        nodes.enumerated().map { place, node in
            let frame = frame(node, offered: room, font: font, measure)
            let slot = Rect(
                origin: Point(
                    x: (room.width.points - frame.width.points) * alignment.x,
                    y: (room.height.points - frame.height.points) * alignment.y),
                size: frame)
            return layer(
                node, prefix.appending(node.step(at: place)), slot: slot, room: room, in: parent, timing: timing,
                loudness: loudness,
                font: font, measure, &tree)
        }
    }

    /// Nodes in a stack: on top of each other in its space, or one after another, `spacing` apart, side by side or one
    /// under another, lined up across it by its alignment, each offered no room.
    static func stack(
        _ nodes: [Node], _ direction: Stack.Direction, spacing: Distance, in size: Size, under prefix: Identity,
        in parent: Identity?, timing: Timing, loudness: Loudness, font: Font, _ measure: Measure,
        _ tree: inout LayerTree
    ) -> [Layer] {
        // Each node's place on a line: its top left corner, given its frame and how far along the line it starts.
        let corner: (Size, Double) -> Point
        // How far a node's frame reaches along the line.
        let length: (Size) -> Double
        switch direction {
        case .layered(let alignment):
            // In depth there's no room to lay out: they stack as anything in a space of its own does.
            return stacked(
                nodes, in: size, alignment: alignment, under: prefix, in: parent, timing: timing, loudness: loudness,
                font: font,
                measure, &tree)
        case .horizontal(let alignment):
            corner = { frame, along in Point(x: along, y: alignment.share * (size.height.points - frame.height.points))
            }
            length = { $0.width.points }
        case .vertical(let alignment):
            corner = { frame, along in Point(x: alignment.share * (size.width.points - frame.width.points), y: along) }
            length = { $0.height.points }
        }
        var along = 0.0
        return nodes.enumerated().map { place, node in
            let frame = frame(node, offered: .zero, font: font, measure)
            // A sound takes no room, so no space is left after it either.
            defer { if node.takesRoom { along += length(frame) + spacing.points } }
            return layer(
                node, prefix.appending(node.step(at: place)), slot: Rect(origin: corner(frame, along), size: frame),
                room: .zero, in: parent, timing: timing, loudness: loudness, font: font, measure, &tree)
        }
    }

    /// A node as a layer, given its slot and the room it's offered, in the space of another layer, or the scene's.
    /// Padding and a background make it a group: the background, then what it is, inside its padding.
    static func layer(
        _ node: Node, _ identity: Identity, slot: Rect, room: Size, in parent: Identity?, timing holder: Timing,
        loudness holding: Loudness,
        font around: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> Layer {
        let font = node.font(around: around)
        // Its own time: a run's window nearest it, then each it was given, read from its holder's going down.
        // Everything it is and holds is on it.
        let windows: [Run.Window] =
            if case .run(let window, _) = node.content { [window] + node.windows } else { node.windows }
        let timing = windows.reversed().reduce(holder) { $0.inside($1) }
        // How loud what sounds in it is: as loud as what holds it, and its own volumes over its own time.
        let loudness = holding.given(node.volumes, muted: node.isMuted, on: timing)
        // What sounds here is one of the scene's sounds, on this time.
        switch node.content {
        case .audio(let audio) where !loudness.isMuted:
            tree.sounds.append(
                Composition.Sound(identity: identity, file: .audio(audio.asset)) { scene, inputs in
                    timing.shown(scene, inputs).flatMap { audio.sounding(at: $0) }.map {
                        ($0, loudness.volume(scene, inputs))
                    }
                })
        case .video(let video) where video.asset.hasSound && !loudness.isMuted:
            tree.sounds.append(
                Composition.Sound(identity: identity, file: .video(video.asset)) { scene, inputs in
                    timing.shown(scene, inputs).flatMap { video.sounding(at: $0) }.map {
                        ($0, loudness.volume(scene, inputs))
                    }
                })
        default: break
        }
        // What it holds is offered the room inside its padding, as SwiftUI's padding offers.
        let inner = room.inset(node.padding)
        let start = natural(node, offered: inner, font: font, measure)
        let wrapped = node.padding != .zero || node.background != nil || node.mask != nil
        // The layer whose space what the node holds is in.
        let inside = wrapped ? identity.appending(.content) : identity
        let (own, settled): (Layer.Content, Animated<Size>) =
            switch node.content {
            case .box(let box): (.box(Layer.Box(box)), box.size.mapLinearly { $0.size(filling: inner) })
            case .line(let line): (.line(Layer.Line(line)), .constant(.zero))
            case .path(let path):
                (.shape(Layer.Shape(outline: path._outline, paint: path.paint)), .constant(path.size))
            // A shape fills the room it's offered, as a box does.
            case .shape(let outline, let paint):
                (.shape(Layer.Shape(outline: outline, paint: paint)), .constant(inner))
            case .image(let image): (.image(Layer.Image(image)), .constant(image.size))
            case .video(let video): (.video(Layer.Video(video)), .constant(video.size))
            // A sound is no layer's content: it's among the scene's sounds, and leaves nothing to draw here.
            case .audio: (.group([]), .constant(.zero))
            case .text(let text):
                (.text(lines(text, offered: inner, font: text.font ?? font, measure).text), .constant(start))
            case .camera(_, let nodes):
                // Filling the room it's offered, its elements in the middle.
                (
                    .group(
                        stacked(
                            nodes, in: inner, under: identity, in: inside, timing: timing, loudness: loudness,
                            font: font, measure,
                            &tree)),
                    .constant(inner)
                )
            case .group(let nodes), .part(_, let nodes):
                (
                    .group(
                        stacked(
                            nodes, in: start, under: identity, in: inside, timing: timing, loudness: loudness,
                            font: font, measure,
                            &tree)),
                    .constant(start)
                )
            case .run(_, let nodes):
                // A group, on the time its window gives it.
                (
                    .group(
                        stacked(
                            nodes, in: start, under: identity, in: inside, timing: timing, loudness: loudness,
                            font: font, measure,
                            &tree)),
                    .constant(start)
                )
            case .frame(_, _, let alignment, let nodes):
                (
                    .group(
                        stacked(
                            nodes, in: start, alignment: alignment, under: identity, in: inside, timing: timing,
                            loudness: loudness,
                            font: font, measure, &tree)),
                    .constant(start)
                )
            case .stack(let direction, let spacing, let nodes):
                (
                    .group(
                        stack(
                            nodes, direction, spacing: spacing, in: start, under: identity, in: inside,
                            timing: timing, loudness: loudness, font: font, measure, &tree)),
                    .constant(start)
                )
            }
        if case .text(let text) = own { tree.add(text, of: inside) }
        // Matched with another, it's in the other's frame as it comes in or goes out, and in its own between: where
        // it is, how big what fills its frame is, and how scaled what's as big as itself is.
        let move = tree.moves[identity]
        let placement = move?.placement(node.placement, at: node.anchor) ?? node.placement
        let fills =
            switch own {
            case .box, .shape: true
            default: false
            }
        let scale = fills ? node.scale : move?.scale(node.scale) ?? node.scale
        let natural = fills ? move?.size(settled, inside: node.padding) ?? settled : settled
        let content = move?.content(own, in: settled.value(at: .start, .none)) ?? own
        tree.note(node, identity, own, timing: timing)
        let anchoring: LayerTree.Anchoring =
            if case .camera(let point, _) = node.content { .on(point) } else { .frame(node.anchor) }
        let padding = node.padding
        let frame = wrapped ? natural.mapLinearly { $0.padded(padding) } : natural
        // A line takes no room: its own space is its parent's, from its origin, unless it's moved.
        let isLine = if case .line = node.content { true } else { false }
        tree.add(
            identity, in: parent, slot: isLine ? .zero : slot.point(at: node.anchor), placement: placement,
            anchor: anchoring,
            size: frame, scale: scale, rotation: node.rotation, timing: timing, named: node.name)
        guard wrapped else {
            return Layer(
                identity: identity, content: content, position: .own(.constant(.zero)), anchor: .own(.constant(.zero)),
                size: natural,
                scale: scale, rotation: node.rotation, opacity: node.opacity, filters: node.filters,
                windows: windows)
        }

        let middle = natural.mapLinearly {
            Point(x: padding.leading.points + $0.width.points / 2, y: padding.top.points + $0.height.points / 2)
        }
        tree.add(
            inside, in: identity, slot: .zero, placement: middle.mapLinearly { Placement($0) }, anchor: .frame(.center),
            size: natural,
            scale: 1, rotation: .constant(.zero), timing: timing, named: nil)
        let held = Layer(
            identity: inside, content: content, position: .own(.constant(.zero)), anchor: .own(.constant(.zero)),
            size: natural,
            scale: 1,
            rotation: .constant(.zero), opacity: 1, filters: [], windows: [])
        let background = node.background.map { background in
            let behind = identity.appending(.background)
            let (content, size): (Layer.Content, Animated<Size>) =
                switch background {
                case .box(let box): (.box(Layer.Box(box)), filling(box.size, frame))
                case .shape(let outline, let paint):
                    (.shape(Layer.Shape(outline: outline, paint: paint)), frame)
                }
            tree.add(
                behind, in: identity, slot: .zero,
                placement: frame.mapLinearly { Placement(Point(x: $0.width.points / 2, y: $0.height.points / 2)) },
                anchor: .frame(.center),
                size: size, scale: 1, rotation: .constant(.zero), timing: timing, named: nil)
            return Layer(
                identity: behind, content: content, position: .own(.constant(.zero)),
                anchor: .own(.constant(.zero)),
                size: size, scale: 1, rotation: .constant(.zero), opacity: 1, filters: node.backgroundFilters,
                windows: [])
        }
        let layers = (background.map { [$0] } ?? []) + [held]
        // A mask laid out in the frame, in its middle, as a layered stack lays out what it holds.
        let masked: Layer.Content =
            switch node.mask {
            case .some(let mask):
                .masked(
                    layers,
                    mask: stacked(
                        mask, in: frame.value(at: .start, .none), under: identity.appending(.mask), in: identity,
                        timing: timing, loudness: loudness, font: font, measure, &tree))
            case .none: .group(layers)
            }
        return Layer(
            identity: identity, content: masked, position: .own(.constant(.zero)), anchor: .own(.constant(.zero)),
            size: frame,
            scale: scale, rotation: node.rotation, opacity: node.opacity, filters: node.filters, windows: windows)
    }

    /// A node's own size as the scene starts, without padding, when it's offered some room.
    static func natural(_ node: Node, offered room: Size, font around: Font, _ measure: Measure) -> Size {
        let font = node.font(around: around)
        switch node.content {
        case .box(let box): return box.size.value(at: .start, .none).size(filling: room)
        case .line: return .zero
        case .path(let path): return path.size
        case .shape: return room
        case .image(let image): return image.size
        case .video(let video): return video.size
        case .audio: return .zero
        case .camera: return room
        case .text(let text): return lines(text, offered: room, font: text.font ?? font, measure).size
        case .group(let nodes), .run(_, let nodes), .part(_, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, font: font, measure) }
            return Size(
                width: Distance(clamping: frames.map({ $0.width.points }).max() ?? 0),
                height: Distance(clamping: frames.map({ $0.height.points }).max() ?? 0))
        case .frame(let width, let height, _, let nodes):
            // A frame offers what it holds its own width and height, where it has them.
            let frames = nodes.map {
                frame($0, offered: Size(width: width ?? .zero, height: height ?? .zero), font: font, measure)
            }
            return Size(
                width: width ?? Distance(clamping: frames.map({ $0.width.points }).max() ?? 0),
                height: height ?? Distance(clamping: frames.map({ $0.height.points }).max() ?? 0))
        case .stack(let direction, let spacing, let nodes):
            let frames = nodes.map { frame($0, offered: .zero, font: font, measure) }
            let spaces = spacing.points * Double(max(0, nodes.count(where: { $0.takesRoom }) - 1))
            let (widths, heights) = (frames.map({ $0.width.points }), frames.map({ $0.height.points }))
            switch direction {
            case .layered:
                return Size(
                    width: Distance(clamping: widths.max() ?? 0), height: Distance(clamping: heights.max() ?? 0))
            case .vertical:
                return Size(
                    width: Distance(clamping: widths.max() ?? 0), height: Distance(clamping: heights.reduce(spaces, +)))
            case .horizontal:
                return Size(
                    width: Distance(clamping: widths.reduce(spaces, +)), height: Distance(clamping: heights.max() ?? 0))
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
        // Along a path, one line, unwrapped: where it breaks, a space.
        let measured =
            text.path == nil
            ? measure.lines(text.string, font, room.width > .zero ? room.width : nil)
            : measure.lines(String(text.string.map { $0.isNewline ? " " : $0 }), font, nil)
        let width = measured.map({ $0.size.width.points }).max() ?? 0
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
            return Layer.Text.Line(
                string: line.string, center: Point(x: x, y: top + height / 2), size: line.size, baseline: line.baseline,
                offsets: line.offsets, glyphs: line.glyphs)
        }
        let height = top - (lines.isEmpty ? 0 : text.lineSpacing.points)
        return (
            Layer.Text(
                string: text.string, font: font, color: text.color, lines: lines, reveal: text.reveal,
                path: text.path.map { (Layer.Path(fitting: $0.path), $0.start) }),
            text.path?.path.size ?? Size(width: Distance(clamping: width), height: Distance(clamping: height))
        )
    }

    /// A background's size: its extent filling the frame it's behind. Either changing alone stays a track; both
    /// changing at once is followed moment by moment, and sampled where Swift can't run.
    static func filling(_ extent: Animated<Extent>, _ frame: Animated<Size>) -> Animated<Size> {
        switch (extent, frame) {
        case (.constant(let extent), _): frame.mapLinearly { extent.size(filling: $0) }
        case (_, .constant(let frame)): extent.mapLinearly { $0.size(filling: frame) }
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
    /// The layer, and every layer inside it, where the layer tree worked out they are, a line's points too.
    func positioned(in tree: inout LayerTree) -> Layer {
        let content: Content =
            switch self.content {
            case .group(let layers): .group(layers.map { $0.positioned(in: &tree) })
            case .masked(let layers, let mask):
                .masked(layers.map { $0.positioned(in: &tree) }, mask: mask.map { $0.positioned(in: &tree) })
            case .line(let line): .line(line.resolved(line.placements.map { tree.resolve($0, for: identity) }))
            case .box, .text, .shape, .image, .video: self.content
            }
        return Layer(
            identity: identity, content: content, position: tree.position(of: identity),
            anchor: tree.anchor(of: identity),
            size: size,
            scale: scale, rotation: rotation, opacity: opacity, filters: filters, windows: windows)
    }
}
