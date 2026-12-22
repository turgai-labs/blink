/// A shape drawn from SVG path data, as an icon set ships it, filled or stroked: what Motion Canvas' `Path` and
/// Manim's `SVGMobject` draw. Its data is in a view box of its own, which it's fitted into the size it's drawn at,
/// whole and in the middle, as SwiftUI fits a resizable image. A stroked path can be drawn on with `trim`.
public struct Path: Element {
    /// A piece of a path, as SVG path data and every renderer's paths have them.
    public enum Segment: Hashable {
        /// A new subpath, starting here.
        case move(to: Point)
        case line(to: Point)
        /// A quadratic curve, bending towards its control.
        case quadratic(control: Point, to: Point)
        /// A cubic curve, leaving towards its first control and arriving from its second.
        case cubic(control1: Point, control2: Point, to: Point)
        /// Straight back to where the subpath started, joined there.
        case close
    }

    /// How a path is painted: filled, or stroked and drawn on as far as its trim.
    public enum Paint {
        case fill(Animated<Color>)
        case stroke(Stroke)

        public var color: Animated<Color> {
            switch self {
            case .fill(let color): color
            case .stroke(let stroke): stroke.color
            }
        }
        /// The same paint in another colour.
        public func colored(_ color: Animated<Color>) -> Paint {
            switch self {
            case .fill: .fill(color)
            case .stroke(let stroke):
                .stroke(Stroke(color: color, width: stroke.width, cap: stroke.cap, trim: stroke.trim))
            }
        }
    }

    /// A path's outline: its colour, how wide, its ends, and the fractions of it that show.
    public struct Stroke {
        public let color: Animated<Color>
        public let width: Animated<Distance>
        public let cap: Line.Cap
        public let trim: (from: Animated<Double>, to: Animated<Double>)
    }

    /// Where it starts, then its segments, in its view box.
    public let start: Point
    public let segments: [Segment]
    public let viewBox: Size
    /// The size it's drawn at: its view box's, unless it's given one.
    public private(set) var size: Size
    public private(set) var paint: Paint = .fill(.constant(.white))

    /// A path from SVG path data, in a view box from 0, 0 as big as `viewBox`: the `d` of an SVG `<path>` in an
    /// `<svg viewBox="0 0 24 24">`. Data that isn't SVG path data stops the program, as it can't be drawn.
    public init(_ data: String, in viewBox: Size) {
        guard let (start, segments) = PathData.segments(of: data) else {
            preconditionFailure("\"\(data)\" isn't SVG path data")
        }
        (self.start, self.segments, self.viewBox, size) = (start, segments, viewBox, viewBox)
    }

    /// A path from where it starts and its segments, in a view box from 0, 0 as big as `viewBox`.
    public init(start: Point, segments: [Segment], in viewBox: Size) {
        (self.start, self.segments, self.viewBox, size) = (start, segments, viewBox, viewBox)
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.path(self))] }

    /// Drawn at another size, its view box fitted inside it.
    public func size(_ size: Size) -> Path { changed { $0.size = size } }
    public func fill(_ color: some AnimatedConvertible<Color>) -> Path { changed { $0.paint = .fill(color.animated) } }
    public func fill(_ color: Color) -> Path { fill(Animated.constant(color)) }
    /// Its outline instead of its inside, joined round, as icon sets draw theirs.
    public func stroke(_ color: some AnimatedConvertible<Color>, width: Animated<Distance> = 2, cap: Line.Cap = .round)
        -> Stroked
    {
        Stroked(
            path: changed { $0.paint = .stroke(Stroke(color: color.animated, width: width, cap: cap, trim: (0, 1))) })
    }
    public func stroke(_ color: Color, width: Animated<Distance> = 2, cap: Line.Cap = .round) -> Stroked {
        stroke(Animated.constant(color), width: width, cap: cap)
    }

    /// A stroked path: one that can be drawn on.
    public struct Stroked: Element {
        let path: Path

        public var body: Elements { Elements(_nodes) }
        public var _nodes: [Node] { path._nodes }

        /// Shows only part of its outline, from 0 at its start to 1 at its end, across all its subpaths, as SwiftUI's
        /// `trim` and After Effects' Trim Paths do: tracks from 0 to 1 draw it on.
        public func trim(from start: Animated<Double> = 0, to end: Animated<Double> = 1) -> Stroked {
            guard case .stroke(let stroke) = path.paint else { return self }
            return Stroked(
                path: path.changed {
                    $0.paint = .stroke(
                        Stroke(color: stroke.color, width: stroke.width, cap: stroke.cap, trim: (start, end)))
                })
        }
        public func trim(from start: Track<Double>, to end: Track<Double>) -> Stroked {
            trim(from: .track(start), to: .track(end))
        }
        public func trim(from start: Track<Double>) -> Stroked { trim(from: .track(start)) }
        public func trim(to end: Track<Double>) -> Stroked { trim(to: .track(end)) }
    }

    private func changed(_ change: (inout Path) -> Void) -> Path {
        var path = self
        change(&path)
        return path
    }
}

/// SVG path data read into segments: every command, absolute and relative, with arcs as cubic curves.
enum PathData {
    static func segments(of data: String) -> (start: Point, segments: [Path.Segment])? {
        var reader = Reader(Array(data.unicodeScalars))
        var segments: [Path.Segment] = []
        var current = Point.zero
        var subpathStart = Point.zero
        // The last curve's second control, for the smooth curves that mirror it.
        var lastCubic: Point?
        var lastQuadratic: Point?
        var command: Unicode.Scalar?
        var first: Point?
        while true {
            reader.skipSeparators()
            guard !reader.atEnd else { break }
            if let letter = reader.letter() {
                command = letter
            } else if command == nil {
                return nil
            }
            guard let name = command else { return nil }
            let relative = name.properties.isLowercase
            func point(_ x: Double, _ y: Double) -> Point {
                relative ? Point(x: current.x + x, y: current.y + y) : Point(x: x, y: y)
            }
            var (nextCubic, nextQuadratic): (Point?, Point?) = (nil, nil)
            switch Character(name).lowercased() {
            case "m":
                guard let x = reader.number(), let y = reader.number() else { return nil }
                current = point(x, y)
                subpathStart = current
                if first == nil { first = current } else { segments.append(.move(to: current)) }
                // Pairs after a move's first are lines.
                command = relative ? "l" : "L"
            case "l":
                guard let x = reader.number(), let y = reader.number() else { return nil }
                current = point(x, y)
                segments.append(.line(to: current))
            case "h":
                guard let x = reader.number() else { return nil }
                current = Point(x: relative ? current.x + x : x, y: current.y)
                segments.append(.line(to: current))
            case "v":
                guard let y = reader.number() else { return nil }
                current = Point(x: current.x, y: relative ? current.y + y : y)
                segments.append(.line(to: current))
            case "c":
                guard let x1 = reader.number(), let y1 = reader.number(), let x2 = reader.number(),
                    let y2 = reader.number(), let x = reader.number(), let y = reader.number()
                else { return nil }
                let (control1, control2, end) = (point(x1, y1), point(x2, y2), point(x, y))
                segments.append(.cubic(control1: control1, control2: control2, to: end))
                (current, nextCubic) = (end, control2)
            case "s":
                guard let x2 = reader.number(), let y2 = reader.number(), let x = reader.number(),
                    let y = reader.number()
                else { return nil }
                let control1 = lastCubic.map { Point(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let (control2, end) = (point(x2, y2), point(x, y))
                segments.append(.cubic(control1: control1, control2: control2, to: end))
                (current, nextCubic) = (end, control2)
            case "q":
                guard let x1 = reader.number(), let y1 = reader.number(), let x = reader.number(),
                    let y = reader.number()
                else { return nil }
                let (control, end) = (point(x1, y1), point(x, y))
                segments.append(.quadratic(control: control, to: end))
                (current, nextQuadratic) = (end, control)
            case "t":
                guard let x = reader.number(), let y = reader.number() else { return nil }
                let control = lastQuadratic.map { Point(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let end = point(x, y)
                segments.append(.quadratic(control: control, to: end))
                (current, nextQuadratic) = (end, control)
            case "a":
                guard let rx = reader.number(), let ry = reader.number(), let rotation = reader.number(),
                    let large = reader.flag(), let sweep = reader.flag(), let x = reader.number(),
                    let y = reader.number()
                else { return nil }
                let end = point(x, y)
                segments += arc(
                    from: current, to: end, radii: (abs(rx), abs(ry)), rotation: rotation, large: large, sweep: sweep)
                current = end
            case "z":
                segments.append(.close)
                current = subpathStart
                // A close takes no numbers: what follows it is a new command.
                command = nil
            default: return nil
            }
            if first == nil { return nil }
            (lastCubic, lastQuadratic) = (nextCubic, nextQuadratic)
        }
        return first.map { ($0, segments) }
    }

    /// An elliptical arc as SVG draws it, as cubic curves of at most a quarter turn each: the arc's centre worked out
    /// from its ends as SVG's implementation notes do.
    static func arc(
        from start: Point, to end: Point, radii: (Double, Double), rotation degrees: Double, large: Bool, sweep: Bool
    ) -> [Path.Segment] {
        var (rx, ry) = radii
        guard rx > 0, ry > 0, start != end else { return start == end ? [] : [.line(to: end)] }
        let phi = Angle.degrees(degrees)
        let (cosPhi, sinPhi) = (phi.cosine, phi.sine)
        let (dx, dy) = ((start.x - end.x) / 2, (start.y - end.y) / 2)
        let (x1, y1) = (cosPhi * dx + sinPhi * dy, -sinPhi * dx + cosPhi * dy)
        // Radii too small to reach are scaled up until they do.
        let reach = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if reach > 1 { (rx, ry) = (rx * reach.squareRoot(), ry * reach.squareRoot()) }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        let factor = (large == sweep ? -1.0 : 1.0) * max(0, numerator / denominator).squareRoot()
        let (cx1, cy1) = (factor * rx * y1 / ry, -factor * ry * x1 / rx)
        let center = Point(
            x: cosPhi * cx1 - sinPhi * cy1 + (start.x + end.x) / 2,
            y: sinPhi * cx1 + cosPhi * cy1 + (start.y + end.y) / 2)
        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let length = (ux * ux + uy * uy).squareRoot() * (vx * vx + vy * vy).squareRoot()
            let value = Math.acos(min(1, max(-1, dot / length)))
            return ux * vy - uy * vx < 0 ? -value : value
        }
        let theta = angle(1, 0, (x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angle((x1 - cx1) / rx, (y1 - cy1) / ry, (-x1 - cx1) / rx, (-y1 - cy1) / ry)
        if !sweep, delta > 0 { delta -= 2 * .pi }
        if sweep, delta < 0 { delta += 2 * .pi }
        let count = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
        let step = delta / Double(count)
        // A quarter turn's cubic: its controls this far along the tangents.
        let handle = 4.0 / 3.0 * Math.tan(step / 4)
        func onEllipse(_ t: Double) -> (point: Point, tangent: Point) {
            let (cosT, sinT) = (Math.cos(t), Math.sin(t))
            let point = Point(
                x: center.x + rx * cosPhi * cosT - ry * sinPhi * sinT,
                y: center.y + rx * sinPhi * cosT + ry * cosPhi * sinT)
            let tangent = Point(
                x: -rx * cosPhi * sinT - ry * sinPhi * cosT, y: -rx * sinPhi * sinT + ry * cosPhi * cosT)
            return (point, tangent)
        }
        return (0..<count).map { index in
            let (a, b) = (theta + Double(index) * step, theta + Double(index + 1) * step)
            let (from, to) = (onEllipse(a), onEllipse(b))
            let last = index == count - 1
            return .cubic(
                control1: Point(x: from.point.x + handle * from.tangent.x, y: from.point.y + handle * from.tangent.y),
                control2: Point(x: to.point.x - handle * to.tangent.x, y: to.point.y - handle * to.tangent.y),
                to: last ? end : to.point)
        }
    }

    /// Reads path data's letters, numbers and flags, skipping the spaces and commas between them.
    struct Reader {
        let scalars: [Unicode.Scalar]
        var index = 0

        init(_ scalars: [Unicode.Scalar]) { self.scalars = scalars }

        var atEnd: Bool { index >= scalars.count }

        mutating func skipSeparators() {
            while index < scalars.count, scalars[index] == "," || scalars[index].properties.isWhitespace { index += 1 }
        }

        mutating func letter() -> Unicode.Scalar? {
            guard index < scalars.count, scalars[index].properties.isAlphabetic, scalars[index] != "e",
                scalars[index] != "E"
            else { return nil }
            defer { index += 1 }
            return scalars[index]
        }

        /// A flag of an arc: one digit, 0 or 1, which needs nothing after it.
        mutating func flag() -> Bool? {
            skipSeparators()
            guard index < scalars.count, scalars[index] == "0" || scalars[index] == "1" else { return nil }
            defer { index += 1 }
            return scalars[index] == "1"
        }

        /// A number: a sign, digits with one point at most, and an exponent. A second point starts the next number,
        /// as SVG's path data allows: `0.5.5` is 0.5 then 0.5.
        mutating func number() -> Double? {
            skipSeparators()
            let begin = index
            if index < scalars.count, scalars[index] == "+" || scalars[index] == "-" { index += 1 }
            var (digits, point) = (false, false)
            while index < scalars.count {
                let scalar = scalars[index]
                if ("0"..."9").contains(scalar) {
                    digits = true
                } else if scalar == ".", !point {
                    point = true
                } else {
                    break
                }
                index += 1
            }
            if digits, index < scalars.count, scalars[index] == "e" || scalars[index] == "E" {
                var look = index + 1
                if look < scalars.count, scalars[look] == "+" || scalars[look] == "-" { look += 1 }
                if look < scalars.count, ("0"..."9").contains(scalars[look]) {
                    index = look
                    while index < scalars.count, ("0"..."9").contains(scalars[index]) { index += 1 }
                }
            }
            guard digits else {
                index = begin
                return nil
            }
            return Double(String(String.UnicodeScalarView(scalars[begin..<index])))
        }
    }
}
