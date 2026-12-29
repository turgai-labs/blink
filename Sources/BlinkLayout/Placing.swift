/// Placing elements: each gets a slot in what holds it and the room it's offered, and becomes a layer. Where each layer
/// ends up is worked out after, once every element is placed: see `Space`.
extension Composition {
    /// Nodes stacked in a space, each offered all of it, placed by an alignment: in its middle unless said.
    static func stacked(
        _ nodes: [Node], in room: Size, alignment: Anchor = .center, under prefix: Identity, in parent: Identity?,
        timing: Timing, loudness: Loudness, font: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        nodes.enumerated().map { place, node in
            // A run is as big as the room, and lines up what it holds as the room does: it's only a time.
            var node = node
            if case .run = node.content { node.alignment = alignment }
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
        // A run in a line of things holds its own in the same line: they take their places as they would with no run
        // around them, one after another, as far apart and lined up the same way.
        let nodes = nodes.map { $0.inLine(direction, spacing: spacing) }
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
    @inline(never)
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
        sound(node, identity, timing: timing, loudness: loudness, &tree)
        // What it holds is offered the room inside its padding, as SwiftUI's padding offers.
        let inner = room.inset(node.padding)
        let start = natural(node, offered: inner, font: font, measure)
        let isWrapped = node.padding != .zero || node.background != nil || node.mask != nil
        // The layer whose space what the node holds is in.
        let inside = isWrapped ? identity.appending(.content) : identity
        // A camera fills the room it's offered.
        let fillsRoom = if case .camera = node.content { true } else { false }
        let own =
            drawn(node, inside, size: start, offered: inner, timing: timing, font: font, measure, &tree)
            ?? Own(
                content: .group(
                    held(
                        by: node, identity, in: inside, size: start, offered: inner, timing: timing,
                        loudness: loudness, font: font, measure, &tree)),
                size: .constant(fillsRoom ? inner : start), text: nil)
        let fitted = fitted(
            own, node, identity, slot: slot, in: parent, isWrapped: isWrapped, timing: timing, &tree)
        guard isWrapped else {
            return layer(node, identity, fitted.content, size: fitted.size, fitted, windows: windows, says: fitted.says)
        }
        let layers = wrapped(
            fitted, node, identity, inside, timing: timing, Typesetter(font: font, measure), &tree)
        // A mask laid out in the frame, in its middle, as a layered stack lays out what it holds.
        let content: Layer.Content =
            if let mask = node.mask {
                .masked(
                    layers,
                    mask: stacked(
                        mask, in: fitted.frame.value(at: .start, .none), under: identity.appending(.mask), in: identity,
                        timing: timing, loudness: loudness, font: font, measure, &tree))
            } else { .group(layers) }
        return layer(node, identity, content, size: fitted.frame, fitted, windows: windows, says: nil)
    }

    // Laying out a node lays out what it holds inside the same call, so each level a scene nests costs what the calls
    // in between take of the stack, which WebAssembly has little of. What doesn't go deeper is in functions of its own,
    // never inlined, whose share is given back before the next level.

    /// What a node is, once laid out: its content, how big, and the lines of the text it's painted from, if it's one.
    private struct Own {
        let content: Layer.Content
        let size: Animated<Size>
        let text: Layer.Text?
    }

    /// What a node is in its frame, matched with another or not.
    private struct Fitted {
        let content: Layer.Content
        /// Its own size, and with its padding.
        let (size, frame): (Animated<Size>, Animated<Size>)
        let scale: Animated<Scale>
        let says: Layer.Text?
    }

    /// What sounds in a node is one of the scene's sounds, on its time.
    @inline(never)
    private static func sound(
        _ node: Node, _ identity: Identity, timing: Timing, loudness: Loudness, _ tree: inout LayerTree
    ) {
        switch node.content {
        case .audio(let audio) where !loudness.isMuted:
            tree.sounds.append(
                Composition.Sound(identity: identity, file: .audio(audio.asset)) { scene, inputs in
                    timing.shown(scene, inputs).flatMap { audio.sounding(at: $0) }.map {
                        ($0, loudness.volume(scene, inputs))
                    }
                })
        default: break
        }
        if let video = node.sound, video.hasSound && !loudness.isMuted {
            tree.sounds.append(
                Composition.Sound(identity: identity, file: .video(video)) { scene, inputs in
                    timing.shown(scene, inputs).flatMap { video.sounding(at: $0) }.map {
                        ($0, loudness.volume(scene, inputs))
                    }
                })
        }
    }

    /// A node that's drawn itself, or sounds; none for one that holds others.
    @inline(never)
    private static func drawn(
        _ node: Node, _ inside: Identity, size start: Size, offered inner: Size, timing: Timing, font: Font,
        _ measure: Measure, _ tree: inout LayerTree
    ) -> Own? {
        let typesetter = Typesetter(font: font, measure)
        switch node.content {
        case .line(let line): return Own(content: .line(Layer.Line(line)), size: .constant(.zero), text: nil)
        case .shape(let drawn):
            guard case .text(let text) = drawn.size else {
                return Own(
                    content: .shape(Layer.Shape(drawn, setBy: typesetter)),
                    size: drawn.size.extent.mapLinearly { $0.size(filling: inner) }, text: nil)
            }
            // A text's lines, where its characters are, however it's painted.
            let lines = lines(text, offered: inner, font: text.font ?? font, measure).text
            let content = self.text(lines, drawn, size: start, inside, timing: timing, typesetter, measure, &tree)
            tree.add(lines, of: inside)
            return Own(content: content, size: .constant(start), text: lines)
        // A sound is no layer's content: it's among the scene's sounds, and leaves nothing to draw here.
        case .audio: return Own(content: .group([]), size: .constant(.zero), text: nil)
        case .camera, .group, .part, .run, .frame, .stack: return nil
        }
    }

    /// The layers of what a node holds, in its space, on its time.
    @inline(never)
    private static func held(
        by node: Node, _ identity: Identity, in inside: Identity, size: Size, offered inner: Size, timing: Timing,
        loudness: Loudness, font: Font, _ measure: Measure, _ tree: inout LayerTree
    ) -> [Layer] {
        let (nodes, room, alignment): ([Node], Size, Anchor)
        switch node.content {
        case .line, .shape, .audio: return []
        // Filling the room it's offered, its elements in the middle.
        case .camera(_, let held): (nodes, room, alignment) = (held, inner, .center)
        case .run(_, let held): (nodes, room, alignment) = (held, size, node.alignment ?? .center)
        case .group(let held), .part(_, let held): (nodes, room, alignment) = (held, size, .center)
        case .frame(_, _, let placed, let held): (nodes, room, alignment) = (held, size, placed)
        case .stack(let direction, let spacing, let held):
            return stack(
                held, direction, spacing: spacing, in: size, under: identity, in: inside, timing: timing,
                loudness: loudness, font: font, measure, &tree)
        }
        return stacked(
            nodes, in: room, alignment: alignment, under: identity, in: inside, timing: timing, loudness: loudness,
            font: font, measure, &tree)
    }

    /// A node put in its slot. Matched with another, it's in the other's frame as it comes in or goes out, and in its
    /// own between: where it is, how big what fills its frame is, and how scaled what's as big as itself is.
    @inline(never)
    private static func fitted(
        _ own: Own, _ node: Node, _ identity: Identity, slot: Rect, in parent: Identity?, isWrapped: Bool,
        timing: Timing, _ tree: inout LayerTree
    ) -> Fitted {
        let move = tree.moves[identity]
        let fills = if case .shape = own.content { true } else { false }
        let scale = fills ? node.scale : move?.scale(node.scale) ?? node.scale
        let natural = fills ? move?.size(own.size, inside: node.padding) ?? own.size : own.size
        tree.note(node, identity, own.content, timing: timing)
        let anchoring: Space.Anchoring =
            if case .camera(let point, _) = node.content { .on(point) } else { .frame(node.anchor) }
        let padding = node.padding
        let frame = isWrapped ? natural.mapLinearly { $0.padded(padding) } : natural
        // A line takes no room: its own space is its parent's, from its origin, unless it's moved.
        let isLine = if case .line = node.content { true } else { false }
        tree.add(
            identity, in: parent, slot: isLine ? .zero : slot.point(at: node.anchor),
            placement: move?.placement(node.placement, at: node.anchor) ?? node.placement, anchor: anchoring,
            size: frame, scale: scale, rotation: node.rotation, timing: timing, named: node.name)
        // Drawn as text, it says it already.
        let says: Layer.Text? = if case .text = own.content { nil } else { own.text }
        return Fitted(
            content: move?.content(own.content) ?? own.content, size: natural, frame: frame, scale: scale,
            says: says)
    }

    /// A node's own layer, holding what it is. Where it is, is worked out once every element is placed.
    @inline(never)
    private static func layer(
        _ node: Node, _ identity: Identity, _ content: Layer.Content, size: Animated<Size>, _ fitted: Fitted,
        windows: [Run.Window], says: Layer.Text?
    ) -> Layer {
        Layer(
            identity: identity, content: content, position: .own(.constant(.zero)), anchor: .own(.constant(.zero)),
            size: size, scale: fitted.scale, rotation: node.rotation, opacity: node.opacity, filters: node.filters,
            windows: windows, says: says)
    }

    /// What a node with padding, a background or a mask is made of: its background, then what it is, inside its padding.
    @inline(never)
    private static func wrapped(
        _ fitted: Fitted, _ node: Node, _ identity: Identity, _ inside: Identity, timing: Timing,
        _ typesetter: Typesetter, _ tree: inout LayerTree
    ) -> [Layer] {
        let padding = node.padding
        let middle = fitted.size.mapLinearly {
            Point(x: padding.leading.points + $0.width.points / 2, y: padding.top.points + $0.height.points / 2)
        }
        tree.add(
            inside, in: identity, slot: .zero, placement: middle.mapLinearly { Placement($0) }, anchor: .frame(.center),
            size: fitted.size, scale: 1, rotation: .constant(.zero), timing: timing, named: nil)
        let held = Layer(
            identity: inside, content: fitted.content, position: .own(.constant(.zero)),
            anchor: .own(.constant(.zero)), size: fitted.size, scale: 1, rotation: .constant(.zero), opacity: 1,
            filters: [], windows: [], says: fitted.says)
        guard let background = node.background else { return [held] }
        let behind = identity.appending(.background)
        let size = filling(background.size.behind.extent, fitted.frame)
        tree.add(
            behind, in: identity, slot: .zero,
            placement: fitted.frame.mapLinearly { Placement(Point(x: $0.width.points / 2, y: $0.height.points / 2)) },
            anchor: .frame(.center), size: size, scale: 1, rotation: .constant(.zero), timing: timing, named: nil)
        return [
            Layer(
                identity: behind, content: .shape(Layer.Shape(background, setBy: typesetter)),
                position: .own(.constant(.zero)), anchor: .own(.constant(.zero)), size: size, scale: 1,
                rotation: .constant(.zero), opacity: 1, filters: node.backgroundFilters, windows: []),
            held,
        ]
    }

    /// A node's own size as the scene starts, without padding, when it's offered some room.
    static func natural(_ node: Node, offered room: Size, font around: Font, _ measure: Measure) -> Size {
        let font = node.font(around: around)
        switch node.content {
        case .line: return .zero
        case .shape(let drawn):
            if case .text(let text) = drawn.size {
                return lines(text, offered: room, font: text.font ?? font, measure).size
            }
            return drawn.size.extent.value(at: .start, .none).size(filling: room)
        case .audio: return .zero
        case .camera: return room
        case .run(_, let nodes):
            // A run is a time of its own, not a space: it's as big as the room it's offered, so what it holds is
            // where it would be with no run around it. Offered none, as in a line of things, it's as big as they are.
            let frames = nodes.map { frame($0, offered: .zero, font: font, measure) }
            return Size(
                width: room.width > .zero
                    ? room.width : Distance(clamping: frames.map({ $0.width.points }).max() ?? 0),
                height: room.height > .zero
                    ? room.height : Distance(clamping: frames.map({ $0.height.points }).max() ?? 0))
        case .group(let nodes), .part(_, let nodes):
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
            let nodes = nodes.map { $0.inLine(direction, spacing: spacing) }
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

    /// Text as it's painted: in one colour, as text. Any other way it's its letters, a shape as big as the text; revealed,
    /// each piece of it a shape of its own in the same frame, so one paint goes across them all, as opaque as its share of
    /// what's revealed, and drawn on in its turn.
    private static func text(
        _ text: Layer.Text, _ drawn: Drawn, size: Size, _ identity: Identity, timing: Timing, _ typesetter: Typesetter,
        _ measure: Measure, _ tree: inout LayerTree
    ) -> Layer.Content {
        if drawn.coats.count == 1, drawn.coats[0].stroke == nil, let color = drawn.coats[0].paint.color {
            return .text(text.colored(color))
        }
        let letters = text.lettering(measure.outline)
        func shape(_ coats: [Drawn.Coat], _ letters: @escaping (_ start: Double) -> Path) -> Layer.Content {
            func lettering(_ start: Double) -> Outline {
                let letters = letters(start)
                return .path { letters.path(in: $0) }
            }
            return .shape(
                Layer.Shape(outline: text.path?.start.map(lettering) ?? .constant(lettering(0)), coats: coats))
        }
        guard let reveal = text.reveal else {
            return shape(drawn.coats) { Path(letters.paths(startingAt: $0), in: size) }
        }
        let count = letters.count
        let lengths = letters.paths(startingAt: text.path?.start.value(at: .start, .none) ?? 0).map { $0.length }
        let whole = lengths.reduce(0, +)
        // How much of all of them comes before each.
        let before = lengths.reduce(into: [0.0]) { $0.append($0[$0.count - 1] + $1) }
        let middle = Point(x: size.width.points / 2, y: size.height.points / 2)
        return .group(
            (0..<count).map { place in
                let piece = identity.appending(.placed(kind: "piece", place: place))
                tree.add(
                    piece, in: identity, slot: .zero, placement: .constant(Placement(middle)), anchor: .frame(.center),
                    size: .constant(size), scale: 1, rotation: .constant(.zero), timing: timing, named: nil)
                let (before, length) = (before[place], lengths[place])
                let coats = drawn.coats.map { coat in
                    coat.part { length > 0 ? min(1, max(0, ($0 * whole - before) / length)) : 0 }
                }
                return Layer(
                    identity: piece,
                    content: shape(coats) { Path([letters.path(of: place, startingAt: $0)], in: size) },
                    position: .own(.constant(.zero)), anchor: .own(.constant(.zero)), size: .constant(size), scale: 1,
                    rotation: .constant(.zero),
                    opacity: reveal.fraction.map { Layer.Text.opacity(ofPieceAt: place, of: count, showing: $0) },
                    filters: [], windows: [])
            })
    }

    /// Text in a font broken into lines by the renderer's engine, wrapping to the width it's offered, if any, each line
    /// placed one under another by the text's alignment; and how big all of them are.
    static func lines(_ text: Text, offered room: Size, font: Font, _ measure: Measure) -> (
        text: Layer.Text, size: Size
    ) {
        let offered = room.width > .zero ? room.width : nil
        // Whether its lines at a size fit: no more of them than it may have, none wider than what it's offered. One
        // line is set unbroken, so it's as wide as all it says.
        func set(_ font: Font) -> (lines: [Measure.Line], fits: Bool) {
            let lines = measure.lines(text.string, font, text.lineLimit == 1 ? nil : offered)
            let isShort = text.lineLimit.map { lines.count <= $0 } ?? true
            let isNarrow = offered.map { width in lines.allSatisfy { $0.size.width.points <= width.points + 0.01 } } ?? true
            return (lines, isShort && isNarrow)
        }
        // The size it's meant to have, or where that doesn't fit and it may give, the biggest that does: found between
        // the smallest it may be and its own, to a hundredth of its size.
        var (font, measured) = (font, [Measure.Line]())
        if text.path != nil {
            // Along a path, one line, unwrapped: where it breaks, a space.
            measured = measure.lines(String(text.string.map { $0.isNewline ? " " : $0 }), font, nil)
        } else {
            var whole = set(font)
            if !whole.fits, text.minimumScaleFactor < 1 {
                var (small, big) = (text.minimumScaleFactor, 1.0)
                var fitted = (font: font.scaled(by: small), set: set(font.scaled(by: small)))
                while fitted.set.fits, big - small > 0.01 {
                    let middle = (small + big) / 2
                    let tried = set(font.scaled(by: middle))
                    if tried.fits { (small, fitted) = (middle, (font.scaled(by: middle), tried)) } else { big = middle }
                }
                (font, whole) = (fitted.font, fitted.set)
            }
            // What's past its last line isn't set.
            measured = text.lineLimit.map { Array(whole.lines.prefix($0)) } ?? whole.lines
        }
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
                offsets: line.offsets, glyphs: line.glyphs, starts: line.starts)
        }
        let height = top - (lines.isEmpty ? 0 : text.lineSpacing.points)
        return (
            Layer.Text(
                string: text.string, font: font, color: text.color ?? .constant(.white), lines: lines,
                reveal: text.reveal,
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
        default:
            .function(changing: extent.changes.union(frame.changes)) { moment, inputs in
                extent.value(at: moment, inputs).size(filling: frame.value(at: moment, inputs))
            }
        }
    }
}

extension Typesetter {
    /// Letters in the font around them, as a renderer's engine sets them with all the room they want.
    init(font: Font, _ measure: Measure) {
        self.init { text, start in
            let (lines, size) = Composition.lines(text, offered: .zero, font: text.font ?? font, measure)
            return Path(lines.lettering(measure.outline).paths(startingAt: start), in: size)
        }
    }
}

extension Path {
    /// Several paths as one, in a view box.
    fileprivate init(_ paths: [Layer.Path], in size: Size) {
        let drawn = paths.filter { !$0.segments.isEmpty }
        self.init(
            start: drawn.first?.start ?? .zero,
            segments: drawn.enumerated().flatMap { index, path in
                (index == 0 ? [] : [.move(to: path.start)]) + path.segments
            }, in: size)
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
    /// The layer, and every layer inside it, where the space they're in has them, a line's points too.
    func positioned(in space: Space) -> Layer {
        let place = space.place(of: identity)
        let content: Content =
            switch self.content {
            case .group(let layers): .group(layers.map { $0.positioned(in: space) })
            case .masked(let layers, let mask):
                .masked(layers.map { $0.positioned(in: space) }, mask: mask.map { $0.positioned(in: space) })
            case .line(let line): .line(line.resolved(line.placements.map { space.resolve($0, for: place) }))
            case .shape(let shape): .shape(shape.matched(in: size))
            case .text: self.content
            }
        return Layer(
            identity: identity, content: content, position: space.position(of: place),
            anchor: space.anchor(of: place),
            size: size,
            scale: scale, rotation: rotation, opacity: opacity, filters: filters, windows: windows, says: says)
    }
}
