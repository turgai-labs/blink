/// Motion, written once: marks whose properties change over time, at a size and a frame rate, for a length of time.
/// Every output draws from it: a video, a web page, a live view.
public struct Scene: Sendable {
    public let size: Size
    public let rate: FrameRate
    public let length: Length
    public let background: Color
    public let marks: [Mark]
    /// Every frame, first to last. A scene always has at least one, so a zero-length scene is a still.
    public let frames: [Frame]

    public init(
        size: Size = .hd1080, rate: FrameRate = .fps60, length: Length, background: Color = .black,
        @MarksBuilder _ marks: () -> [Mark]
    ) {
        (self.size, self.rate, self.length, self.background) = (size, rate, length, background)
        self.marks = Mark.distinct(marks(), in: "the scene")
        let count = max(1, Int((length.seconds * Double(rate.perSecond)).rounded()))
        frames = (0..<count).map { Frame(index: $0) }
    }

    /// The frame showing at a moment; past the end, the last.
    public func frame(at moment: Moment) -> Frame {
        frames[min(frames.count - 1, Int(moment.seconds * Double(rate.perSecond)))]
    }

    /// What's on screen at a frame. Pure: the same frame and inputs give the same picture, anywhere, in any order.
    public func picture(at frame: Frame, _ inputs: Inputs = .none) -> Picture {
        picture(at: rate.moment(of: frame), inputs)
    }

    /// What's on screen at any moment, on a frame or between frames.
    public func picture(at moment: Moment, _ inputs: Inputs = .none) -> Picture {
        let top = Placement(
            moment: moment, offset: .zero, scale: .none, opacity: .solid, path: MarkPath(ids: []), inputs: inputs)
        return Picture(size: size, background: background, items: marks.flatMap(top.items))
    }
}

/// A mark's name with the names of all that holds it: `chip 3/box`.
public struct MarkPath: Sendable, Hashable, CustomStringConvertible {
    public let ids: [MarkID]

    public func appending(_ id: MarkID) -> MarkPath { MarkPath(ids: ids + [id]) }
    public var description: String { ids.map(\.name).joined(separator: "/") }
}

/// What's on screen at one moment: every mark as plain values, back to front, groups and runs already applied.
public struct Picture: Sendable {
    public let size: Size
    public let background: Color
    public let items: [Item]

    public enum Item: Sendable, Hashable {
        case box(Box)
        case text(Text)

        public var path: MarkPath {
            switch self {
            case .box(let box): box.path
            case .text(let text): text.path
            }
        }
    }

    public enum Paint: Sendable, Hashable {
        case fill(Color)
        case stroke(Color, width: Distance)
    }

    public struct Glow: Sendable, Hashable {
        public let color: Color
        public let radius: Distance
        public let opacity: Opacity
    }

    public struct Box: Sendable, Hashable {
        public let path: MarkPath
        public let center: Point
        public let size: Size
        /// Never more than half the shorter side.
        public let radius: Distance
        public let paint: Paint
        public let opacity: Opacity
        public let glow: Glow?
    }

    public struct Text: Sendable, Hashable {
        public let path: MarkPath
        public let string: String
        public let font: Font
        public let position: Point
        public let anchor: TextAnchor
        public let color: Color
        public let opacity: Opacity
    }
}

/// Where a mark is drawn: at which moment, and what the groups and runs holding it have done to it.
struct Placement {
    let moment: Moment
    let offset: Point
    let scale: Scale
    let opacity: Opacity
    let path: MarkPath
    let inputs: Inputs

    func items(for mark: Mark) -> [Picture.Item] {
        switch mark {
        case .box(let box): [.box(placed(box))]
        case .text(let text): [.text(placed(text))]
        case .group(let group):
            group.marks.flatMap(
                Placement(
                    moment: moment, offset: point(value(group.offset)), scale: scale * value(group.scale),
                    opacity: opacity * value(group.opacity), path: path.appending(group.id), inputs: inputs
                ).items)
        case .run(let run):
            run.moment(at: moment).map { inner in
                run.marks.flatMap(
                    Placement(
                        moment: inner, offset: offset, scale: scale, opacity: opacity, path: path.appending(run.id),
                        inputs: inputs
                    )
                    .items)
            } ?? []
        }
    }

    private func placed(_ box: Box) -> Picture.Box {
        let size = value(box.size).scaled(scale)
        let paint: Picture.Paint =
            switch box.paint {
            case .fill(let color): .fill(value(color))
            case .stroke(let color, let width): .stroke(value(color), width: value(width).scaled(scale))
            }
        return Picture.Box(
            path: path.appending(box.id), center: point(value(box.center)), size: size,
            radius: min(
                value(box.radius).scaled(scale), Distance(clamping: min(size.width.points, size.height.points) / 2)),
            paint: paint, opacity: opacity * value(box.opacity),
            glow: box.glow.map {
                Picture.Glow(color: value($0.color), radius: $0.radius.scaled(scale), opacity: value($0.opacity))
            })
    }

    private func placed(_ text: Text) -> Picture.Text {
        Picture.Text(
            path: path.appending(text.id), string: text.string, font: text.font.scaled(scale),
            position: point(value(text.position)),
            anchor: text.anchor, color: value(text.color), opacity: opacity * value(text.opacity))
    }

    private func point(_ local: Point) -> Point {
        Point(offset.x + scale.factor * local.x, offset.y + scale.factor * local.y)
    }
    private func value<Value>(_ animated: Animated<Value>) -> Value { animated.value(at: moment, inputs) }
}
