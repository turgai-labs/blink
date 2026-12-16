@_exported public import Blink
public import Elementary

/// Scenes as SVG drawings that animate themselves with SVG's own animation: no JavaScript, looping.
///
/// Each track's moves become spline animations with the same curves, so they play exactly, not as samples. Springs and
/// functions of time are sampled; inputs take the values given.
public enum SVG {
    /// How often a spring or a function of time is sampled.
    public struct SamplesPerSecond: Sendable, Hashable, ExpressibleByIntegerLiteral {
        public let count: Int

        public init?(_ count: Int) {
            guard count > 0 else { return nil }
            self.count = count
        }
        public init(integerLiteral count: Int) {
            precondition(count > 0, "sampling takes at least one sample a second")
            self.count = count
        }
    }

    /// A scene's drawing, as SVG markup.
    public static func drawing(of scene: Blink.Scene, inputs: Inputs = .none, sampling: SamplesPerSecond = 30) -> String
    {
        let drawing = Drawing(length: scene.length, sampling: sampling, inputs: inputs)
        let filters = blurs(in: scene.marks).sorted().map {
            "<filter id=\"blink-blur-\($0)\" x=\"-50%\" y=\"-50%\" width=\"200%\" height=\"200%\"><feGaussianBlur stdDeviation=\"\($0)\"/></filter>"
        }
        let (width, height) = (Format.number(scene.size.width.points), Format.number(scene.size.height.points))
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(width) \(height)\" "
            + "style=\"font-family: system-ui, -apple-system, sans-serif\">"
            + "<defs>\(filters.joined())</defs>"
            + "<rect width=\"\(width)\" height=\"\(height)\" fill=\"\(Format.color(scene.background))\"/>"
            + scene.marks.map { drawing.mark($0, start: .start) }.joined() + "</svg>"
    }

    /// The blur radii a scene's glows need, each defined once as a filter.
    static func blurs(in marks: [Mark]) -> Set<Int> {
        marks.reduce(into: Set<Int>()) { radii, mark in
            switch mark {
            case .box(let box): if let glow = box.glow { radii.insert(Int(glow.radius.points.rounded())) }
            case .text: break
            case .group(let group): radii.formUnion(blurs(in: group.marks))
            case .run(let run): radii.formUnion(blurs(in: run.marks))
            }
        }
    }
}

/// A scene's drawing as an Elementary component, to place in a page.
public struct SceneSVG: HTML {
    public let scene: Blink.Scene
    public let inputs: Inputs

    public init(_ scene: Blink.Scene, inputs: Inputs = .none) { (self.scene, self.inputs) = (scene, inputs) }
    public var body: some HTML { HTMLRaw(SVG.drawing(of: scene, inputs: inputs)) }
}

extension SVG {
    /// A value's course over the whole scene: moments from its start to its end, a value at each, and the curve into
    /// each value after the first.
    struct Keys<Value> {
        let moments: [Moment]
        let values: [Value]
        let curves: [Bezier]

        static func constant(_ value: Value) -> Keys { Keys(moments: [.start], values: [value], curves: []) }
        func map<Other>(_ transform: (Value) -> Other) -> Keys<Other> {
            Keys<Other>(moments: moments, values: values.map(transform), curves: curves)
        }
        func adding(_ moment: Moment, _ value: Value, _ curve: Bezier) -> Keys {
            Keys(moments: moments + [moment], values: values + [value], curves: curves + [curve])
        }
    }

    /// An attribute as its element starts with it, and the animation it carries inside the element when it changes.
    struct Attribute {
        let fixed: String
        let animation: String?

        static func plain(_ fixed: String) -> Attribute { Attribute(fixed: fixed, animation: nil) }
    }

    /// An element with its attributes, the animations they carry, then what it holds.
    static func element(_ tag: String, _ attributes: [Attribute], holding content: String = "") -> String {
        "<\(tag)\(attributes.map { " " + $0.fixed }.joined())>\(attributes.compactMap(\.animation).joined())\(content)</\(tag)>"
    }

    /// Writes marks as SVG for one scene: how long it lasts, how finely to sample, and the inputs.
    struct Drawing {
        let length: Length
        let sampling: SamplesPerSecond
        let inputs: Inputs
        /// A step too short to see, to put two values at one moment: a jump.
        static let instant: Length = 0.0001

        /// A mark, whose time begins at `start` in the scene.
        func mark(_ mark: Mark, start: Moment) -> String {
            switch mark {
            case .box(let box): return self.box(box, start: start)
            case .text(let text): return self.text(text, start: start)
            case .group(let group):
                let inner = group.marks.map { self.mark($0, start: start) }.joined()
                let scaled = element(
                    "g", [transform("scale", keys(group.scale, start: start).map { Format.number($0.factor) })],
                    holding: inner)
                let moved = element(
                    "g", [transform("translate", keys(group.offset, start: start).map(Format.point))], holding: scaled)
                return element(
                    "g", [attribute("opacity", keys(group.opacity, start: start).map { Format.number($0.value) })],
                    holding: moved)
            case .run(let run):
                let runStart = start + run.start.sinceStart
                let inner = run.marks.map { self.mark($0, start: runStart) }.joined()
                let cut: Moment? =
                    switch run.end {
                    case .withHolder: nil
                    case .after(let lasting): runStart + lasting
                    }
                return element("g", visibility(from: runStart, until: cut), holding: inner)
            }
        }

        private func box(_ box: Box, start: Moment) -> String {
            let size = keys(box.size, start: start)
            let shape = [
                attribute("x", size.map { Format.number(-$0.width.points / 2) }),
                attribute("y", size.map { Format.number(-$0.height.points / 2) }),
                attribute("width", size.map { Format.number($0.width.points) }),
                attribute("height", size.map { Format.number($0.height.points) }),
                attribute("rx", keys(box.radius, start: start).map { Format.number($0.points) }),
            ]
            let paint: [Attribute] =
                switch box.paint {
                case .fill(let color): [attribute("fill", keys(color, start: start).map(Format.color))]
                case .stroke(let color, let width):
                    [
                        .plain("fill=\"none\""), attribute("stroke", keys(color, start: start).map(Format.color)),
                        attribute("stroke-width", keys(width, start: start).map { Format.number($0.points) }),
                    ]
                }
            let glow = box.glow.map { light in
                element(
                    "rect",
                    shape + [
                        attribute("fill", keys(light.color, start: start).map(Format.color)),
                        attribute("opacity", keys(light.opacity, start: start).map { Format.number($0.value) }),
                        .plain("filter=\"url(#blink-blur-\(Int(light.radius.points.rounded())))\""),
                    ])
            }
            return element(
                "g",
                [
                    transform("translate", keys(box.center, start: start).map(Format.point)),
                    attribute("opacity", keys(box.opacity, start: start).map { Format.number($0.value) }),
                ],
                holding: (glow ?? "") + element("rect", shape + paint))
        }

        private func text(_ text: Text, start: Moment) -> String {
            let anchor =
                switch text.anchor {
                case .leading: "start"
                case .center: "middle"
                case .trailing: "end"
                }
            let weight =
                switch text.font.weight {
                case .regular: 400
                case .medium: 500
                case .semibold: 600
                case .bold: 700
                case .heavy: 800
                }
            let look: [Attribute] = [
                .plain("text-anchor=\"\(anchor)\" dominant-baseline=\"central\""),
                .plain("font-size=\"\(Format.number(text.font.size.points))\" font-weight=\"\(weight)\""),
                attribute("fill", keys(text.color, start: start).map(Format.color)),
                attribute("opacity", keys(text.opacity, start: start).map { Format.number($0.value) }),
            ]
            return element(
                "g", [transform("translate", keys(text.position, start: start).map(Format.point))],
                holding: element("text", look, holding: Format.escaped(text.string)))
        }

        // MARK: Attributes

        private func attribute(_ name: String, _ course: Keys<String>) -> Attribute {
            let keys = collapsed(course)
            return Attribute(
                fixed: "\(name)=\"\(keys.values[0])\"",
                animation: keys.values.count > 1 ? "<animate attributeName=\"\(name)\"\(timing(keys))/>" : nil)
        }

        private func transform(_ type: String, _ course: Keys<String>) -> Attribute {
            let keys = collapsed(course)
            return Attribute(
                fixed: "transform=\"\(type)(\(keys.values[0]))\"",
                animation: keys.values.count > 1
                    ? "<animateTransform attributeName=\"transform\" type=\"\(type)\"\(timing(keys))/>" : nil)
        }

        /// Shows what's inside only from a run's start until its cut.
        private func visibility(from start: Moment, until cut: Moment?) -> [Attribute] {
            let opening: [(Moment, String)] =
                start > .start ? [(.start, "hidden"), (start, "visible")] : [(.start, "visible")]
            let closing: [(Moment, String)] = cut.map { $0 < length.fromStart ? [($0, "hidden")] : [] } ?? []
            let steps = opening + closing
            guard steps.count > 1 else { return [] }
            return [
                Attribute(
                    fixed: "visibility=\"\(steps[0].1)\"",
                    animation:
                        "<animate attributeName=\"visibility\" values=\"\(steps.map(\.1).joined(separator: ";"))\" "
                        + "keyTimes=\"\(steps.map { keyTime($0.0) }.joined(separator: ";"))\" calcMode=\"discrete\" "
                        + "dur=\"\(Format.number(length.seconds))s\" repeatCount=\"indefinite\"/>")
            ]
        }

        private func timing(_ keys: Keys<String>) -> String {
            " values=\"\(keys.values.joined(separator: ";"))\" keyTimes=\"\(keys.moments.map(keyTime).joined(separator: ";"))\""
                + " keySplines=\"\(keys.curves.map(Format.spline).joined(separator: ";"))\" calcMode=\"spline\""
                + " dur=\"\(Format.number(length.seconds))s\" repeatCount=\"indefinite\""
        }

        private func keyTime(_ moment: Moment) -> String {
            Format.number(length.seconds > 0 ? min(1, moment.seconds / length.seconds) : 0, decimals: 4)
        }

        /// A course that never changes, as its one value.
        private func collapsed(_ keys: Keys<String>) -> Keys<String> {
            Set(keys.values).count == 1 ? .constant(keys.values[0]) : keys
        }

        // MARK: Courses

        /// A property's course over the scene, for a mark whose time begins at `start`.
        func keys<Value>(_ animated: Animated<Value>, start: Moment) -> Keys<Value> {
            switch animated {
            case .constant(let value): return .constant(value)
            case .input(let key): return .constant(inputs[key])
            case .function(let function):
                return sampled(from: .start, to: length.fromStart) { function($0.since(start)?.fromStart ?? .start) }
            case .track(let track):
                let opened =
                    start > .start
                    ? Keys.constant(track.start).adding(start, track.start, .linear) : .constant(track.start)
                let course = track.moves.reduce((keys: opened, from: track.start, at: start)) { course, move in
                    (
                        keys: course.at < length.fromStart
                            ? self.adding(
                                move, from: course.from, at: course.at, of: track, start: start, to: course.keys)
                            : course.keys, from: move.to, at: course.at + move.length
                    )
                }
                let last = course.keys.moments[course.keys.moments.count - 1]
                return last < length.fromStart ? course.keys.adding(length.fromStart, track.end, .linear) : course.keys
            }
        }

        /// One move of a track added to its course: as one curve when SVG can draw it, in pieces when it can't.
        private func adding<Value>(
            _ move: Track<Value>.Move, from: Value, at moment: Moment, of track: Track<Value>, start: Moment,
            to keys: Keys<Value>
        ) -> Keys<Value> {
            let finish = moment + move.length
            let fits = !(length.fromStart < finish)
            let straight: Bool =
                switch move.route {
                case .straight: true
                case .through, .smooth: false
                }
            switch move.curve {
            case _ where move.length == .zero:
                return keys.adding(moment + Self.instant, move.to, .linear)
            case .hold where fits:
                return keys.adding(
                    moment + (Length(seconds: move.length.seconds - Self.instant.seconds) ?? .zero), from, .linear
                )
                .adding(finish, move.to, .linear)
            case .bezier(let curve) where fits && straight:
                return keys.adding(finish, move.to, curve)
            default:
                // A spring, a bent or smooth move, which go beyond what one SVG timing curve can say, or a move the
                // scene ends in the middle of.
                let stop = fits ? finish : length.fromStart
                return (1...pieces(from: moment, to: stop)).reduce(keys) { keys, index in
                    let at = sampledMoment(index, from: moment, to: stop)
                    return keys.adding(at, track.value(at: at.since(start)?.fromStart ?? .start), .linear)
                }
            }
        }

        private func sampled<Value>(from: Moment, to: Moment, _ value: (Moment) -> Value) -> Keys<Value> {
            let count = pieces(from: from, to: to)
            return (1...count).reduce(Keys(moments: [from], values: [value(from)], curves: [])) { keys, index in
                let at = sampledMoment(index, from: from, to: to)
                return keys.adding(at, value(at), .linear)
            }
        }

        private func pieces(from: Moment, to: Moment) -> Int {
            max(2, Int(((to.since(from) ?? .zero).seconds * Double(sampling.count)).rounded(.up)))
        }

        private func sampledMoment(_ index: Int, from: Moment, to: Moment) -> Moment {
            let span = (to.since(from) ?? .zero).seconds
            return from + (Length(seconds: span * Double(index) / Double(pieces(from: from, to: to))) ?? .zero)
        }
    }

    /// How values are written in SVG: plain numbers, sRGB hex colours, escaped text. Standard library only, so it
    /// works the same on every platform.
    enum Format {
        /// A number with at most `decimals` decimals, and none it doesn't need.
        static func number(_ value: Double, decimals: Int = 2) -> String {
            let unit = (0..<decimals).reduce(1) { scale, _ in scale * 10 }
            let scaled = (value * Double(unit)).rounded()
            guard scaled.isFinite, Swift.abs(scaled) < 9e15 else { return "0" }
            let whole = Int(scaled)
            guard whole != 0 else { return "0" }
            let (integer, fraction) = (Swift.abs(whole) / unit, Swift.abs(whole) % unit)
            let sign = whole < 0 ? "-" : ""
            guard fraction > 0 else { return sign + String(integer) }
            let digits = String(fraction)
            let padded = String(repeating: "0", count: decimals - digits.count) + digits
            return sign + String(integer) + "." + padded.reversed().drop { $0 == "0" }.reversed()
        }

        static func point(_ point: Point) -> String { number(point.x) + "," + number(point.y) }

        static func spline(_ curve: Bezier) -> String {
            [curve.x1, curve.y1, curve.x2, curve.y2].map { number($0, decimals: 3) }.joined(separator: " ")
        }

        /// A colour as sRGB hex, which browsers animate everywhere. Colours more vivid than sRGB are brought inside it.
        static func color(_ color: Blink.Color) -> String {
            let c = color.sRGB
            func byte(_ v: Double) -> String {
                let text = String(Int((min(max(v, 0), 1) * 255).rounded()), radix: 16)
                return text.count == 1 ? "0" + text : text
            }
            return "#" + byte(c.red) + byte(c.green) + byte(c.blue)
                + (color.alpha.value < 1 ? byte(color.alpha.value) : "")
        }

        static func escaped(_ text: String) -> String {
            text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
        }
    }
}
