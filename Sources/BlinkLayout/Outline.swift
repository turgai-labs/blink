extension Layer {
    /// What a layer covers at a moment, as geometry in its own space: what a filter that works on its shape reads, as
    /// glass does, in any output. A box is its rounded rectangle; text, its glyphs where the measure set them; a path,
    /// filled or stroked; a line, stroked, its arrowheads filled; a picture or a video, its frame; a group, its layers
    /// together; a mask, where both cover. What's hidden, or less than half opaque, covers nothing.
    public indirect enum Outline {
        /// A rectangle from 0, 0 this big, its corners rounded, never past half its shorter side.
        case rect(Size, radius: Double)
        /// Filled by the nonzero rule.
        case path(Path)
        /// As wide as given, along the path.
        case stroke(Path, width: Double)
        /// A held layer's, placed in its holder's space.
        case placed(Outline, Transform)
        /// What any of them covers.
        case union([Outline])
        /// What both cover.
        case intersection(Outline, Outline)
    }

    /// Where a layer's points go in its holder's space: moved, turned and scaled, as each layer is placed in its
    /// holder's; or several placements, one inside another.
    public struct Transform: Hashable {
        public let a: Double, b: Double, c: Double, d: Double, x: Double, y: Double

        public static var identity: Transform { Transform(a: 1, b: 0, c: 0, d: 1, x: 0, y: 0) }

        public func callAsFunction(_ point: Point) -> Point {
            Point(x: a * point.x + c * point.y + x, y: b * point.x + d * point.y + y)
        }

        /// How much it scales lengths: as much as it scales an area, rooted.
        public var scale: Double { abs(a * d - b * c).squareRoot() }

        /// A layer's own space in its holder's: its anchor at its position, scaled and turned around it.
        init(position: Point, anchor: Point, scale s: Double, rotation: Angle) {
            let (cosine, sine) = (rotation.cosine * s, rotation.sine * s)
            (a, b, c, d) = (cosine, sine, -sine, cosine)
            (x, y) = (
                position.x - (cosine * anchor.x - sine * anchor.y), position.y - (sine * anchor.x + cosine * anchor.y)
            )
        }

        init(a: Double, b: Double, c: Double, d: Double, x: Double, y: Double) {
            (self.a, self.b, self.c, self.d, self.x, self.y) = (a, b, c, d, x, y)
        }

        /// This placement after another: what the other places, then placed by this.
        public func after(_ inner: Transform) -> Transform {
            Transform(
                a: a * inner.a + c * inner.b, b: b * inner.a + d * inner.b, c: a * inner.c + c * inner.d,
                d: b * inner.c + d * inner.d, x: a * inner.x + c * inner.y + x, y: b * inner.x + d * inner.y + y)
        }
    }

    /// What it covers at a moment of its own time and the scene's, with its text's glyphs drawn from their outlines;
    /// none when it covers nothing.
    public func outline(
        own: Moment, scene: Moment, _ inputs: Inputs, glyphs: [Measure.Glyph.Shape: Path]
    ) -> Outline? {
        func opaque(_ color: Animated<Color>) -> Bool { color.value(at: own, inputs).alpha.value >= 0.5 }
        switch content {
        case .box(let box):
            let size = self.size.value(at: own, inputs)
            let radius = box.radius.value(at: own, inputs).points
            switch box.paint {
            case .fill(let color): return opaque(color) ? .rect(size, radius: radius) : nil
            case .gradient: return .rect(size, radius: radius)
            case .stroke(let stroke):
                guard opaque(stroke.color) else { return nil }
                return .stroke(Path.rounded(size, radius: radius), width: stroke.width.value(at: own, inputs).points)
            }
        case .text(let text):
            // Set along a path, its glyphs turn with it: not yet followed.
            guard text.path == nil, opaque(text.color) else { return nil }
            let paths = text.lines.flatMap { line in
                let (left, baseline) = (
                    line.center.x - line.size.width.points / 2,
                    line.center.y - line.size.height.points / 2 + line.baseline.points
                )
                return line.glyphs.compactMap { glyph in
                    glyphs[glyph.shape].map {
                        $0.map { Point(x: $0.x + left + glyph.position.x, y: $0.y + baseline + glyph.position.y) }
                    }
                }
            }
            return paths.isEmpty ? nil : .union(paths.map { .path($0) })
        case .shape(let shape):
            let frame = size.value(at: own, inputs)
            let geometry = shape.outline.value(at: own, inputs).geometry(in: frame)
            func filled() -> Outline {
                switch geometry {
                case .rect(let origin, let size, let radius):
                    let rect = Outline.rect(size, radius: radius.points)
                    return origin == .zero
                        ? rect : .placed(rect, Transform(a: 1, b: 0, c: 0, d: 1, x: origin.x, y: origin.y))
                case .path(let path): return .path(Path(path))
                }
            }
            switch shape.paint {
            case .fill(let color): return opaque(color) ? filled() : nil
            case .gradient: return filled()
            case .stroke(let stroke):
                guard opaque(stroke.color) else { return nil }
                return .stroke(Path(geometry.path(in: frame)), width: stroke.width.value(at: own, inputs).points)
            }
        case .line(let line):
            guard opaque(line.color) else { return nil }
            let drawing = line.drawing(at: own, scene: scene, inputs)
            let heads = drawing.arrowheads.filter { $0.count > 2 }.map { head in
                Outline.path(Path(start: head[0], segments: head.dropFirst().map { .line(to: $0) } + [.close]))
            }
            return .union([.stroke(drawing.path, width: line.width.value(at: own, inputs).points)] + heads)
        case .image(let image):
            // Its frame: what of it is see-through isn't read.
            return .placed(
                .rect(image.size, radius: 0), Transform(a: 1, b: 0, c: 0, d: 1, x: image.origin.x, y: image.origin.y))
        case .video(let video):
            return .placed(
                .rect(video.size, radius: 0), Transform(a: 1, b: 0, c: 0, d: 1, x: video.origin.x, y: video.origin.y))
        case .group(let layers):
            let held = layers.compactMap { $0.placedOutline(holder: own, scene: scene, inputs, glyphs: glyphs) }
            return held.isEmpty ? nil : .union(held)
        case .masked(let layers, let mask):
            let shown = layers.compactMap { $0.placedOutline(holder: own, scene: scene, inputs, glyphs: glyphs) }
            let through = mask.compactMap { $0.placedOutline(holder: own, scene: scene, inputs, glyphs: glyphs) }
            guard !shown.isEmpty, !through.isEmpty else { return nil }
            return .intersection(.union(shown), .union(through))
        }
    }

    /// What a held layer covers in its holder's space, at its own moment: none while it isn't showing, or is mostly
    /// see-through.
    private func placedOutline(
        holder: Moment, scene: Moment, _ inputs: Inputs, glyphs: [Measure.Glyph.Shape: Path]
    ) -> Outline? {
        guard let own = moment(at: holder, inputs), opacity.value(at: own, inputs).value >= 0.5,
            let outline = outline(own: own, scene: scene, inputs, glyphs: glyphs)
        else { return nil }
        return .placed(
            outline,
            Transform(
                position: position.value(own: own, scene: scene, inputs),
                anchor: anchor.value(own: own, scene: scene, inputs), scale: scale.value(at: own, inputs).factor,
                rotation: rotation.value(at: own, inputs)))
    }
}

extension Layer.Path {
    /// A rectangle from 0, 0 this big, its corners rounded never past half its shorter side: each a quarter circle in
    /// a cubic.
    public static func rounded(_ size: Size, radius: Double) -> Layer.Path {
        Layer.Path(RoundedRectangle(cornerRadius: Distance(clamping: radius)).path(in: size))
    }
}
