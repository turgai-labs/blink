/// What a shape is: geometry for whatever frame it's given. A value, with no time in it: any two blend, as two colours
/// do, so an outline that changes over time is an `Animated` one, moved, combined and blended as every other property.
public struct Outline: Interpolatable {
    /// An outline in one frame, from the frame's top left.
    public enum Geometry {
        /// A rectangle, its corners rounded by no more than half its shorter side: what a rectangle, a capsule and a
        /// circle all are.
        case rect(origin: Point, size: Size, cornerRadius: Distance)
        case path(Path)
    }

    private let geometry: (Size) -> Geometry
    /// The outline once its letters are set; none when it has none, or they're set already.
    private let setting: ((Typesetter) -> Outline)?

    public init(_ geometry: @escaping (Size) -> Geometry) { (self.geometry, setting) = (geometry, nil) }

    private init(setting: @escaping (Typesetter) -> Outline) {
        geometry = { _ in preconditionFailure("only a scene laid out knows the outlines of a text's letters") }
        self.setting = setting
    }

    /// A text's letters, starting this fraction of the way along its path when it has one: fitted into the frame whole
    /// and in the middle, as a path is. Which they are, only the text engine of the renderer it's laid out for knows.
    static func letters(of text: Text, startingAt start: Double) -> Outline {
        Outline(setting: { typesetter in
            let letters = typesetter.letters(text, start)
            return .path { letters.path(in: $0) }
        })
    }
    /// The same with its letters set, as layout does before anything's drawn.
    package func set(by typesetter: Typesetter) -> Outline { setting?(typesetter) ?? self }

    /// A rectangle filling the frame, its corners rounded; a radius past half its shorter side makes a capsule.
    public static func rect(cornerRadius: Distance) -> Outline {
        Outline { .rounded(origin: .zero, size: $0, cornerRadius: cornerRadius) }
    }
    /// The biggest circle in the frame, in its middle.
    public static var circle: Outline {
        Outline { frame in
            let side = min(frame.width, frame.height)
            return .rounded(
                origin: Point(
                    x: (frame.width.points - side.points) / 2, y: (frame.height.points - side.points) / 2),
                size: Size(width: side, height: side), cornerRadius: side)
        }
    }
    /// Any outline, for a frame of a size.
    public static func path(_ path: @escaping (Size) -> Path) -> Outline { Outline { .path(path($0)) } }

    public func geometry(in frame: Size) -> Geometry { geometry(frame) }

    public func path(in frame: Size) -> Path { geometry(frame).path(in: frame) }

    /// The outline drawn so many times bigger, corners and all: in any frame, what it is in one that much smaller, scaled.
    public func scaled(by factor: Double) -> Outline {
        guard factor > 0, factor != 1 else { return self }
        if let setting { return Outline(setting: { setting($0).scaled(by: factor) }) }
        func scaled(_ size: Size, _ factor: Double) -> Size {
            Size(
                width: Distance(clamping: size.width.points * factor),
                height: Distance(clamping: size.height.points * factor))
        }
        func scaled(_ point: Point) -> Point { Point(x: point.x * factor, y: point.y * factor) }
        return Outline { frame in
            switch geometry(scaled(frame, 1 / factor)) {
            case .rect(let origin, let size, let radius):
                .rounded(
                    origin: scaled(origin), size: scaled(size, factor),
                    cornerRadius: Distance(clamping: radius.points * factor))
            case .path(let path):
                .path(Path(start: scaled(path.start), segments: path.segments.map { $0.map(scaled) }, in: frame))
            }
        }
    }

    /// Two outlines as paths made of the same segments in the same order, each drawn as it is: blended point by point,
    /// they're the outlines blended. What an output that blends paths itself, as SVG does, is given.
    package static func alike(_ from: Outline, _ to: Outline, in frame: Size) -> (from: Path, to: Path) {
        switch (from.geometry(frame), to.geometry(frame)) {
        case (.rect(let origin, let size, let radius), .rect(let toOrigin, let toSize, let toRadius)):
            (
                Path.cornered(size, radius: radius.points).moved(x: origin.x, y: origin.y, in: frame),
                Path.cornered(toSize, radius: toRadius.points).moved(x: toOrigin.x, y: toOrigin.y, in: frame)
            )
        case (let from, let to): Path.alike(from.path(in: frame), to.path(in: frame), in: frame)
        }
    }

    /// Two outlines blended are, in every frame, what each is there blended.
    public static func interpolate(_ from: Outline, _ to: Outline, _ progress: Double) -> Outline {
        if from.setting != nil || to.setting != nil {
            return Outline(setting: { interpolate(from.set(by: $0), to.set(by: $0), progress) })
        }
        return Outline { frame in
            switch (from.geometry(frame), to.geometry(frame), progress) {
            case (let from, _, 0): from
            case (_, let to, 1): to
            // One of the family stays one: numbers blend, exactly.
            case (.rect(let origin, let size, let radius), .rect(let toOrigin, let toSize, let toRadius), _):
                .rounded(
                    origin: Point.interpolate(origin, toOrigin, progress),
                    size: Size.interpolate(size, toSize, progress),
                    cornerRadius: Distance.interpolate(radius, toRadius, progress))
            default: .path(Path.blend(from.path(in: frame), to.path(in: frame), progress, in: frame))
            }
        }
    }
}

/// What gives a text's letters as one path, in a view box as big as the text: a font and a text engine, which layout has.
package struct Typesetter {
    let letters: (_ text: Text, _ start: Double) -> Path

    package init(_ letters: @escaping (_ text: Text, _ start: Double) -> Path) { self.letters = letters }
}

extension Outline.Geometry {
    /// Its path, in the frame it's in.
    public func path(in frame: Size) -> Path {
        switch self {
        case .rect(let origin, let size, let radius):
            Path.rounded(size, radius: radius.points).moved(x: origin.x, y: origin.y, in: frame)
        case .path(let path): path
        }
    }

    static func rounded(origin: Point, size: Size, cornerRadius: Distance) -> Self {
        let most = Distance(clamping: min(size.width.points, size.height.points) / 2)
        return .rect(origin: origin, size: size, cornerRadius: min(cornerRadius, most))
    }
}

// MARK: Blending paths

extension Path {
    /// A path between two: the two made alike, blended point by point.
    static func blend(_ from: Path, _ to: Path, _ progress: Double, in frame: Size) -> Path {
        func mix(_ a: Point, _ b: Point) -> Point { Point.interpolate(a, b, progress) }
        let (from, to) = alike(from, to, in: frame)
        return Path(
            start: mix(from.start, to.start), segments: Segment.paired(from.segments, to.segments, mix) ?? [],
            in: frame)
    }

    /// Two paths made of the same segments, each still drawn as it was. Made of the same segments in the same order, they blend point by point, as SVG and CSS blend
    /// paths, so whoever draws both can say which point goes where. Otherwise each piece is paired with the nearest one
    /// like it, a hole with a hole; the two are cut at the same shares of their length, so every corner of both stays a
    /// corner; and a closed one is turned to start where it's nearest the other. A piece with no pair grows from its
    /// middle, or shrinks to it.
    static func alike(_ from: Path, _ to: Path, in frame: Size) -> (Path, Path) {
        if Segment.paired(from.segments, to.segments, { a, _ in a }) != nil { return (from, to) }
        let pairs = Contour.paired(Contour.contours(of: from), Contour.contours(of: to))
            .map { Contour.alike($0.0, $0.1) }
        func path(_ pieces: [Contour], from start: Point) -> Path {
            guard let first = pieces.first else { return Path(start: start, segments: [], in: frame) }
            return Path(
                start: first.start,
                segments: first.segments + pieces.dropFirst().flatMap { [.move(to: $0.start)] + $0.segments },
                in: frame)
        }
        return (path(pairs.map { $0.0 }, from: from.start), path(pairs.map { $0.1 }, from: to.start))
    }
}

extension Path.Segment {
    /// The segments of two paths point by point; none when they aren't of the same kinds.
    static func paired(_ a: [Self], _ b: [Self], _ mix: (Point, Point) -> Point) -> [Self]? {
        guard a.count == b.count else { return nil }
        var mixed: [Self] = []
        for pair in zip(a, b) {
            switch pair {
            case (.move(let a), .move(let b)): mixed.append(.move(to: mix(a, b)))
            case (.line(let a), .line(let b)): mixed.append(.line(to: mix(a, b)))
            case (.quadratic(let c, let a), .quadratic(let d, let b)):
                mixed.append(.quadratic(control: mix(c, d), to: mix(a, b)))
            case (.cubic(let c, let e, let a), .cubic(let d, let f, let b)):
                mixed.append(.cubic(control1: mix(c, d), control2: mix(e, f), to: mix(a, b)))
            case (.close, .close): mixed.append(.close)
            default: return nil
            }
        }
        return mixed
    }
}

/// One piece of a path: cubics end to end.
private struct Contour {
    struct Curve {
        let from: Point
        let control1: Point
        let control2: Point
        let to: Point
        let isLine: Bool

        init(_ from: Point, _ control1: Point, _ control2: Point, _ to: Point, isLine: Bool = false) {
            (self.from, self.control1, self.control2, self.to, self.isLine) = (from, control1, control2, to, isLine)
        }
        init(line from: Point, _ to: Point) {
            self.init(
                from, Point.interpolate(from, to, 1.0 / 3), Point.interpolate(from, to, 2.0 / 3), to, isLine: true)
        }

        var reversed: Curve { Curve(to, control2, control1, from, isLine: isLine) }

        /// The curve's halves either side of a fraction, by De Casteljau's construction.
        func split(at t: Double) -> (Curve, Curve) {
            let (a, b, c) = (
                Point.interpolate(from, control1, t), Point.interpolate(control1, control2, t),
                Point.interpolate(control2, to, t)
            )
            let (d, e) = (Point.interpolate(a, b, t), Point.interpolate(b, c, t))
            let middle = Point.interpolate(d, e, t)
            return (Curve(from, a, d, middle, isLine: isLine), Curve(middle, e, c, to, isLine: isLine))
        }
        func part(from start: Double, to end: Double) -> Curve {
            let rest = start > 0 ? split(at: start).1 : self
            return end < 1 ? rest.split(at: (end - start) / (1 - start)).0 : rest
        }

        /// How far along it is at each of evenly spaced fractions of it.
        var lengths: [Double] {
            var (all, last) = ([0.0], from)
            for step in 1...Self.steps {
                let point = split(at: Double(step) / Double(Self.steps)).0.to
                all.append(all[step - 1] + last.distance(to: point))
                last = point
            }
            return all
        }
        static var steps: Int { 24 }
    }

    let curves: [Curve]
    let isClosed: Bool
    /// How far along the piece each curve starts, and the whole length after them, as shares of the whole.
    let shares: [Double]
    private let lengths: [[Double]]

    init(_ curves: [Curve], isClosed: Bool) {
        (self.curves, self.isClosed) = (curves, isClosed)
        lengths = curves.map { $0.lengths }
        let ends = lengths.reduce(into: [0.0]) { $0.append($0[$0.count - 1] + $1[$1.count - 1]) }
        let whole = ends[ends.count - 1]
        shares = ends.map { whole > 0 ? $0 / whole : 0 }
    }

    var start: Point { curves.first?.from ?? .zero }

    var segments: [Path.Segment] {
        curves.map { $0.isLine ? .line(to: $0.to) : .cubic(control1: $0.control1, control2: $0.control2, to: $0.to) }
            + (isClosed ? [.close] : [])
    }

    /// The pieces of a path that have any length.
    static func contours(of path: Path) -> [Contour] {
        var (all, curves, start, at): ([Contour], [Curve], Point, Point) = ([], [], path.start, path.start)
        func finish(closed: Bool) {
            if closed, at.distance(to: start) > 1e-9 { curves.append(Curve(line: at, start)) }
            let contour = Contour(curves, isClosed: closed)
            if contour.shares.last == 1 { all.append(contour) }
            curves = []
        }
        for segment in path.segments {
            switch segment {
            case .move(let to):
                finish(closed: false)
                (start, at) = (to, to)
            case .line(let to):
                curves.append(Curve(line: at, to))
                at = to
            case .quadratic(let control, let to):
                curves.append(
                    Curve(
                        at, Point.interpolate(at, control, 2.0 / 3), Point.interpolate(to, control, 2.0 / 3), to))
                at = to
            case .cubic(let control1, let control2, let to):
                curves.append(Curve(at, control1, control2, to))
                at = to
            case .close:
                finish(closed: true)
                at = start
            }
        }
        finish(closed: false)
        return all
    }

    /// The curve a share of the way along, and how far along that curve.
    private func place(at share: Double) -> (curve: Int, fraction: Double) {
        let curve = max(0, (shares.dropLast().lastIndex { $0 <= share }) ?? 0)
        let (start, end) = (shares[curve], shares[curve + 1])
        guard end > start else { return (curve, 0) }
        let lengths = lengths[curve]
        let along = min(1, max(0, (share - start) / (end - start))) * lengths[lengths.count - 1]
        let step = min(lengths.count - 2, lengths.lastIndex { $0 <= along } ?? 0)
        let between = lengths[step + 1] - lengths[step]
        let fraction = (Double(step) + (between > 0 ? (along - lengths[step]) / between : 0)) / Double(Curve.steps)
        return (curve, min(1, fraction))
    }
    func point(at share: Double) -> Point {
        let place = place(at: share)
        return curves[place.curve].split(at: place.fraction).0.to
    }
    private var samples: [Point] { (0..<Self.count).map { point(at: Double($0) / Double(Self.count)) } }
    private static var count: Int { 48 }

    /// The middle of its points, and the area it goes round: negative when it goes round anticlockwise.
    private var measured: (middle: Point, area: Double) {
        let samples = samples
        let sum = samples.reduce(Point.zero) { Point(x: $0.x + $1.x, y: $0.y + $1.y) }
        let area = samples.indices.reduce(0.0) { area, index in
            let (a, b) = (samples[index], samples[(index + 1) % samples.count])
            return area + (a.x * b.y - b.x * a.y) / 2
        }
        return (Point(x: sum.x / Double(samples.count), y: sum.y / Double(samples.count)), area)
    }

    private var reversed: Contour { Contour(curves.reversed().map { $0.reversed }, isClosed: isClosed) }
    /// Drawn from another point of it, a share of the way along: only a closed one can be.
    private func starting(at share: Double) -> Contour {
        let place = place(at: share)
        let (before, after) = curves[place.curve].split(at: place.fraction)
        let split = place.fraction > 1e-6 && place.fraction < 1 - 1e-6
        let first = place.fraction >= 1 - 1e-6 ? place.curve + 1 : place.curve
        return Contour(
            split
                ? [after] + curves[(first + 1)...] + curves[..<first] + [before]
                : Array(curves[first...] + curves[..<first]), isClosed: isClosed)
    }
    /// Shrunk to its middle.
    private var vanished: Contour {
        let middle = measured.middle
        return Contour(
            curves.map { Curve(middle, middle, middle, middle, isLine: $0.isLine) }, isClosed: isClosed, like: self)
    }
    private init(_ curves: [Curve], isClosed: Bool, like other: Contour) {
        (self.curves, self.isClosed, shares, lengths) = (curves, isClosed, other.shares, other.lengths)
    }

    /// The pieces of two paths in pairs, each path's biggest closed piece going round clockwise.
    static func paired(_ a: [Contour], _ b: [Contour]) -> [(Contour, Contour)] {
        typealias Piece = (contour: Contour, middle: Point, area: Double)
        func pieces(_ contours: [Contour]) -> [Piece] {
            let measured = contours.map { ($0, $0.measured) }
            let biggest = measured.filter { $0.0.isClosed }.max { abs($0.1.area) < abs($1.1.area) }
            let turns = (biggest?.1.area ?? 0) < 0
            return measured.map { contour, measure in
                turns && contour.isClosed
                    ? (contour.reversed, measure.middle, -measure.area) : (contour, measure.middle, measure.area)
            }
            .sorted { abs($0.area) > abs($1.area) }
        }
        func isHole(_ piece: Piece) -> Bool { piece.contour.isClosed && piece.area < 0 }
        var (pairs, rest): ([(Contour, Contour)], [Piece]) = ([], pieces(b))
        for piece in pieces(a) {
            let size = abs(piece.area).squareRoot()
            func distance(_ other: Piece) -> Double {
                piece.middle.distance(to: other.middle) + abs(size - abs(other.area).squareRoot())
            }
            let nearest = rest.indices.filter { isHole(rest[$0]) == isHole(piece) }
                .min { distance(rest[$0]) < distance(rest[$1]) }
            if let nearest {
                pairs.append((piece.contour, rest.remove(at: nearest).contour))
            } else {
                pairs.append((piece.contour, piece.contour.vanished))
            }
        }
        return pairs + rest.map { ($0.contour.vanished, $0.contour) }
    }

    /// Two pieces cut into curves of the same kinds, as many in each, starting where they're nearest.
    static func alike(_ a: Contour, _ b: Contour) -> (Contour, Contour) {
        let b = a.isClosed && b.isClosed ? b.turned(towards: a) : b
        // Where either has a corner, the other is cut too.
        let cuts = (a.shares + b.shares).sorted().reduce(into: [Double]()) { cuts, share in
            if cuts.last.map({ share - $0 > 1e-6 }) ?? true { cuts.append(share) }
        }
        let (one, other) = (a.cut(at: cuts), b.cut(at: cuts))
        let lines = zip(one, other).map { $0.isLine && $1.isLine }
        let isClosed = a.isClosed && b.isClosed
        func piece(_ curves: [Curve]) -> Contour {
            Contour(
                zip(curves, lines).map { Curve($0.from, $0.control1, $0.control2, $0.to, isLine: $1) },
                isClosed: isClosed)
        }
        return (piece(one), piece(other))
    }

    /// Its curves cut at shares of its length, which include where each of them starts.
    private func cut(at cuts: [Double]) -> [Curve] {
        zip(cuts, cuts.dropFirst()).map { start, end in
            let place = place(at: (start + end) / 2).curve
            func fraction(_ share: Double) -> Double {
                share <= shares[place] + 1e-6
                    ? 0 : share >= shares[place + 1] - 1e-6 ? 1 : self.place(at: share).fraction
            }
            return curves[place].part(from: fraction(start), to: fraction(end))
        }
    }

    /// The same piece, drawn from the point that brings its points nearest another's, each around its own middle: a
    /// corner of it when one does nearly as well, so corners go to corners.
    private func turned(towards other: Contour) -> Contour {
        let (own, others) = (measured.middle, other.measured.middle)
        let targets = other.samples
        func distance(from share: Double) -> Double {
            targets.indices.reduce(0) { sum, index in
                let along = share + Double(index) / Double(targets.count)
                let point = point(at: along >= 1 ? along - 1 : along)
                let (x, y) = (
                    point.x - own.x - targets[index].x + others.x, point.y - own.y - targets[index].y + others.y
                )
                return sum + x * x + y * y
            }
        }
        func nearest(of shares: [Double]) -> (share: Double, distance: Double) {
            var best = (share: 0.0, distance: Double.infinity)
            for share in shares {
                let distance = distance(from: share)
                if distance < best.distance - 1e-9 { best = (share, distance) }
            }
            return best
        }
        let corner = nearest(of: shares.dropLast())
        // Evenly spaced points, then ever closer around the nearest.
        func around(_ share: Double) -> Double { share < 0 ? share + 1 : share >= 1 ? share - 1 : share }
        var step = 1 / Double(Self.count)
        let spaced: [Double] = (0..<Self.count).map { Double($0) * step }
        var any = nearest(of: spaced)
        for _ in 0..<12 {
            step /= 2
            let closer: [Double] = [any.share, around(any.share - step), around(any.share + step)]
            any = nearest(of: closer)
        }
        return starting(at: corner.distance <= any.distance * 1.1 + 1e-9 ? corner.share : any.share)
    }
}

extension Point {
    fileprivate func distance(to other: Point) -> Double {
        let (x, y) = (other.x - x, other.y - y)
        return (x * x + y * y).squareRoot()
    }
}
