/// A mark's name, unique among the marks beside it. With the names of what holds it, it names the mark in a picture.
public struct MarkID: Sendable, Hashable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let name: String

    /// A name, if it isn't empty and has no `/`, which separates names in a path.
    public init?(_ name: String) {
        guard !name.isEmpty, !name.contains("/") else { return nil }
        self.name = name
    }
    public init(stringLiteral name: String) {
        precondition(!name.isEmpty && !name.contains("/"), "a mark's name is not empty and has no '/'")
        self.name = name
    }
    public var description: String { name }
}

/// How a box is painted: filled, or outlined.
public enum Paint: Sendable {
    case fill(Animated<Color>)
    case stroke(Animated<Color>, width: Animated<Distance>)
}

/// A soft light around a box: its shape blurred, in a colour, behind it.
public struct Glow: Sendable {
    public let color: Animated<Color>
    public let radius: Distance
    public let opacity: Animated<Opacity>
}

/// A rounded rectangle by its centre. A circle is a box whose radius is half its side.
public struct Box: Sendable {
    public let id: MarkID
    public private(set) var center: Animated<Point> = .constant(.zero)
    public private(set) var size: Animated<Size>
    public private(set) var radius: Animated<Distance> = 0
    public private(set) var paint: Paint = .fill(.constant(.white))
    public private(set) var opacity: Animated<Opacity> = 1
    /// The box's glow; none when it has none.
    public private(set) var glow: Glow?

    public init(_ id: MarkID, size: some AnimatedConvertible<Size>) { (self.id, self.size) = (id, size.animated) }

    public func at(_ center: some AnimatedConvertible<Point>) -> Box { changed { $0.center = center.animated } }
    public func size(_ size: some AnimatedConvertible<Size>) -> Box { changed { $0.size = size.animated } }
    /// The corners' radius; drawn never past half the shorter side.
    public func radius(_ radius: Animated<Distance>) -> Box { changed { $0.radius = radius } }
    public func radius(_ radius: some AnimatedConvertible<Distance>) -> Box { self.radius(radius.animated) }
    public func fill(_ color: some AnimatedConvertible<Color>) -> Box { changed { $0.paint = .fill(color.animated) } }
    public func stroke(_ color: some AnimatedConvertible<Color>, width: Animated<Distance>) -> Box {
        changed { $0.paint = .stroke(color.animated, width: width) }
    }
    public func opacity(_ opacity: Animated<Opacity>) -> Box { changed { $0.opacity = opacity } }
    public func opacity(_ opacity: some AnimatedConvertible<Opacity>) -> Box { self.opacity(opacity.animated) }
    public func glow(_ color: some AnimatedConvertible<Color>, radius: Distance, opacity: Animated<Opacity> = 1) -> Box
    {
        changed { $0.glow = Glow(color: color.animated, radius: radius, opacity: opacity) }
    }

    private func changed(_ change: (inout Box) -> Void) -> Box {
        var box = self
        change(&box)
        return box
    }
}

/// A line of text at a point, in the system typeface.
public struct Text: Sendable {
    public let id: MarkID
    public let string: String
    public let font: Font
    public private(set) var position: Animated<Point> = .constant(.zero)
    public private(set) var anchor: TextAnchor = .center
    public private(set) var color: Animated<Color> = .constant(.white)
    public private(set) var opacity: Animated<Opacity> = 1

    public init(_ id: MarkID, _ string: String, font: Font) { (self.id, self.string, self.font) = (id, string, font) }

    /// Where the text sits: by default its centre is at the point.
    public func at(_ position: some AnimatedConvertible<Point>, anchor: TextAnchor = .center) -> Text {
        changed { ($0.position, $0.anchor) = (position.animated, anchor) }
    }
    public func color(_ color: some AnimatedConvertible<Color>) -> Text { changed { $0.color = color.animated } }
    public func opacity(_ opacity: Animated<Opacity>) -> Text { changed { $0.opacity = opacity } }
    public func opacity(_ opacity: some AnimatedConvertible<Opacity>) -> Text { self.opacity(opacity.animated) }

    private func changed(_ change: (inout Text) -> Void) -> Text {
        var text = self
        change(&text)
        return text
    }
}

/// Marks that move, scale and fade together. Their positions are measured from the group's offset.
public struct Group: Sendable {
    public let id: MarkID
    public let marks: [Mark]
    public private(set) var offset: Animated<Point> = .constant(.zero)
    public private(set) var scale: Animated<Scale> = 1
    public private(set) var opacity: Animated<Opacity> = 1

    public init(_ id: MarkID, @MarksBuilder _ marks: () -> [Mark]) {
        (self.id, self.marks) = (id, Mark.distinct(marks(), in: "'\(id)'"))
    }

    public func offset(_ offset: some AnimatedConvertible<Point>) -> Group { changed { $0.offset = offset.animated } }
    /// Scales the group's marks about its offset.
    public func scale(_ scale: Animated<Scale>) -> Group { changed { $0.scale = scale } }
    public func scale(_ scale: some AnimatedConvertible<Scale>) -> Group { self.scale(scale.animated) }
    public func opacity(_ opacity: Animated<Opacity>) -> Group { changed { $0.opacity = opacity } }
    public func opacity(_ opacity: some AnimatedConvertible<Opacity>) -> Group { self.opacity(opacity.animated) }

    private func changed(_ change: (inout Group) -> Void) -> Group {
        var group = self
        change(&group)
        return group
    }
}

/// A stretch of a scene with its own time: its marks show from its start until it ends, and the moments inside it are
/// measured from its start. ASAS (1982) called this an animate block, and a "run" what plays from a start to a set stop.
public struct Run: Sendable {
    /// When a run stops showing.
    public enum End: Sendable, Hashable {
        /// It shows until what holds it ends.
        case withHolder
        /// It's cut this long after it starts.
        case after(Length)
    }

    public let id: MarkID
    public let start: Moment
    public let end: End
    public let marks: [Mark]

    public init(_ id: MarkID, from start: Moment, end: End = .withHolder, @MarksBuilder _ marks: () -> [Mark]) {
        (self.id, self.start, self.end) = (id, start, end)
        self.marks = Mark.distinct(marks(), in: "'\(id)'")
    }
    /// A run from one cue until another. The cut can't come before the start.
    public init(_ id: MarkID, from start: Cue, until cut: Cue, @MarksBuilder _ marks: () -> [Mark]) {
        guard let length = cut.moment.since(start.moment) else { preconditionFailure("\(cut) comes before \(start)") }
        self.init(id, from: start.moment, end: .after(length), marks)
    }
    public init(_ id: MarkID, from start: Cue, @MarksBuilder _ marks: () -> [Mark]) {
        self.init(id, from: start.moment, marks)
    }

    /// The run's own moment at a moment of what holds it; none when the run isn't showing then.
    public func moment(at holderMoment: Moment) -> Moment? {
        guard let since = holderMoment.since(start) else { return nil }
        switch end {
        case .withHolder: return since.fromStart
        case .after(let length): return since < length ? since.fromStart : nil
        }
    }
}

/// Anything in a scene.
public enum Mark: Sendable {
    case box(Box)
    case text(Text)
    case group(Group)
    case run(Run)

    public var id: MarkID {
        switch self {
        case .box(let box): box.id
        case .text(let text): text.id
        case .group(let group): group.id
        case .run(let run): run.id
        }
    }

    /// Marks beside each other have different names, so every mark in a picture has its own path.
    static func distinct(_ marks: [Mark], in holder: String) -> [Mark] {
        let names = marks.map(\.id)
        precondition(Set(names).count == names.count, "two marks have one name in \(holder)")
        return marks
    }
}

@resultBuilder
public enum MarksBuilder {
    public static func buildExpression(_ box: Box) -> [Mark] { [.box(box)] }
    public static func buildExpression(_ text: Text) -> [Mark] { [.text(text)] }
    public static func buildExpression(_ group: Group) -> [Mark] { [.group(group)] }
    public static func buildExpression(_ run: Run) -> [Mark] { [.run(run)] }
    public static func buildExpression(_ mark: Mark) -> [Mark] { [mark] }
    public static func buildExpression(_ marks: [Mark]) -> [Mark] { marks }
    public static func buildBlock(_ parts: [Mark]...) -> [Mark] { parts.flatMap { $0 } }
    public static func buildOptional(_ marks: [Mark]?) -> [Mark] { marks ?? [] }
    public static func buildEither(first marks: [Mark]) -> [Mark] { marks }
    public static func buildEither(second marks: [Mark]) -> [Mark] { marks }
    public static func buildArray(_ parts: [[Mark]]) -> [Mark] { parts.flatMap { $0 } }
}
