import BlinkLayout

/// A scene with a video in it, for a page: SVG has no video every browser draws in its place, so what's behind the video
/// is one drawing, the video the page's own, and what's before it another, all of one size.
///
/// The page's scrolling moves the video, as it moves everything; the video plays by itself meanwhile, looping and
/// silent, as a browser lets a video start on its own. What its element says of its time beyond when it's there, as its
/// rate, isn't followed.
extension SVGRenderer.Drawing {
    /// What a page holds for a scene, from the back: a part of its drawing, or a video.
    enum Piece {
        case drawn(String)
        case video(String)
        /// A shape that moves, as a drawing of its own, and the keyframes it moves by.
        case moving(String, keyframes: [String])
        /// A drawing of its own, which a page that's scrolled has only while it can be seen.
        case shown(String)

        /// Whether it's apart from what's drawn together.
        var isApart: Bool {
            switch self {
            case .moving, .shown: true
            case .drawn, .video: false
            }
        }
    }

    /// Stops the drawing when a video is somewhere a page can't show it.
    func checkVideos() {
        guard scrolling != nil else {
            preconditionFailure(
                "BlinkWeb draws a video in a scene that follows a page's scrolling, not in one by itself")
        }
        for backdrop in backdrops.values {
            for copied in backdrop.levels.flatMap(\.copied) where copied.contains(where: Self.isVideo) {
                preconditionFailure(
                    "\(copied.identity): glass over a video can't be drawn in a page: it can't copy a video")
            }
        }
    }

    /// Whether a layer is itself painted with a video.
    private static func isVideo(_ layer: Layer) -> Bool {
        guard case .shape(let shape) = layer.content else { return false }
        return shape.coats.contains { video(of: $0) != nil }
    }
    private static func video(of coat: Drawn.Coat) -> VideoAsset? {
        if case .picture(let picture) = coat.paint, case .video(let asset) = picture.source { asset } else { nil }
    }

    /// Layers in pieces, cut where a video is.
    func pieces(of layers: [Layer], timing: Timing) -> [Piece] {
        Self.joined(
            layers.flatMap { layer in
                layer.contains(where: Self.isVideo)
                    ? pieces(of: layer, in: timing) : [.drawn(self.layer(layer, timing: timing))]
            })
    }

    /// A layer that holds a video: every piece of it moved, shown and faded as the layer is.
    private func pieces(of layer: Layer, in holder: Timing) -> [Piece] {
        func can(_ isFine: Bool, _ what: String) {
            precondition(isFine, "\(layer.identity): \(what) can't be drawn in a page")
        }
        can(layer.filters.isEmpty, "a video that's blurred, shadowed or glass")
        let life = lives(of: [layer])
        let timing = layer.own(holder)
        let shows = [there(during: life)].filter { !$0.isEmpty }
        let held: [Piece]
        switch layer.content {
        case .group(let layers): held = pieces(of: layers, timing: timing)
        case .shape(let shape):
            held = shape.coats.enumerated().map { index, coat in
                let identity = Layer.Shape.identity(layer.identity, coat: index)
                guard let video = Self.video(of: coat), case .picture(let picture) = coat.paint else {
                    return .drawn(self.shape(shape, coat, identity: identity, size: layer.size, timing: timing))
                }
                can(coat.stroke == nil, "an edge painted with a video")
                return .video(self.video(video, picture, in: shape, coat, size: layer.size, timing: timing))
            }
        case .masked:
            can(false, "a video in a mask")
            held = []
        case .text, .line: held = []
        }
        let opacity = collapsed(keys(layer.opacity, timing: timing).map { Format.number($0.value) })
        can(opacity.values == ["1"] || held.count == 1, "a video that fades together with what's before or behind it")
        let moves = moves(of: layer, timing: timing)
        return held.map { piece in
            switch piece {
            case .drawn(let drawn):
                .drawn(
                    placed(
                        shows.reversed().reduce(drawn) { SVGRenderer.element("g", $1, holding: $0) }, by: moves,
                        opacity: opacity))
            case .video(let video):
                .video(
                    box(
                        "opacity", opacity, none: "1",
                        holding: box(moves, holding: shows.reversed().reduce(video) { box($1, holding: $0) })))
            case .moving, .shown: piece
            }
        }
    }

    /// A video in a shape's frame, all of it or cut to the shape.
    private func video(
        _ asset: VideoAsset, _ picture: PicturePaint, in shape: Layer.Shape, _ coat: Drawn.Coat,
        size: Animated<Size>, timing: Timing
    ) -> String {
        let (width, height) = asset.pixels
        let video =
            "<video\(asset.preferred.isEmpty ? " src=\"\(Format.reference(asset))\"" : "") "
            + "muted autoplay loop playsinline style=\"\(Self.corner);width:\(width)px;height:\(height)px;"
            + "max-width:none\">\(Self.sources(of: asset))</video>"
        let place = placement(of: picture, over: area(of: coat, in: size, timing: timing).drawn)
        let placed = box([("translate", place.move), ("scale", place.scale)], holding: video)
        guard whole(shape.outline, coat, size: size) == nil else { return placed }
        let paths = paths(shape, size: size, timing: timing).map { path in
            "path('\(Format.path(path).replacing(",", with: " "))')"
        }
        return box("clip-path", collapsed(paths), none: "none", holding: placed)
    }

    /// A video's files when it has more than one, for a browser to play the first it can; its own, the last, whatever the
    /// browser says of it.
    private static func sources(of asset: VideoAsset) -> String {
        guard !asset.preferred.isEmpty else { return "" }
        return asset.preferred.map { file in
            let kind = Format.kind(of: file.container)
            let codec = file.codec.map { "; codecs=&quot;\($0)&quot;" } ?? ""
            return "<source src=\"\(Format.reference(file.file, kind: kind))\" type=\"\(kind)\(codec)\">"
        }.joined() + "<source src=\"\(Format.reference(asset))\">"
    }

    // MARK: Boxes

    /// In the corner of what holds it, as a group is in SVG.
    private static let corner = "position:absolute;left:0;top:0;transform-origin:0 0"
    /// A box there. It clips nothing, but has the scene's size: Safari misses parts of what's in a box without one as the
    /// box fades.
    private static let boxed = corner + ";width:100%;height:100%"

    /// What a page holds, moved as a layer is: at once when nothing moves, a box for each move when something does.
    private func box(_ moves: [Move], holding content: String) -> String {
        let courses = moves.map { course("transform", as: $0.type, $0.keys) }
        guard courses.contains(where: { $0.steps.count > 1 }) else {
            let still = courses.map { $0.value($0.steps[0].value, on: "div") }.joined(separator: " ")
            return still.isEmpty ? content : "<div style=\"\(Self.boxed);transform:\(still)\">\(content)</div>"
        }
        return courses.reversed().reduce(content) { box($1, holding: $0) }
    }
    private func box(_ name: String, _ keys: Keys<String>, none: String, holding content: String) -> String {
        keys.values == [none] ? content : box(course(name, keys), holding: content)
    }
    /// What shows and hides it.
    private func box(_ attributes: [SVGRenderer.Attribute], holding content: String) -> String {
        attributes.reduce(content) { content, attribute in
            guard case .scrolled(let course, _) = attribute.animation else { return content }
            return box(course, holding: content)
        }
    }
    private func box(_ course: CSSCourse, holding content: String) -> String {
        guard let scrolling, course.steps.count > 1 else {
            return
                "<div style=\"\(Self.boxed);\(course.name):\(course.value(course.steps[0].value, on: "div"))\">\(content)</div>"
        }
        return "<div class=\"\(scrolling.className)\" "
            + "style=\"\(Self.boxed);animation-name:\(scrolling.name(of: course, on: "div"))\">\(content)</div>"
    }
    private func course(
        _ name: String, as transform: String? = nil, _ keys: Keys<String>
    ) -> CSSCourse {
        CSSCourse(name, transform: transform, keys, length: length, layer: layer)
    }

    // MARK: The page

    /// The scene's pieces over each other, as wide as what holds them unless the page says otherwise by the class
    /// `blink-scene`. Nothing shows outside the scene's box, unless the page says how far past each side it may, by
    /// `--blink-past-top`, `-right`, `-bottom` and `-left` on the scene, each a length: then it shows that far and no
    /// further, so
    /// the browser never holds more of a drawing than that, however big what's drawn is. The pieces are in a box
    /// that clips there, and in it a box that's the scene's again, where each sits as it would with none. A drawing
    /// doesn't clip at its own edge, as that box does it for all of them. A video's box is the scene's size in points, scaled to how wide the scene is, so what moves in it
    /// moves as in the drawings. A loop rests out of sight. What plays once doesn't: browsers differ in whether its
    /// time goes on meanwhile.
    /// The box all the pieces are in is hidden while nothing of the scene shows, as one drawing is: `there` is when.
    func page(_ pieces: [Piece], definitions: String, there: [(Moment, String)]) -> String {
        let f = { Format.number($0) }
        let (width, height) = (f(scene.size.width.points), f(scene.size.height.points))
        var known: Set<String> = []
        let keyframes = pieces.flatMap { piece in
            if case .moving(_, let keyframes) = piece { keyframes } else { [String]() }
        }.filter { known.insert($0).inserted }
        // Where it's scrolled to, for the script that has only what's seen in the page.
        let isParted = pieces.contains { if case .shown = $0 { true } else { false } }
        let (followed, following, rule) =
            if isParted, let scrolling {
                (" \(scrolling.className)", "animation-name:blink-at;", CSSCourse.atRule)
            } else {
                ("", "", "")
            }
        let past = { (side: String) in "var(--blink-past-\(side),0px)" }
        let sides = ["top", "right", "bottom", "left"]
        let style =
            "<style>\(rule)\(sides.map { "@property --blink-past-\($0){syntax:\"<length>\";inherits:true;initial-value:0px}" }.joined())"
            + ":where(.blink-scene){width:100%}"
            + ".blink-shown{position:absolute;inset:\(sides.map { "calc(-1*\(past($0)))" }.joined(separator: " "));"
            + "overflow:clip;pointer-events:none}"
            + ".blink-pieces{position:absolute;inset:\(sides.map(past).joined(separator: " "));pointer-events:none}"
            + ".blink-pieces>*{position:absolute;left:0;top:0;pointer-events:none}"
            + ".blink-pieces>svg{width:100%;height:100%;overflow:visible}.blink-pieces>svg>*{pointer-events:auto}\(keyframes.joined())</style>"
        // The first drawing holds the definitions and the background, whatever is behind the video.
        var (first, rest) = ("", pieces[...])
        if case .drawn(let drawn) = pieces.first { (first, rest) = (drawn, pieces.dropFirst()) }
        func svg(_ drawn: String) -> String {
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(width) \(height)\">\(drawn)</svg>"
        }
        var (held, follows, hiding) = ([String](), "", "")
        if case .playing(.loop) = showing { held.append("content-visibility:auto") }
        if there.count > 1 {
            let (name, rule) = CSSCourse(stepping: "visibility", there, length: length, layer: nil).keyframes(on: "div")
            hiding = "<style>\(rule)</style>"
            if let scrolling {
                follows = " \(scrolling.className)"
            } else {
                let ends = if case .playing(.once) = showing { "both" } else { "infinite both" }
                held.append("animation:\(Format.number(length.seconds))s linear \(ends)")
            }
            held.append("animation-name:\(name)")
        }
        let rests = held.isEmpty ? "" : " style=\"\(held.joined(separator: ";"))\""
        return
            "<div class=\"blink-scene\(followed)\" style=\"\(following)position:relative;container-type:inline-size;"
            + "aspect-ratio:\(width)/\(height)\">\(style)\(hiding)<div class=\"blink-shown\(follows)\"\(rests)><div class=\"blink-pieces\">"
            + svg(definitions + first)
            + rest.map { piece in
                switch piece {
                case .drawn(let drawn): svg(drawn)
                case .moving(let shape, _): shape
                case .shown(let drawing): drawing
                case .video(let video):
                    "<div style=\"width:\(width)px;height:\(height)px;transform-origin:0 0;"
                        + "transform:scale(tan(atan2(100cqw,\(width)px)))\">\(video)</div>"
                }
            }.joined() + "</div></div></div>"
    }
}
