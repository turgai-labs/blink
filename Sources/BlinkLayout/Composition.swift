@_exported public import Blink

/// How a renderer's text engine lays text in a font out: the lines it breaks it into, at each `\n` and, given a width, wherever a
/// line would be wider, each as big as the engine draws it. Only the engine that draws text knows, so a renderer gives
/// it to layout.
public struct Measure {
    let lines: (_ string: String, _ font: Font, _ width: Distance?) -> [Line]
    /// A glyph's outline, in points from its origin on the baseline, down positive; none from an engine that gives
    /// none, or for a glyph with no outline, as a space has none.
    let outline: (_ glyph: Glyph.Shape) -> Layer.Path?

    /// A line as the engine draws it: its text, without the spaces it broke at, how big it is, where each of its
    /// characters is, and the glyphs it's drawn with.
    public struct Line: Hashable {
        public let string: String
        public let size: Size
        /// How far down the line its baseline is, from its top: where the engine sets its letters.
        public let baseline: Distance
        /// How far from the line's left each of its characters starts, then where the last one ends: one more than it
        /// has characters.
        public let offsets: [Double]
        /// The glyphs it's drawn with, where the engine sets them; none from an engine that gives none.
        public let glyphs: [Glyph]
        /// Where the characters start that aren't drawn joined with the one before, the first always one: a renderer can
        /// set each apart from the last. Only the first from an engine that doesn't say.
        public let starts: [Start]

        public init(
            _ string: String, size: Size, baseline: Distance, offsets: [Double], glyphs: [Glyph] = [],
            starts: [Start] = [Start(character: 0, at: 0)]
        ) {
            precondition(offsets.count == string.count + 1, "a line has an offset for each character, and its end")
            precondition(starts.first?.character == 0, "a line's first character starts it")
            (self.string, self.size, self.baseline, self.offsets, self.glyphs, self.starts) = (
                string, size, baseline, offsets, glyphs, starts
            )
        }
    }

    /// A character of a line and where its glyph is set, across from the line's left: kerned, not always where the room
    /// for it starts.
    public struct Start: Hashable {
        public let character: Int
        public let across: Double

        public init(character: Int, at across: Double) { (self.character, self.across) = (character, across) }
    }

    /// Characters drawn joined, a ligature's or a word's in a script that joins its letters, or one on its own; and how
    /// far they start from the left of what they're part of.
    public struct Part: Hashable {
        public let string: String
        public let start: Double
    }

    /// A glyph of a line: which, and where the engine sets it.
    public struct Glyph: Hashable {
        public let shape: Shape
        /// Where its origin is: across from the line's left, and down from its baseline.
        public let position: Point

        /// Which glyph of which face: the face as the engine names it, size included, as a line can mix faces where
        /// the engine falls back to another for characters its font hasn't; and the glyph's number in it.
        public struct Shape: Hashable {
            public let face: String
            public let id: Int

            public init(face: String, id: Int) { (self.face, self.id) = (face, id) }
        }

        public init(_ shape: Shape, at position: Point) { (self.shape, self.position) = (shape, position) }
    }

    public init(
        _ lines: @escaping (_ string: String, _ font: Font, _ width: Distance?) -> [Line],
        outline: @escaping (_ glyph: Glyph.Shape) -> Layer.Path? = { _ in nil }
    ) {
        (self.lines, self.outline) = (lines, outline)
    }

    /// The same, asking the engine only once for each line and each glyph: laying a scene out asks for the same ones
    /// again and again, for how big an element is, for where it goes, and for what it draws.
    func remembering() -> Measure {
        struct Asked: Hashable {
            let string: String
            let font: Font
            let width: Distance?
        }
        var known: [Asked: [Line]] = [:]
        var outlines: [Glyph.Shape: Layer.Path?] = [:]
        return Measure(
            { string, font, width in
                let asked = Asked(string: string, font: font, width: width)
                if let lines = known[asked] { return lines }
                let lines = self.lines(string, font, width)
                known[asked] = lines
                return lines
            },
            outline: { glyph in
                if let outline = outlines[glyph] { return outline }
                let outline = self.outline(glyph)
                outlines[glyph] = .some(outline)
                return outline
            })
    }
}

/// A rectangle in a scene's points: its top left corner, and how big it is.
public struct Rect: Hashable {
    public let origin: Point
    public let size: Size

    /// Whether some of it is in another.
    public func meets(_ other: Rect) -> Bool {
        origin.x < other.origin.x + other.size.width.points && other.origin.x < origin.x + size.width.points
            && origin.y < other.origin.y + other.size.height.points && other.origin.y < origin.y + size.height.points
    }

    public init(origin: Point, size: Size) { (self.origin, self.size) = (origin, size) }

    /// The point a fraction across and down it.
    public func point(at anchor: Anchor) -> Point {
        Point(x: origin.x + anchor.x * size.width.points, y: origin.y + anchor.y * size.height.points)
    }
}

extension Rect {
    private init(left: Double, top: Double, right: Double, bottom: Double) {
        self.init(
            origin: Point(x: left, y: top),
            size: Size(width: Distance(clamping: right - left), height: Distance(clamping: bottom - top)))
    }
    private var right: Double { origin.x + size.width.points }
    private var bottom: Double { origin.y + size.height.points }

    /// The same, so much bigger on every side.
    public func grown(by edge: Double) -> Rect {
        Rect(left: origin.x - edge, top: origin.y - edge, right: right + edge, bottom: bottom + edge)
    }
    package func moved(x: Double, y: Double) -> Rect {
        Rect(origin: Point(x: origin.x + x, y: origin.y + y), size: size)
    }
    /// The smallest that holds both.
    package func joined(_ other: Rect) -> Rect {
        Rect(
            left: min(origin.x, other.origin.x), top: min(origin.y, other.origin.y), right: max(right, other.right),
            bottom: max(bottom, other.bottom))
    }
    /// Whether all of another is in it.
    func holds(_ other: Rect) -> Bool {
        origin.x <= other.origin.x && origin.y <= other.origin.y && other.right <= right && other.bottom <= bottom
    }
    /// The same, a point in from each edge, where a drawn edge is part see-through: but not from an edge that's at
    /// or past the edge of a room, as nothing shows past that. None when nothing's left.
    func inside(_ room: Rect?) -> Rect? {
        guard let room else {
            return size.width.points > 2 && size.height.points > 2 ? grown(by: -1) : nil
        }
        let (left, top) = (
            origin.x <= room.origin.x ? room.origin.x : origin.x + 1,
            origin.y <= room.origin.y ? room.origin.y : origin.y + 1
        )
        let (right, bottom) = (
            right >= room.right ? room.right : right - 1, bottom >= room.bottom ? room.bottom : bottom - 1
        )
        return left < right && top < bottom ? Rect(left: left, top: top, right: right, bottom: bottom) : nil
    }
    /// What's in both; none when they don't meet.
    func shared(_ other: Rect) -> Rect? {
        let (left, top) = (max(origin.x, other.origin.x), max(origin.y, other.origin.y))
        let (right, bottom) = (min(right, other.right), min(bottom, other.bottom))
        return left < right && top < bottom ? Rect(left: left, top: top, right: right, bottom: bottom) : nil
    }
}

/// A scene laid out, a composition as Lottie and After Effects have them: its elements as layers, where they are and how
/// big they are in points, each value still a track.
/// Laid out once, before time, as Core Animation lays out once and then animates: how big an element naturally is and
/// the place it's given don't change over time, so the tracks stay tracks, and their curves stay exact.
///
/// Elements stack in the middle of what holds them: the scene, a group, a run, a part. A stack lines them up one
/// under another or side by side. An element's frame is its own size plus its padding; a box fills the room it's offered, the
/// scene's or what holds it, unless its size is fixed; a background fills the frame of what it's behind.
public struct Composition {
    public let scene: Scene
    /// Where everything in it is, for what's placed by something that moves.
    let space: Space
    /// The scene's layers, back to front.
    public let layers: [Layer]
    /// What this composition is known by, however often it's copied: what an output worked out from it, it can keep.
    package let token = Token()
    package final class Token {}
    /// The scene's sounds: each audio, and each video with sound, that isn't muted, on its own time. Beside the
    /// layers, not among them, as a sound track is beside a movie's picture.
    public let sounds: [Sound]
    /// The outline of each glyph its text is drawn with, once each, as the measure gave them: what a renderer that
    /// can't ask a text engine draws text's shape from.
    public let outlines: [Measure.Glyph.Shape: Layer.Path]
    /// When each thing can't be seen for what's in front of it: worked out once, from the scene.
    package fileprivate(set) var covered: Covered

    /// Lays a scene out, with text as big as a renderer's engine makes it. Text with no font of its own or around it is
    /// in the system's at 17 points, SwiftUI's body size.
    public init(_ scene: Scene, measure: Measure) {
        self.scene = scene
        let measure = measure.remembering()
        func place(in tree: inout LayerTree) -> [Layer] {
            Self.stacked(
                scene.nodes, in: scene.size, under: .scene, in: nil, timing: .scene, loudness: .full,
                font: .system(size: 17), measure,
                &tree)
        }
        let end = Moment.start + scene.length
        var tree = LayerTree(until: end)
        var placed = place(in: &tree)
        // Matched elements take each other's frames, which are known once everything is laid out in its own: then it's
        // laid out again, with each moving between them.
        let moves = tree.matchedMoves()
        if !moves.isEmpty {
            tree = LayerTree(until: end, moves: moves)
            placed = place(in: &tree)
        }
        let space = tree.space
        self.space = space
        layers = placed.map { $0.positioned(in: space) }
        sounds = tree.sounds
        var outlines: [Measure.Glyph.Shape: Layer.Path] = [:]
        for layer in layers {
            layer.visit { layer in
                guard case .text(let text) = layer.content else { return }
                for line in text.lines {
                    for glyph in line.glyphs where outlines[glyph.shape] == nil {
                        if let outline = measure.outline(glyph.shape) { outlines[glyph.shape] = outline }
                    }
                }
            }
        }
        self.outlines = outlines
        covered = Self.covered(layers, in: Rect(origin: .zero, size: scene.size), during: .start...end)
    }

    /// A sound in a scene, a video's or an audio's: which moment of its file sounds, and how loud, at each moment of
    /// the scene it sounds at.
    public struct Sound {
        /// The file a sound is in.
        public enum File: Hashable {
            case video(VideoAsset)
            case audio(AudioAsset)

            public var name: String {
                switch self {
                case .video(let asset): asset.name
                case .audio(let asset): asset.name
                }
            }
            public var source: FileSource {
                switch self {
                case .video(let asset): asset.source
                case .audio(let asset): asset.source
                }
            }
        }

        public let identity: Identity
        public let file: File
        /// What sounds at a moment of the scene; nothing while it isn't in the scene, or is outside its file.
        let sounding: (_ scene: Moment, Inputs) -> (moment: Moment, volume: Volume)?

        /// What sounds at a moment of the scene: the moment of its file, and how loud. Nothing while it's silent.
        public func playing(at moment: Moment, _ inputs: Inputs = .none) -> (moment: Moment, volume: Volume)? {
            sounding(moment, inputs)
        }
    }

    /// The scene at a frame, ready to draw.
    public func picture(at frame: Frame, _ inputs: Inputs = .none) -> Picture {
        picture(at: scene.rate.moment(of: frame), inputs)
    }

    /// The same scene with everything drawn, whatever it's behind: what a picture that leaves things out is checked
    /// against, as what's left out mustn't be missed.
    package var withNothingCovered: Composition {
        var all = self
        all.covered = .none
        return all
    }

    /// The scene at any moment, on a frame or between frames, ready to draw.
    public func picture(at moment: Moment, _ inputs: Inputs = .none) -> Picture {
        var evaluation = Evaluation(in: space, inputs, less: covered)
        return Picture(
            size: scene.size, background: scene.background,
            items: Picture.items(layers, at: moment, scene: moment, &evaluation, in: .scene))
    }
}

/// An element laid out: where its anchor is and how big its frame is, how scaled and how opaque, over time. What
/// renderers read: a box fills its frame, a line of text sits in the middle of it, and a group's layers are placed
/// in it, from its top left.
public struct Layer {
    public var identity: Identity { contents.identity }
    public var content: Content { contents.content }
    /// Where its anchor is, in the space of what holds it: a group's, from its frame's top left, or the scene's.
    public var position: Course<Point> { contents.position }
    /// The point of its own its position is, and that it scales and turns around, as After Effects' Anchor Point: a
    /// point of its frame, or for a camera, the point it's on.
    public var anchor: Course<Point> { contents.anchor }
    public var size: Animated<Size> { contents.size }
    public var scale: Animated<Scale> { contents.scale }
    /// How far it's turned around its anchor.
    public var rotation: Animated<Angle> { contents.rotation }
    public var opacity: Animated<Opacity> { contents.opacity }
    /// What's done to its picture once it's drawn, in order: all of it, as scaled, turned and opaque as it is.
    public var filters: [Blink.Filter] { contents.filters }
    /// Whether it's made from what's drawn behind it, and not only from what it holds.
    public var readsBehind: Bool { filters.contains { $0.readsBehind } }
    /// How its own time is read from the time of what holds it, as Core Animation's timing is of a layer's: each
    /// window read through the next, the first nearest it. Everything it is and holds is on that time, and it shows
    /// only while every window does. None when its time is its holder's.
    public var windows: [Run.Window] { contents.windows }

    /// The text whose letters it's painted as, for an output whose text can be selected and read aloud to say; none when
    /// it's drawn as text already, or isn't one.
    public var says: Text? { contents.says }

    /// All it is, in one place: layout makes a layer once and nothing changes it after, so what holds it, or goes
    /// through it in a frame, shares it rather than copying each part.
    private final class Contents {
        let identity: Identity
        let content: Content
        let position: Course<Point>
        let anchor: Course<Point>
        let size: Animated<Size>
        let scale: Animated<Scale>
        let rotation: Animated<Angle>
        let opacity: Animated<Opacity>
        let filters: [Blink.Filter]
        let windows: [Run.Window]
        let says: Text?

        init(
            identity: Identity,
            content: Content,
            position: Course<Point>,
            anchor: Course<Point>,
            size: Animated<Size>,
            scale: Animated<Scale>,
            rotation: Animated<Angle>,
            opacity: Animated<Opacity>,
            filters: [Blink.Filter],
            windows: [Run.Window],
            says: Text?
        ) {
            self.identity = identity
            self.content = content
            self.position = position
            self.anchor = anchor
            self.size = size
            self.scale = scale
            self.rotation = rotation
            self.opacity = opacity
            self.filters = filters
            self.windows = windows
            self.says = says
        }
    }
    private let contents: Contents
    /// What tells it from every other layer, without reading what it is.
    var key: ObjectIdentifier { ObjectIdentifier(contents) }

    init(
        identity: Identity,
        content: Content,
        position: Course<Point>,
        anchor: Course<Point>,
        size: Animated<Size>,
        scale: Animated<Scale>,
        rotation: Animated<Angle>,
        opacity: Animated<Opacity>,
        filters: [Blink.Filter],
        windows: [Run.Window],
        says: Text? = nil
    ) {
        contents = Contents(
            identity: identity, content: content, position: position, anchor: anchor, size: size, scale: scale,
            rotation: rotation, opacity: opacity, filters: filters, windows: windows, says: says)
    }

    /// Its own moment at a moment of what holds it; none while it isn't showing.
    public func moment(at holder: Moment, _ inputs: Inputs = .none) -> Moment? {
        windows.reversed().reduce(holder) { moment, window in moment.flatMap { window.moment(at: $0, inputs) } }
    }

    public indirect enum Content {
        case text(Text)
        case line(Line)
        case shape(Shape)
        case group([Layer])
        /// Layers showing only through others: where the mask's layers are opaque, and as opaque as they are.
        case masked([Layer], mask: [Layer])
    }

    /// Whether it's a piece of a text painted as shapes, one of those the text is revealed in, in the text's frame.
    package var isPieceOfText: Bool {
        if case .placed(kind: "piece", _) = identity.steps.last { true } else { false }
    }

    /// What it's painted with itself: a shape's coats, or a line's one. Text has its colour.
    var coats: [Drawn.Coat] {
        switch content {
        case .shape(let shape): shape.coats
        case .line(let line): [line.coat]
        case .text, .group, .masked: []
        }
    }

    /// Whether it or a layer it holds is one of those asked for: a group's, a run's, and what a mask masks, then the
    /// mask's. Looks no further than the first, and makes no list of them.
    public func contains(where isOne: (Layer) -> Bool) -> Bool {
        if isOne(self) { return true }
        return switch content {
        case .group(let layers): layers.contains { $0.contains(where: isOne) }
        case .masked(let layers, let mask):
            layers.contains { $0.contains(where: isOne) } || mask.contains { $0.contains(where: isOne) }
        case .text, .line, .shape: false
        }
    }

    /// Itself, then every layer it holds, those behind first.
    public func visit(_ body: (Layer) -> Void) {
        body(self)
        switch content {
        case .group(let layers): for layer in layers { layer.visit(body) }
        case .masked(let layers, let mask):
            for layer in layers { layer.visit(body) }
            for layer in mask { layer.visit(body) }
        case .text, .line, .shape: break
        }
    }

    /// An outline in the frame, whatever size that is then, and what it's painted with, the first at the back.
    public struct Shape {
        public let outline: Animated<Outline>
        public let coats: [Drawn.Coat]
        /// The same outline, its moves' ends matched already, as each frame draws it.
        package private(set) var drawn: Animated<Outline>

        public typealias Outline = Blink.Outline

        /// What's drawn for an element, any letters in it set.
        init(_ drawn: Drawn, setBy typesetter: Typesetter) {
            self.init(outline: drawn.outline.mapLinearly { $0.set(by: typesetter) }, coats: drawn.coats)
        }
        init(outline: Animated<Outline>, coats: [Drawn.Coat]) {
            (self.outline, self.coats, drawn) = (outline, coats, outline)
        }

        /// Its moves' ends matched, in the frame it moves in: once, rather than in every frame it's drawn in.
        func matched(in frame: Animated<Size>) -> Shape {
            guard case .track(let track) = outline else { return self }
            var shape = self
            shape.drawn = .track(track.matched(in: frame))
            return shape
        }
        /// Its geometry at a moment of its own time, in the frame it's in then.
        package func geometry(at moment: Moment, _ inputs: Inputs, in frame: Size) -> Outline.Geometry {
            drawn.value(at: moment, inputs).geometry(in: frame)
        }

        /// How one of its coats is known apart: the first as the shape is.
        package static func identity(_ identity: Identity, coat index: Int) -> Identity {
            index == 0 ? identity : identity.appending(.placed(kind: "coat", place: index))
        }
    }

    /// Text in its frame, which is as big as its lines: each line where layout put it.
    public struct Text {
        public let string: String
        public let font: Font
        public let color: Animated<Color>
        public let lines: [Line]
        /// How it shows, piece by piece, and how much of it shows; all of it when it isn't revealed.
        public let reveal: (unit: Blink.Text.Unit, fraction: Animated<Double>)?
        /// The path it's set along, in its frame, and the fraction of the way along it it starts; none when it's set
        /// in lines.
        public let path: (path: Path, start: Animated<Double>)?

        /// A line of the text: its middle, in the text's frame, how big it is, where its characters are, and the
        /// glyphs it's drawn with.
        public struct Line: Hashable {
            public let string: String
            public let center: Point
            public let size: Size
            /// How far down the line its baseline is, from its top.
            public let baseline: Distance
            /// How far from the line's left each character starts, then where the last ends.
            public let offsets: [Double]
            /// Its glyphs, each from the line's left and its baseline; none from an engine that gives none.
            public let glyphs: [Measure.Glyph]
            /// Where the characters start that aren't drawn joined with the one before.
            public let starts: [Measure.Start]
        }

        /// A piece of the text drawn on its own: a line, or a word or character of one when the text is revealed by
        /// them, where the renderer's engine set it.
        public struct Piece: Hashable {
            public let string: String
            /// What it is among the text's pieces: a line, or a word or character of one.
            public let steps: [Identity.Step]
            /// Its place among the pieces, from the first: the order they're revealed in.
            public let place: Int
            public let center: Point
            public let size: Size
            public let baseline: Distance
            /// How far its middle is from the start of its line: where it's set along a path.
            public let along: Double
            /// Its characters, in order, those drawn joined together.
            public let parts: [Measure.Part]
        }

        /// Where each of its characters is in its frame, line after line, without the spaces lines broke at.
        public let characters: [Rect]

        /// Its pieces: its lines, or the words or characters of them when it's revealed by them. Set along a path,
        /// it's in characters, each turned its own way; revealed by words or lines, a character is as opaque as its
        /// word's or line's place says.
        public let pieces: [Piece]
        /// How many pieces it's revealed in, one after another: its lines, words or characters.
        public let revealedPieces: Int

        init(
            string: String, font: Font, color: Animated<Color>, lines: [Line],
            reveal: (unit: Blink.Text.Unit, fraction: Animated<Double>)?, path: (path: Path, start: Animated<Double>)?
        ) {
            (self.string, self.font, self.color, self.lines) = (string, font, color, lines)
            (self.reveal, self.path) = (reveal, path)
            // Worked out once: every frame goes through them.
            characters = lines.flatMap { line in
                let (left, top) = (
                    line.center.x - line.size.width.points / 2, line.center.y - line.size.height.points / 2
                )
                return zip(line.offsets, line.offsets.dropFirst()).map { start, end in
                    Rect(
                        origin: Point(x: left + start, y: top),
                        size: Size(width: Distance(clamping: end - start), height: line.size.height))
                }
            }
            pieces = Self.pieces(of: lines, by: reveal?.unit ?? .lines, isAlongPath: path != nil)
            revealedPieces = (pieces.map { $0.place }.max() ?? -1) + 1
        }

        private static func pieces(of lines: [Line], by unit: Blink.Text.Unit, isAlongPath: Bool) -> [Piece] {
            var place = 0
            return lines.enumerated().flatMap { index, line -> [Piece] in
                let lineStep = Identity.Step.placed(kind: "line", place: index)
                let left = line.center.x - line.size.width.points / 2
                let characters = Array(line.string)
                // Each from where the first is drawn, as a piece is set from its left.
                func parts(_ range: Range<Int>) -> [Measure.Part] {
                    guard range.count > 1 else { return [Measure.Part(string: String(characters[range]), start: 0)] }
                    var starts = line.starts.filter { range.contains($0.character) }
                    if starts.first?.character != range.lowerBound {
                        starts.insert(
                            Measure.Start(character: range.lowerBound, at: line.offsets[range.lowerBound]), at: 0)
                    }
                    let ends = starts.dropFirst().map { $0.character } + [range.upperBound]
                    return zip(starts, ends).map { start, end in
                        Measure.Part(
                            string: String(characters[start.character..<end]), start: start.across - starts[0].across)
                    }
                }
                guard unit != .lines || isAlongPath else {
                    defer { place += 1 }
                    return [
                        Piece(
                            string: line.string, steps: [lineStep], place: place, center: line.center, size: line.size,
                            baseline: line.baseline, along: line.size.width.points / 2,
                            parts: parts(0..<characters.count))
                    ]
                }
                // Each unit as the range of characters it spans: a line's is all of them.
                var ranges: [Range<Int>] = []
                for (index, character) in characters.enumerated() where !character.isWhitespace {
                    if unit != .characters, let last = ranges.last, unit == .lines || last.upperBound == index {
                        ranges[ranges.count - 1] = last.lowerBound..<(index + 1)
                    } else {
                        ranges.append(index..<(index + 1))
                    }
                }
                func piece(_ range: Range<Int>, steps: [Identity.Step], place: Int) -> Piece {
                    let (start, end) = (line.offsets[range.lowerBound], line.offsets[range.upperBound])
                    return Piece(
                        string: String(characters[range]), steps: [lineStep] + steps, place: place,
                        center: Point(x: left + (start + end) / 2, y: line.center.y),
                        size: Size(width: Distance(clamping: end - start), height: line.size.height),
                        baseline: line.baseline, along: (start + end) / 2, parts: parts(range))
                }
                guard isAlongPath else {
                    return ranges.enumerated().map { number, range in
                        defer { place += 1 }
                        return piece(
                            range, steps: [.placed(kind: unit == .words ? "word" : "character", place: number)],
                            place: place)
                    }
                }
                // Along a path, each character on its own, at its unit's place.
                return ranges.flatMap { range in
                    defer { place += 1 }
                    return range.filter { !characters[$0].isWhitespace }.map {
                        piece($0..<($0 + 1), steps: [.placed(kind: "character", place: $0)], place: place)
                    }
                }
            }
        }

        /// A point of one of its characters, a fraction across and down it, as it's drawn starting this fraction of the
        /// way along its path: turned with it. A character beyond either end of the path is where it would be in a line.
        func character(_ index: Int, at anchor: Anchor, startingAt start: Double) -> Point {
            let rect = characters[index]
            guard let line = lines.first,
                let placed = placed(
                    Piece(
                        string: "", steps: [], place: 0, center: rect.point(at: .center), size: rect.size,
                        baseline: line.baseline,
                        along: rect.point(at: .center).x - (line.center.x - line.size.width.points / 2), parts: []),
                    startingAt: start)
            else { return rect.point(at: anchor) }
            let (x, y) = ((anchor.x - 0.5) * rect.size.width.points, (anchor.y - 0.5) * rect.size.height.points)
            let turn = placed.rotation
            return Point(
                x: placed.center.x + turn.cosine * x - turn.sine * y,
                y: placed.center.y + turn.sine * x + turn.cosine * y)
        }

        /// Where a piece is drawn, set along its path starting this fraction of the way along: its middle, and how
        /// far it's turned; none when it's beyond either end. Its baseline is on the path.
        public func placed(_ piece: Piece, startingAt start: Double) -> (center: Point, rotation: Angle)? {
            guard let path = path?.path else { return (piece.center, .zero) }
            guard start.isFinite,
                let (point, way) = path.place(at: start * path.length + piece.along)
            else { return nil }
            // Down from the path, square to it, to the piece's middle: its baseline is on the path.
            let down = piece.size.height.points / 2 - piece.baseline.points
            return (Point(x: point.x - way.y * down, y: point.y + way.x * down), .towards(x: way.x, y: way.y))
        }

        /// The same in another colour.
        func colored(_ color: Animated<Color>) -> Text {
            Text(string: string, font: font, color: color, lines: lines, reveal: reveal, path: path)
        }

        /// The outlines of its letters, each from the middle of the piece it's in: worked out once, as only where the
        /// pieces are changes, along a path that moves.
        package struct Lettering {
            fileprivate let text: Text
            /// Those of each piece it's revealed in: its lines, when it isn't.
            fileprivate let letters: [[(piece: Piece, outline: Path)]]

            package var count: Int { letters.count }

            /// The outlines in the text's frame of one piece it's revealed in, together. Set along a path, each is turned
            /// with its character, and those beyond either end aren't there.
            package func path(of place: Int, startingAt start: Double) -> Path {
                var (first, segments): (Point?, [Path.Segment]) = (nil, [])
                for (piece, outline) in letters[place] {
                    guard let (center, turn) = text.placed(piece, startingAt: start) else { continue }
                    let path = outline.map {
                        Point(
                            x: center.x + turn.cosine * $0.x - turn.sine * $0.y,
                            y: center.y + turn.sine * $0.x + turn.cosine * $0.y)
                    }
                    if first == nil { first = path.start } else { segments.append(.move(to: path.start)) }
                    segments += path.segments
                }
                return Path(start: first ?? .zero, segments: segments)
            }

            /// Those of every piece.
            package func paths(startingAt start: Double) -> [Path] {
                letters.indices.map { path(of: $0, startingAt: start) }
            }
        }

        package func lettering(_ outline: (Measure.Glyph.Shape) -> Path?) -> Lettering {
            var letters = [[(piece: Piece, outline: Path)]](repeating: [], count: revealedPieces)
            let pieces = Dictionary(grouping: pieces) { $0.steps[0] }
            for (index, line) in lines.enumerated() {
                precondition(
                    !line.glyphs.isEmpty || line.string.allSatisfy { $0.isWhitespace },
                    "painting a text needs its letters' outlines, which its measure doesn't give")
                let held = pieces[.placed(kind: "line", place: index)] ?? []
                for glyph in line.glyphs {
                    // Of the piece it starts in.
                    guard let shape = outline(glyph.shape),
                        let piece = held.last(where: {
                            $0.along - $0.size.width.points / 2 <= glyph.position.x + 0.01
                        }) ?? held.first
                    else { continue }
                    let down = glyph.position.y + piece.baseline.points - piece.size.height.points / 2
                    letters[piece.place].append(
                        (piece, shape.map { Point(x: $0.x + glyph.position.x - piece.along, y: $0.y + down) }))
                }
            }
            return Lettering(text: self, letters: letters)
        }

        /// How opaque a piece is while a fraction of the text shows: each piece fades in, in turn, as its share of the
        /// fraction passes.
        public static func opacity(ofPieceAt place: Int, of count: Int, showing fraction: Double) -> Opacity {
            guard count > 0, fraction.isFinite else { return .solid }
            return Opacity(clamping: fraction * Double(count) - Double(place))
        }
    }
}

extension Size {
    /// The room left inside some insets; none when they take all of it.
    func inset(_ insets: Insets) -> Size {
        Size(
            width: Distance(clamping: width.points - insets.width.points),
            height: Distance(clamping: height.points - insets.height.points))
    }

    func padded(_ insets: Insets) -> Size {
        Size(
            width: Distance(clamping: width.points + insets.width.points),
            height: Distance(clamping: height.points + insets.height.points))
    }
}

// MARK: Pictures

/// A scene at one moment: boxes and lines of text where they are in the scene, back to front, ready to draw.
public struct Picture: Hashable, Sendable {
    public let size: Size
    public let background: Color
    public let items: Items

    init(size: Size, background: Color, items: [Item]) {
        (self.size, self.background, self.items) = (size, background, Items(items))
    }

    /// Items in order, those behind first. Closed: a stage goes through them and has its output draw each, and nothing
    /// else draws them. What only asks about them, as a glass's key does, reads them through `all`, which says so
    /// where it's imported.
    public struct Items: Hashable, Sendable {
        @_spi(Reading) public let all: [Item]

        init(_ all: [Item]) { self.all = all }

        public var isEmpty: Bool { all.isEmpty }
        /// Whether any of them, or anything they hold, is made from what's drawn behind it.
        public var readBehind: Bool { all.contains { $0.contains { $0.readsBehind } } }
    }

    /// A picture of only some of this one's items, as big, on nothing.
    public func only(_ items: Items) -> Picture {
        Picture(size: size, background: Color(sRGB: 0, alpha: 0), items: items.all)
    }

    public enum Item: Hashable, Sendable {
        /// Where it is, for what's behind it: all it reaches, and for glass all it reads through.
        public var area: Rect? {
            if case .filtered(let filtered) = self, case .glass(let look) = filtered.filter {
                return Picture.area(of: filtered, look)
            }
            return Picture.reach(of: [self])
        }

        /// Whether anything it draws reaches into an area.
        public func reaches(into area: Rect) -> Bool { Picture.reach(of: [self]).map { $0.meets(area) } ?? false }

        case rectangle(Rectangle)
        case text(Text)
        case path(PaintedPath)
        /// Items showing only through others.
        case masked(Masked)
        /// Items drawn as one picture, with a filter on it.
        case filtered(Filtered)

        public var identity: Identity {
            switch self {
            case .rectangle(let rectangle): rectangle.identity
            case .text(let text): text.identity
            case .path(let path): path.identity
            case .masked(let masked): masked.identity
            case .filtered(let filtered): filtered.identity
            }
        }

        /// What it's painted with; none for what isn't one shape.
        public var paint: Paint? {
            switch self {
            case .rectangle(let rectangle): rectangle.paint
            case .path(let path): path.paint
            case .text, .masked, .filtered: nil
            }
        }

        /// The video it's painted with; none for anything else.
        public var video: Video? {
            guard case .picture(let image) = paint, case .video(let asset, let moment) = image.content else {
                return nil
            }
            return Video(identity: identity, asset: asset, moment: moment)
        }

        /// Whether it or an item it holds is one of those asked for: a masked item's, then its mask's, and a filtered
        /// item's. Looks no further than the first, and makes no list of them.
        public func contains(where isOne: (Item) -> Bool) -> Bool {
            if isOne(self) { return true }
            return switch self {
            case .masked(let masked):
                masked.items.all.contains { $0.contains(where: isOne) }
                    || masked.mask.all.contains { $0.contains(where: isOne) }
            case .filtered(let filtered): filtered.items.all.contains { $0.contains(where: isOne) }
            case .rectangle, .text, .path: false
            }
        }

        /// Itself, then every item it holds, those behind first.
        public func visit(_ body: (Item) -> Void) {
            body(self)
            switch self {
            case .masked(let masked):
                for item in masked.items.all { item.visit(body) }
                for item in masked.mask.all { item.visit(body) }
            case .filtered(let filtered): for item in filtered.items.all { item.visit(body) }
            case .rectangle, .text, .path: break
            }
        }

        public var isGlass: Bool {
            if case .filtered(let filtered) = self, case .glass = filtered.filter { true } else { false }
        }

        /// Whether it's made from what's drawn behind it, and not only from what it holds.
        public var readsBehind: Bool {
            if case .filtered(let filtered) = self { filtered.filter.readsBehind } else { false }
        }
    }

    public struct Rectangle: Hashable, Sendable {
        public let identity: Identity
        public let center: Point
        public let size: Size
        /// How far it's turned around its centre.
        public let rotation: Angle
        public let radius: Distance
        public let paint: Paint
        /// How its edge is drawn, all of it; none when it's filled.
        public let stroke: Stroke?
        public let opacity: Opacity
        /// How much it's scaled: its size and its corners are that much bigger than they are by itself. With where its
        /// centre is and how it's turned, where it is; the rest is what it is.
        public let scale: Double

        /// The picture it's all of, with nothing of it cut off: an output can draw it as it is.
        public var whole: Image? {
            guard case .picture(let image) = paint, stroke == nil, radius == .zero else { return nil }
            let (x, y) = (abs(image.center.x - center.x), abs(image.center.y - center.y))
            let (width, height) = (
                size.width.points - image.size.width.points, size.height.points - image.size.height.points
            )
            return x < 0.000_1 && y < 0.000_1 && width > -0.000_1 && height > -0.000_1 ? image : nil
        }
    }

    /// What's painted at a moment, a shape's inside or its edge.
    public enum Paint: Hashable, Sendable {
        case color(Color)
        case gradient(Gradient)
        case picture(Image)

        /// Whether nothing painted with it shows.
        var isClear: Bool {
            switch self {
            case .color(let color): color.alpha == .unseen
            case .gradient(let gradient): gradient.stops.allSatisfy { $0.color.alpha == .unseen }
            case .picture: false
            }
        }
    }

    /// An edge at a moment, joined round: how wide it's drawn, its ends, and the part of it that shows, from one
    /// fraction of its length to another.
    public struct Stroke: Hashable, Sendable {
        public let width: Distance
        public let cap: Blink.Line.Cap
        public let from: Double
        public let to: Double

        /// Whether any of it shows: a stroke of nothing would still draw its ends.
        public var shows: Bool { to - from > 0.000_01 }
    }

    /// A gradient at a moment: its colours where they are along it, from one point of the scene to another.
    public struct Gradient: Hashable, Sendable {
        public struct Stop: Hashable, Sendable {
            public let color: Color
            public let location: Double
        }

        public let stops: [Stop]
        public let start: Point
        public let end: Point

        /// The same gradient with its ends placed somewhere else.
        public func map(_ place: (Point) -> Point) -> Gradient {
            Gradient(stops: stops, start: place(start), end: place(end))
        }
    }

    /// Something done to items' picture once they're drawn, at a moment and as big as they're drawn: softened, or a
    /// soft copy of their shape in a colour behind them. A radius is a Gaussian blur's standard deviation.
    public enum Filter: Hashable, Sendable {
        case blur(radius: Distance)
        case shadow(color: Color, radius: Distance, offset: Point)
        /// What's drawn behind the items, seen through glass in their shape.
        case glass(Glass)
        /// The items' picture as it is: one picture, as opaque as the filtered thing is, all of it together.
        case whole

        /// Whether it's made from what's drawn behind its items, and not only from them.
        public var readsBehind: Bool {
            switch self {
            case .blur, .shadow, .whole: false
            case .glass: true
            }
        }
    }

    /// Glass at a moment: its kind, its tint, and how much bigger than in its own points it's drawn, as how far its
    /// edges bend and how soft it is are.
    public struct Glass: Hashable, Sendable {
        public let variant: Blink.Glass.Variant
        public let tint: Color?
        public let scale: Double
    }

    /// Items drawn as one picture, with a filter on it.
    public struct Filtered: Hashable, Sendable {
        public let identity: Identity
        /// What it holds as it is by itself, in its own space, and where that is in the scene and how opaque: apart,
        /// as a shape's are. One that only moves holds what it held.
        public let own: Items
        public let placement: Placement
        public let opacity: Opacity
        public let filter: Filter

        init(identity: Identity, own: [Item], placement: Placement, opacity: Opacity, filter: Filter) {
            (self.identity, self.own, self.placement) = (identity, Items(own), placement)
            (self.opacity, self.filter) = (opacity, filter)
        }

        /// What it holds where it is in the scene: each placed, when it's asked for.
        public var items: Items { Items(own.all.map { $0.placed(by: placement, opacity) }) }

        /// The same where it is, as opaque as it is by itself: what its shape is, however faded it's shown. How
        /// faded that is, is how much of the finished picture shows, not what the picture is made from.
        public var shape: Items { Items(own.all.map { $0.placed(by: placement, .solid) }) }
    }

    /// A video that shows in a picture: which moment of its clip, for the item it's in.
    public struct Video: Sendable {
        public let identity: Identity
        public let asset: VideoAsset
        public let moment: Moment
    }

    /// The videos that show in it, in masks and filtered items too.
    public var videos: [Video] {
        var videos: [Video] = []
        visit { if let video = $0.video { videos.append(video) } }
        return videos
    }

    /// The picture files it shows, those inside masks too.
    package var images: Set<ImageAsset> {
        var images: Set<ImageAsset> = []
        visit {
            if case .picture(let image) = $0.paint, case .image(let asset) = image.content { images.insert(asset) }
        }
        return images
    }

    /// What's behind an item: of all that's drawn before it, what reaches into where it is. Where it is is its own to
    /// say: all it reaches, and for glass, which reads a little past its edge, all it reads through. The one answer to
    /// what's behind a thing, for whatever asks: what shows what's behind it, and what hides it.
    public func behind(_ identity: Identity) -> [Item] { Self.behind(items.all, identity) }

    /// The same, of items in the order they're drawn. Nothing for an item that isn't among them, or is nowhere.
    static func behind(_ items: [Item], _ identity: Identity) -> [Item] {
        var found: Item?
        for item in items where found == nil { item.visit { if $0.identity == identity, found == nil { found = $0 } } }
        guard let area = found?.area else { return [] }
        return Self.items(items, before: identity).filter { $0.reaches(into: area) }
    }

    /// What's drawn before an item, as a renderer draws one after another, those behind first: every item before it,
    /// and of each item holding it, what it holds before it, its mask whole.
    static func items(_ items: [Item], before identity: Identity) -> [Item] {
        var kept: [Item] = []
        for item in items {
            if item.identity == identity { return kept }
            guard item.contains(where: { $0.identity == identity }) else {
                kept.append(item)
                continue
            }
            switch item {
            case .masked(let masked):
                kept.append(
                    .masked(
                        Masked(
                            identity: masked.identity, own: Self.items(masked.own.all, before: identity),
                            through: masked.through.all, placement: masked.placement, opacity: masked.opacity)))
            case .filtered(let filtered):
                kept.append(
                    .filtered(
                        Filtered(
                            identity: filtered.identity, own: Self.items(filtered.own.all, before: identity),
                            placement: filtered.placement, opacity: filtered.opacity, filter: filtered.filter)))
            case .rectangle, .text, .path: break
            }
            return kept
        }
        return kept
    }

    /// The smallest rectangle, in the scene's points, that holds everything the items draw, turned as they are:
    /// how far a renderer needs to look for them. Lines and shapes by the points their paths pass through and bend
    /// towards, with a line's width; none when there's nothing.
    public static func bounds(of items: Items) -> Rect? { bounds(of: items.all) }
    public static func bounds(of items: [Item]) -> Rect? {
        var (left, top, right, bottom) = (Double.infinity, Double.infinity, -Double.infinity, -Double.infinity)
        func include(_ point: Point) {
            (left, right, top, bottom) = (
                min(left, point.x), max(right, point.x), min(top, point.y), max(bottom, point.y)
            )
        }
        func include(center: Point, size: Size, rotation: Angle) {
            let (w, h) = (size.width.points / 2, size.height.points / 2)
            for (x, y) in [(-w, -h), (w, -h), (w, h), (-w, h)] {
                include(
                    Point(
                        x: center.x + rotation.cosine * x - rotation.sine * y,
                        y: center.y + rotation.sine * x + rotation.cosine * y))
            }
        }
        func include(_ point: Point, width: Double) {
            include(Point(x: point.x - width / 2, y: point.y - width / 2))
            include(Point(x: point.x + width / 2, y: point.y + width / 2))
        }
        func include(_ path: Layer.Path, width: Double) {
            include(path.start, width: width)
            for segment in path.segments {
                switch segment {
                case .move(let to), .line(let to): include(to, width: width)
                case .quadratic(let control, let to):
                    include(control, width: width)
                    include(to, width: width)
                case .cubic(let control1, let control2, let to):
                    include(control1, width: width)
                    include(control2, width: width)
                    include(to, width: width)
                case .close: break
                }
            }
        }
        func include(_ item: Item) {
            switch item {
            case .rectangle(let rectangle):
                let edge = rectangle.stroke?.width.points ?? 0
                let size = Size(
                    width: Distance(clamping: rectangle.size.width.points + edge),
                    height: Distance(clamping: rectangle.size.height.points + edge))
                include(center: rectangle.center, size: size, rotation: rectangle.rotation)
            case .text(let text): include(center: text.center, size: text.size, rotation: text.rotation)
            case .path(let painted):
                include(painted.path, width: painted.stroke?.width.points ?? 0)
            case .masked, .filtered: break
            }
        }
        for item in items { item.visit(include) }
        guard right >= left, bottom >= top else { return nil }
        return Rect(
            origin: Point(x: left, y: top),
            size: Size(width: Distance(clamping: right - left), height: Distance(clamping: bottom - top)))
    }

    /// A rectangle, in the scene's points, that nothing the items draw is outside of: their blurs and shadows, their
    /// strokes' corners, and letters that reach out of their line too. Never too small, though it can be bigger than
    /// what shows; none when nothing does.
    public static func reach(of items: Items) -> Rect? { reach(of: items.all) }
    public static func reach(of items: [Item]) -> Rect? {
        var all: Rect?
        for item in items {
            let own: Rect? =
                switch item {
                case .rectangle(let rectangle): bounds(of: [item])?.grown(by: rectangle.stroke?.width.points ?? 0)
                case .path(let painted): bounds(of: [item])?.grown(by: painted.stroke?.width.points ?? 0)
                case .text(let text): bounds(of: [item])?.grown(by: text.size.height.points / 2)
                case .masked(let masked):
                    reach(of: masked.items.all).flatMap { items in reach(of: masked.mask.all).flatMap(items.shared) }
                case .filtered(let filtered):
                    switch filtered.filter {
                    case .blur(let radius): reach(of: filtered.items)?.grown(by: 3 * radius.points)
                    case .shadow(_, let radius, let offset):
                        reach(of: filtered.items).map {
                            $0.joined($0.grown(by: 3 * radius.points).moved(x: offset.x, y: offset.y))
                        }
                    case .glass(let look): area(of: filtered, look)
                    case .whole: reach(of: filtered.items)
                    }
                }
            guard let own else { continue }
            all = all?.joined(own) ?? own
        }
        return all
    }

    /// Every item it shows, each followed by the items it holds, those behind first.
    public func visit(_ body: (Item) -> Void) {
        for item in items.all { item.visit(body) }
    }

    /// Every item it shows in a list, for what keeps them: to only go through them, `visit` makes none.
    public var everyItem: [Item] {
        var every: [Item] = []
        visit { every.append($0) }
        return every
    }

    /// Items showing only where the mask's items are opaque, and as opaque as they are.
    public struct Masked: Hashable, Sendable {
        public let identity: Identity
        /// What it holds and what it shows through, each as it is by itself, in the masked thing's own space; and
        /// where that is in the scene and how opaque what it holds is.
        public let own: Items
        public let through: Items
        public let placement: Placement
        public let opacity: Opacity

        init(identity: Identity, own: [Item], through: [Item], placement: Placement, opacity: Opacity) {
            (self.identity, self.own, self.through) = (identity, Items(own), Items(through))
            (self.placement, self.opacity) = (placement, opacity)
        }

        /// What it holds where it is in the scene, and its mask there: the mask as opaque as it is by itself, since
        /// that's all it shows through.
        public var items: Items { Items(own.all.map { $0.placed(by: placement, opacity) }) }
        public var mask: Items { Items(through.all.map { $0.placed(by: placement, .solid) }) }
    }

    /// A picture where it's drawn in the scene, and how far it's turned around its middle.
    public struct Image: Hashable, Sendable {
        /// An image's, or a video's at a moment of its clip.
        public enum Content: Hashable, Sendable {
            case image(ImageAsset)
            case video(VideoAsset, at: Moment)
        }

        public let content: Content
        public let center: Point
        public let size: Size
        public let rotation: Angle

        /// The same picture somewhere else, a video's at its clip's start: the shape of what it's in doesn't change as it
        /// plays.
        package func placed(at center: Point) -> Image {
            let still: Content = if case .video(let asset, _) = content { .video(asset, at: .start) } else { content }
            return Image(content: still, center: center, size: size, rotation: rotation)
        }
    }

    /// A path painted, where it is in the scene.
    /// Where a thing's own space is in the scene: its origin there, and how much it's scaled and turned. What changes
    /// when a thing only moves: what it is, in its own space, stays.
    public struct Placement: Hashable, Sendable {
        public let origin: Point
        public let scale: Double
        public let rotation: Angle

        public init(origin: Point, scale: Double, rotation: Angle) {
            (self.origin, self.scale, self.rotation) = (origin, scale, rotation)
        }

        /// A thing's own space where it is: the scene's.
        public static var none: Self { Placement(origin: .zero, scale: 1, rotation: .zero) }

        /// Where a point of the thing's own space is in the scene.
        public func point(_ own: Point) -> Point {
            let (x, y) = (scale * own.x, scale * own.y)
            return Point(
                x: origin.x + rotation.cosine * x - rotation.sine * y,
                y: origin.y + rotation.sine * x + rotation.cosine * y)
        }
    }

    public struct PaintedPath: Hashable, Sendable {
        public let identity: Identity
        /// The path as it is by itself, in its own space, and where that is in the scene. What it is and where it is
        /// are apart: a thing that only moves keeps its path, and what keeps what it drew of it only moves that.
        public let own: Layer.Path
        public let placement: Placement
        public let paint: Paint
        /// How its edge is drawn; none when it's filled.
        public let stroke: Stroke?
        public let opacity: Opacity

        /// The path where it is in the scene: worked out when it's asked for, so not for what never asks.
        public var path: Layer.Path { placement == .none ? own : own.map(placement.point) }

        /// The path as far as it's drawn: all of it, or the part of its edge that shows, cut where its length was measured
        /// for its arrowheads.
        package var shown: Layer.Path {
            guard let stroke, stroke.from != 0 || stroke.to != 1 else { return path }
            return path.trimmed(from: stroke.from, to: stroke.to) ?? path
        }
    }

    /// A line of text.
    public struct Text: Hashable, Sendable {
        public let identity: Identity
        public let string: String
        /// Its font at the text's own size, as it was declared and measured: an output sets the text at this size
        /// and draws it `scale` times as big, so a scaled element's text is spaced as it is unscaled.
        public let font: Font
        /// How much bigger it's drawn than its font's own size: every scale it's held in.
        public let scale: Double
        public let color: Color
        /// The middle of the line, which is as big as `size`: in the scene, the scale included.
        public let center: Point
        public let size: Size
        /// How far down it its baseline is, from its top: where the engine that measured it sets its letters.
        public let baseline: Distance
        /// How far it's turned around its middle.
        public let rotation: Angle
        public let opacity: Opacity
    }

    /// The space a layer's values are in: where its origin is in the scene, how much it's scaled and turned, how
    /// opaque. A layer's own space is its holder's moved to its frame's top left, scaled and turned around its anchor.
    struct Space {
        let origin: Point
        let scale: Scale
        let rotation: Angle
        let opacity: Opacity

        static var scene: Self { Space(origin: .zero, scale: .none, rotation: .zero, opacity: .solid) }

        func point(_ local: Point) -> Point {
            let (x, y) = (scale.factor * local.x, scale.factor * local.y)
            return Point(
                x: origin.x + rotation.cosine * x - rotation.sine * y,
                y: origin.y + rotation.sine * x + rotation.cosine * y)
        }

        /// The space of a layer in this one: its anchor at a point, turned and scaled around it, as opaque as it is.
        func inside(
            at position: Point, anchor: Point, scale layerScale: Scale, rotation layerRotation: Angle,
            opacity layerOpacity: Opacity
        ) -> Space {
            let turned = Angle.radians(rotation.radians + layerRotation.radians)
            let (x, y) = (-layerScale.factor * anchor.x, -layerScale.factor * anchor.y)
            let corner = Point(
                x: position.x + layerRotation.cosine * x - layerRotation.sine * y,
                y: position.y + layerRotation.sine * x + layerRotation.cosine * y)
            return Space(
                origin: point(corner), scale: scale * layerScale, rotation: turned, opacity: opacity * layerOpacity)
        }
    }

    /// Layers' items at a moment of their own time, which is a moment of the scene's.
    static func items(
        _ layers: [Layer], at moment: Moment, scene: Moment, _ evaluation: inout Evaluation, in space: Space
    ) -> [Item] {
        var items: [Item] = []
        items.reserveCapacity(layers.count)
        var none: Memory?
        add(layers, at: moment, scene: scene, &evaluation, in: space, to: &items, &none, isStill: false)
        return items
    }

    /// The same for the layers a scene holds itself, with what's remembered of the last picture: a layer that's what
    /// it was then, held by layers that hold it as they did, is the items it was.
    static func items(
        _ layers: [Layer], at moment: Moment, _ evaluation: inout Evaluation, remembering memory: inout Memory
    ) -> [Item] {
        var items: [Item] = []
        items.reserveCapacity(memory.last.count)
        var remembered: Memory? = consume memory
        add(layers, at: moment, scene: moment, &evaluation, in: .scene, to: &items, &remembered, isStill: true)
        memory = remembered!
        return items
    }

    /// The same, after the items already there: one list for all the layers a list of them holds, however deep.
    private static func add(
        _ layers: [Layer], at holder: Moment, scene: Moment, _ evaluation: inout Evaluation, in space: Space,
        to items: inout [Item], _ memory: inout Memory?, isStill: Bool
    ) {
        for layer in layers where !evaluation.covered.holds(layer.key, at: scene) {
            let start = items.count
            // What it was in the last picture, where nothing of it or of what holds it has changed since.
            if isStill, let was = memory?.same(layer) {
                items.append(contentsOf: was)
                memory?.made[layer.key] = start..<items.count
                continue
            }
            // Everything it is and holds is at its own moment; while it isn't showing, there's nothing.
            if let moment = layer.moment(at: holder, evaluation.inputs) {
                add(
                    layer, filtered: layer.filters.count, at: moment, scene: scene, &evaluation, in: space, to: &items,
                    &memory, isStill: isStill)
            }
            memory?.made[layer.key] = start..<items.count
        }
    }

    /// What a layer that's drawn itself is, in its own space: its text's pieces, its line, or each coat of its shape,
    /// as they'd be with nothing moving, turning, scaling or fading it. None of it depends on where it is.
    private static func own(_ layer: Layer, at moment: Moment, scene: Moment, _ evaluation: inout Evaluation) -> [Item]
    {
        let inputs = evaluation.inputs
        func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
        let inner = Space.scene
        let (scale, opacity, rotation) = (inner.scale, inner.opacity, inner.rotation)
        let size = value(layer.size)
        var items: [Item] = []
        /// A paint where it is in the scene: a gradient across a rectangle of this space, and a picture over another.
        func painted(_ paint: Blink.Paint, across frame: Rect, over drawn: Rect) -> Paint {
            switch paint {
            case .color(let color): return .color(value(color))
            case .gradient(let gradient):
                return .gradient(
                    Gradient(
                        stops: gradient.stops.map { Gradient.Stop(color: value($0.color), location: $0.location) },
                        start: inner.point(frame.point(at: gradient.start)),
                        end: inner.point(frame.point(at: gradient.end))))
            case .picture(let picture):
                let place = picture.place(over: drawn)
                let content: Image.Content =
                    switch picture.source {
                    case .image(let asset): .image(asset)
                    case .video(let asset): .video(asset, at: asset.showing(at: moment))
                    }
                return .picture(
                    Image(
                        content: content, center: inner.point(place.point(at: .center)),
                        size: place.size.scaled(scale), rotation: rotation))
            }
        }
        switch layer.content {
        case .text(let text):
            // Each piece on its own, known by its place among the text's pieces.
            let color = value(text.color)
            let (pieces, count) = (text.pieces, text.revealedPieces)
            let shown = text.reveal.map { value($0.fraction) }
            let start = text.path.map { value($0.start) } ?? 0
            guard color.alpha != .unseen else { return items }
            for piece in pieces {
                let revealed = shown.map { Layer.Text.opacity(ofPieceAt: piece.place, of: count, showing: $0) }
                guard revealed != .unseen, let placed = text.placed(piece, startingAt: start) else { continue }
                items.append(
                    .text(
                        Text(
                            identity: piece.steps.reduce(layer.identity) { $0.appending($1) }, string: piece.string,
                            font: text.font, scale: scale.factor, color: color, center: inner.point(placed.center),
                            size: piece.size.scaled(scale),
                            baseline: piece.baseline.scaled(scale),
                            rotation: .radians(rotation.radians + placed.rotation.radians),
                            opacity: revealed.map { opacity * $0 } ?? opacity)))
            }
        case .line(let line):
            let drawing = line.drawing(at: moment, scene: scene, in: &evaluation)
            let paint = painted(line.coat.paint, across: drawing.area, over: drawing.area)
            guard !paint.isClear else { return items }
            func path(_ path: Layer.Path, stroke: Stroke?, coat: Int) -> Item {
                .path(
                    PaintedPath(
                        identity: Layer.Shape.identity(layer.identity, coat: coat), own: path, placement: .none,
                        paint: paint, stroke: stroke, opacity: opacity))
            }
            let edge = line.coat.stroke.map {
                Stroke(width: value($0.width).scaled(scale), cap: $0.cap, from: drawing.from, to: drawing.to)
            }
            // As a shape's edge: while none of it shows it isn't there. An arrowhead longer than what shows still is.
            if edge?.shows ?? true { items.append(path(drawing.path, stroke: edge, coat: 0)) }
            if let heads = drawing.heads { items.append(path(heads, stroke: nil, coat: 1)) }
        case .shape(let shape):
            let geometry = shape.geometry(at: moment, inputs, in: size)
            for (index, coat) in shape.coats.enumerated() {
                let identity = Layer.Shape.identity(layer.identity, coat: index)
                func clamped(_ fraction: Double) -> Double { fraction.isFinite ? min(1, max(0, fraction)) : 0 }
                let stroke = coat.stroke.map { stroke in
                    let (a, b) = (clamped(value(stroke.trim.from)), clamped(value(stroke.trim.to)))
                    return Stroke(
                        width: value(stroke.width).scaled(scale), cap: stroke.cap, from: min(a, b), to: max(a, b))
                }
                let frame = Rect(origin: .zero, size: size)
                let paint = painted(
                    coat.paint, across: frame,
                    over: frame.outset(coat.stroke.map { value($0.width).points / 2 } ?? 0))
                guard !paint.isClear, stroke?.shows ?? true else { continue }
                // A rounded rectangle is a box, which every output draws as one, unless only part of its edge shows.
                if case .rect(let origin, let size, let radius) = geometry,
                    stroke.map({ $0.from == 0 && $0.to == 1 }) ?? true
                {
                    let middle = Point(x: origin.x + size.width.points / 2, y: origin.y + size.height.points / 2)
                    items.append(
                        .rectangle(
                            Rectangle(
                                identity: identity, center: inner.point(middle), size: size.scaled(scale),
                                rotation: rotation, radius: radius.scaled(scale), paint: paint, stroke: stroke,
                                opacity: opacity, scale: 1)))
                    continue
                }
                items.append(
                    .path(
                        PaintedPath(
                            identity: identity, own: Layer.Path(geometry.path(in: size)), placement: .none,
                            paint: paint, stroke: stroke, opacity: opacity)))
            }
        case .group, .masked: break
        }
        return items
    }

    /// A layer's items with only the first so many of its filters on them, at its own moment.
    private static func add(
        _ layer: Layer, filtered filters: Int, at moment: Moment, scene: Moment, _ evaluation: inout Evaluation,
        in space: Space, by itself: Space? = nil, to items: inout [Item], _ memory: inout Memory?, isStill: Bool
    ) {
        let inputs = evaluation.inputs
        func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
        // Where its own space is: worked out from where it is in what holds it, or given, when what's wanted is the
        // layer by itself for something that holds it apart from where it is.
        let inner =
            itself
            ?? space.inside(
                at: layer.position.value(own: moment, scene: scene, in: &evaluation),
                anchor: layer.anchor.value(own: moment, scene: scene, in: &evaluation),
                scale: value(layer.scale), rotation: value(layer.rotation), opacity: value(layer.opacity))
        // What can't be seen, faded out or scaled to nothing, isn't in the picture, nor anything it holds: an output draws
        // and keeps only what is. What's placed by it finds it in the scene's space all the same.
        guard inner.opacity != .unseen, inner.scale.factor > 0 else { return }
        // Its last filter is on the picture of all it is with the filters before it.
        if filters > 0 {
            let filter = layer.filters[filters - 1]
            // In the space its picture is drawn in: the picture is already as scaled and turned as the layer is, so
            // a filter given after them, as SwiftUI's, is as big and as turned as the space holding the layer makes
            // it; one given before them is the layer's own, wrapped in a group whose scale and turn hold it.
            let (scale, turn) = (space.scale, space.rotation)
            let resolved: Filter =
                switch filter {
                case .blur(let radius): .blur(radius: value(radius).scaled(scale))
                case .shadow(let color, let radius, let offset):
                    .shadow(
                        color: value(color), radius: value(radius).scaled(scale),
                        offset: Point(
                            x: (turn.cosine * offset.x - turn.sine * offset.y) * scale.factor,
                            y: (turn.sine * offset.x + turn.cosine * offset.y) * scale.factor))
                case .glass(let glass):
                    .glass(Glass(variant: glass.variant, tint: glass.tint.map(value), scale: scale.factor))
                case .whole: .whole
                }
            var held: [Item] = []
            // What a filter holds is a list of its own: remembered with the layer, not by itself. And it's the layer by
            // itself, in its own space: where that is, is the filtered thing's to say.
            var none: Memory?
            add(
                layer, filtered: filters - 1, at: moment, scene: scene, &evaluation, in: space, by: .scene, to: &held,
                &none, isStill: false)
            guard !held.isEmpty else { return }
            items.append(
                .filtered(
                    Filtered(
                        identity: layer.identity.appending(.filter(filters - 1)), own: held,
                        placement: Placement(origin: inner.origin, scale: inner.scale.factor, rotation: inner.rotation),
                        opacity: inner.opacity, filter: resolved)))
            return
        }
        switch layer.content {
        case .text, .line, .shape:
            // What it is, is its own: worked out in its own space, and kept while nothing of it changes. Where it is,
            // is its holder's: all that's done for a thing that only moves.
            let own = memory?.content(of: layer) ?? Self.own(layer, at: moment, scene: scene, &evaluation)
            memory?.keep(own, of: layer)
            for item in own { items.append(item.placed(in: inner)) }
        case .group(let layers):
            // What it holds is where it was only while the group holds it as it did.
            let holdsStill = isStill && (memory?.holdsStill(layer) ?? false)
            add(layers, at: moment, scene: scene, &evaluation, in: inner, to: &items, &memory, isStill: holdsStill)
        case .masked(let layers, let mask):
            // What it holds and its mask by themselves, in its own space: where that is, is the masked thing's to say.
            // The mask's own opacity is all it shows through: what it's over is as opaque as it is already.
            let seen = Self.items(layers, at: moment, scene: scene, &evaluation, in: .scene)
            guard !seen.isEmpty else { return }
            let through = Self.items(mask, at: moment, scene: scene, &evaluation, in: .scene)
            guard !through.isEmpty else { return }
            items.append(
                .masked(
                    Masked(
                        identity: layer.identity, own: seen, through: through,
                        placement: Placement(origin: inner.origin, scale: inner.scale.factor, rotation: inner.rotation),
                        opacity: inner.opacity)))
        }
    }
}

extension Picture.Item {
    /// A thing that's drawn itself, given in its own space, where a space puts it: moved, scaled and turned as that is,
    /// and as opaque. What holds other things is placed by placing them.
    func placed(in space: Picture.Space) -> Picture.Item {
        func turned(_ own: Angle) -> Angle { .radians(space.rotation.radians + own.radians) }
        /// Where a thing's own space is in the scene, when it was somewhere in this space.
        func within(_ own: Picture.Placement) -> Picture.Placement {
            Picture.Placement(
                origin: space.point(own.origin), scale: space.scale.factor * own.scale, rotation: turned(own.rotation))
        }
        func placed(_ stroke: Picture.Stroke?) -> Picture.Stroke? {
            stroke.map { Picture.Stroke(width: $0.width.scaled(space.scale), cap: $0.cap, from: $0.from, to: $0.to) }
        }
        func placed(_ paint: Picture.Paint) -> Picture.Paint {
            switch paint {
            case .color: paint
            case .gradient(let gradient):
                .gradient(
                    Picture.Gradient(
                        stops: gradient.stops, start: space.point(gradient.start), end: space.point(gradient.end)))
            case .picture(let image):
                .picture(
                    Picture.Image(
                        content: image.content, center: space.point(image.center),
                        size: image.size.scaled(space.scale), rotation: turned(image.rotation)))
            }
        }
        switch self {
        case .rectangle(let box):
            return .rectangle(
                Picture.Rectangle(
                    identity: box.identity, center: space.point(box.center), size: box.size.scaled(space.scale),
                    rotation: turned(box.rotation), radius: box.radius.scaled(space.scale), paint: placed(box.paint),
                    stroke: placed(box.stroke), opacity: space.opacity * box.opacity,
                    scale: space.scale.factor * box.scale))
        case .text(let text):
            return .text(
                Picture.Text(
                    identity: text.identity, string: text.string, font: text.font,
                    scale: space.scale.factor * text.scale, color: text.color, center: space.point(text.center),
                    size: text.size.scaled(space.scale), baseline: text.baseline.scaled(space.scale),
                    rotation: turned(text.rotation), opacity: space.opacity * text.opacity))
        case .path(let path):
            return .path(
                Picture.PaintedPath(
                    identity: path.identity, own: path.own, placement: within(path.placement),
                    paint: placed(path.paint), stroke: placed(path.stroke), opacity: space.opacity * path.opacity))
        case .masked(let masked):
            return .masked(
                Picture.Masked(
                    identity: masked.identity, own: masked.own.all, through: masked.through.all,
                    placement: within(masked.placement), opacity: space.opacity * masked.opacity))
        case .filtered(let filtered):
            // Its filter is as big as the scene makes it already.
            return .filtered(
                Picture.Filtered(
                    identity: filtered.identity, own: filtered.own.all, placement: within(filtered.placement),
                    opacity: space.opacity * filtered.opacity, filter: filtered.filter))
        }
    }

    /// The same, by where a thing that holds it is and how opaque that is.
    func placed(by placement: Picture.Placement, _ opacity: Opacity) -> Picture.Item {
        placed(
            in: Picture.Space(
                origin: placement.origin, scale: Scale(clamping: placement.scale), rotation: placement.rotation,
                opacity: opacity))
    }

    /// Where it is, for a thing that's drawn itself: a path's own space, or the centre of a box or of text with how
    /// much it's scaled and turned.
    public var placement: Picture.Placement? {
        switch self {
        case .path(let path): path.placement
        case .rectangle(let box): Picture.Placement(origin: box.center, scale: box.scale, rotation: box.rotation)
        case .text(let text): Picture.Placement(origin: text.center, scale: text.scale, rotation: text.rotation)
        case .masked(let masked): masked.placement
        case .filtered(let filtered): filtered.placement
        }
    }

    /// Whether it's the drawing another was, somewhere else: the same thing by itself, painted the same, with only
    /// where it is, how big, how turned and how opaque differing.
    func isOnlyMoved(from was: Picture.Item) -> Bool {
        func near(_ one: Double, _ other: Double) -> Bool { abs(one - other) <= 1e-9 * max(1, abs(one), abs(other)) }
        func same(_ was: Picture.Stroke?, _ wasScale: Double, _ now: Picture.Stroke?, _ scale: Double) -> Bool {
            guard let was, let now else { return was == nil && now == nil }
            return was.cap == now.cap && was.from == now.from && was.to == now.to
                && near(was.width.points * scale, now.width.points * wasScale)
        }
        switch (was, self) {
        case (.path(let was), .path(let now)):
            return was.own == now.own && was.paint == now.paint
                && same(was.stroke, was.placement.scale, now.stroke, now.placement.scale)
        case (.rectangle(let was), .rectangle(let now)):
            return was.paint == now.paint && was.scale > 0 && now.scale > 0
                && near(was.size.width.points * now.scale, now.size.width.points * was.scale)
                && near(was.size.height.points * now.scale, now.size.height.points * was.scale)
                && near(was.radius.points * now.scale, now.radius.points * was.scale)
                && same(was.stroke, was.scale, now.stroke, now.scale)
        case (.text(let was), .text(let now)):
            return was.string == now.string && was.font == now.font && was.color == now.color
        case (.masked(let was), .masked(let now)): return was.own == now.own && was.through == now.through
        case (.filtered(let was), .filtered(let now)): return was.own == now.own && was.filter == now.filter
        default: return false
        }
    }
}

extension Composition {
    /// Every layer, those inside others too, each followed by the layers it holds.
    public func visitLayers(_ body: (Layer) -> Void) {
        for layer in layers { layer.visit(body) }
    }

    /// The video files the scene plays, each once.
    public var videos: Set<VideoAsset> {
        var videos: Set<VideoAsset> = []
        visitPictures { if case .video(let asset) = $0 { videos.insert(asset) } }
        return videos
    }

    /// The picture files the scene draws, each once.
    public var images: Set<ImageAsset> {
        var images: Set<ImageAsset> = []
        visitPictures { if case .image(let asset) = $0 { images.insert(asset) } }
        return images
    }

    /// Every picture something's painted with.
    private func visitPictures(_ body: (PicturePaint.Source) -> Void) {
        visitLayers { layer in
            for coat in layer.coats {
                if case .picture(let picture) = coat.paint { body(picture.source) }
            }
        }
    }

    /// The typefaces of our own the scene's text is in, each once: what an output has to have before it draws.
    public var typefaces: Set<Typeface> {
        var typefaces: Set<Typeface> = []
        visitLayers {
            if case .text(let text) = $0.content, case .typeface(let face) = text.font.face { typefaces.insert(face) }
        }
        return typefaces
    }
}

extension Layer.Path {
    /// A path element's geometry as it is, in its own view box.
    public init(_ path: Blink.Path) { self.init(start: path.start, segments: path.segments) }
}

extension Rect {
    /// The same reaching this much further on every side.
    package func outset(_ by: Double) -> Rect {
        by == 0
            ? self
            : Rect(
                origin: Point(x: origin.x - by, y: origin.y - by),
                size: Size(
                    width: Distance(clamping: size.width.points + 2 * by),
                    height: Distance(clamping: size.height.points + 2 * by)))
    }
}

extension PicturePaint {
    /// Where it is over a rectangle: covering it or fitted into it, in its middle.
    package func place(over area: Rect) -> Rect {
        let place = place(in: area.size)
        return Rect(
            origin: Point(x: area.origin.x + place.origin.x, y: area.origin.y + place.origin.y), size: place.size)
    }
}
