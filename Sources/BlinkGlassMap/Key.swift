public import BlinkLayout

extension GlassMap {
    /// What a glass's map depends on: its kind, how big it's drawn, and what it holds, each where it is in the glass's
    /// own area, to a hundredth of a point. The same for a glass that has only moved, so its map can be kept; different
    /// as soon as its shape, size or turn changes.
    public struct Key: Hashable {
        let variant: Blink.Glass.Variant
        let scale: Double
        let size: Spot
        let parts: [Part]

        public init(_ filtered: Picture.Filtered, _ look: Picture.Glass, in area: Rect) {
            let origin = area.origin
            (variant, scale) = (look.variant, look.scale)
            size = Spot(Point(x: area.size.width.points, y: area.size.height.points), from: .zero)
            parts = filtered.items.map { Part($0, from: origin) }
        }

        /// A point from the area's corner, in hundredths of a point: a glass that moves is in the same place in
        /// itself, but not to the last digit.
        struct Spot: Hashable {
            let x: Int
            let y: Int

            init(_ point: Point, from origin: Point) {
                (x, y) = (Int(((point.x - origin.x) * 100).rounded()), Int(((point.y - origin.y) * 100).rounded()))
            }
        }

        /// An item, where it is in the area.
        indirect enum Part: Hashable {
            case box(Spot, Size, Angle, Distance, Picture.Paint, Opacity)
            case text(String, Font, Double, Color, Spot, Size, Angle, Opacity)
            case line([Spot], Double, Double, Distance, Color, Opacity)
            case path([Spot], Picture.PaintedPath.Paint, Opacity)
            case image(ImageAsset, Spot, Size, Angle, Opacity)
            case video(Spot, Size, Angle, Opacity)
            case masked([Part], mask: [Part])
            case filtered(Picture.Filter, [Part])

            init(_ item: Picture.Item, from origin: Point) {
                func spots(_ path: Layer.Path) -> [Spot] {
                    var points = [path.start]
                    for segment in path.segments {
                        switch segment {
                        case .move(let to), .line(let to): points.append(to)
                        case .quadratic(let control, let to): points += [control, to]
                        case .cubic(let control1, let control2, let to): points += [control1, control2, to]
                        case .close: break
                        }
                    }
                    return points.map { Spot($0, from: origin) }
                }
                // Where a gradient's ends are in the area too, to a hundredth of a point.
                func inArea(_ gradient: Picture.Gradient) -> Picture.Gradient {
                    gradient.map {
                        let spot = Spot($0, from: origin)
                        return Point(x: Double(spot.x) / 100, y: Double(spot.y) / 100)
                    }
                }
                switch item {
                case .box(let box):
                    let paint: Picture.Paint =
                        if case .gradient(let gradient) = box.paint { .gradient(inArea(gradient)) } else { box.paint }
                    self = .box(
                        Spot(box.center, from: origin), box.size, box.rotation, box.radius, paint, box.opacity)
                case .text(let text):
                    self = .text(
                        text.string, text.font, text.scale, text.color, Spot(text.center, from: origin), text.size,
                        text.rotation,
                        text.opacity)
                case .line(let line):
                    self = .line(
                        spots(line.drawing.path), line.drawing.from, line.drawing.to, line.width, line.color,
                        line.opacity)
                case .path(let painted):
                    let paint: Picture.PaintedPath.Paint =
                        if case .gradient(let gradient) = painted.paint {
                            .gradient(inArea(gradient))
                        } else { painted.paint }
                    self = .path(spots(painted.path), paint, painted.opacity)
                case .image(let image):
                    self = .image(
                        image.asset, Spot(image.center, from: origin), image.size, image.rotation, image.opacity)
                case .video(let video):
                    self = .video(Spot(video.center, from: origin), video.size, video.rotation, video.opacity)
                case .masked(let masked):
                    self = .masked(
                        masked.items.map { Part($0, from: origin) }, mask: masked.mask.map { Part($0, from: origin) })
                case .filtered(let filtered):
                    self = .filtered(filtered.filter, filtered.items.map { Part($0, from: origin) })
                }
            }
        }
    }
}
