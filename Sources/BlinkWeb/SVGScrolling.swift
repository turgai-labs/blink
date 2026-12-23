public import Elementary

/// A section of a page whose scrolling a scene follows: taller than the window, with what follows it held in place inside.
/// The scene starts as the section fills the window and ends as it's about to leave it.
public struct ScrollSection: Hashable, Sendable {
    public let name: String

    /// A section by a name of its own in the page: letters, digits and dashes, as CSS names a timeline.
    public init(_ name: String) {
        precondition(
            !name.isEmpty && name.unicodeScalars.allSatisfy { Self.isAllowed($0) },
            "a scroll section's name is letters, digits and dashes")
        self.name = name
    }

    /// The timeline its scrolling is in CSS, for a page's own styles to follow too.
    public var timeline: String { "--\(name)" }

    /// How what follows it is animated in CSS.
    var animation: String {
        "animation:linear both;animation-timeline:\(timeline);animation-range:contain 0% contain 100%"
    }

    private static func isAllowed(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "-" || scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
    }
}

extension HTMLAttribute where Tag: HTMLTrait.Attributes.Global {
    /// Makes an element the section that scenes playing `.scrolling` follow.
    public static func follows(_ section: ScrollSection) -> Self {
        .style("view-timeline-name:\(section.timeline)")
    }
}

extension SVGRenderer {
    /// How a drawing plays in a page.
    public enum Playing: Hashable {
        /// By itself, starting again when it ends.
        case loop
        /// By itself, holding the last of it.
        case once
        /// With a section of the page: forwards as it's scrolled down, back as it's scrolled up. Moved by CSS, with no
        /// script; what CSS can't move in every browser stops the drawing with a message.
        case scrolling(ScrollSection)
    }

    /// An attribute's course as CSS writes it: a property's values, each at a share of the time or the scrolling it's over.
    struct CSSCourse {
        struct Step {
            let percent: Double
            let value: String
            /// The curve to the next value; a straight line without one.
            let easing: String?
        }
        let name: String
        /// Which transform its values are of; none when they're written as CSS takes them already.
        let transform: String?
        let steps: [Step]
        /// The layer it's drawn for, to name when CSS can't move it.
        let layer: Identity?

        /// Two values at one moment, a jump, are this far apart, as CSS keeps only the last of those at one share.
        static var instant: Double { 0.001 }

        init(_ name: String, transform: String? = nil, _ keys: Keys<String>, length: Length, layer: Identity?) {
            // As it's written, so moments that would be written the same are taken as the same.
            func percent(_ moment: Moment) -> Double {
                guard length.seconds > 0 else { return 0 }
                return (min(1, max(0, moment.seconds / length.seconds)) * 100_000).rounded() / 1000
            }
            var steps: [Step] = []
            for index in keys.values.indices {
                let at = percent(keys.moments[index])
                let easing = index < keys.curves.count && keys.curves[index] != .linear ? keys.curves[index] : nil
                let step = Step(
                    percent: at, value: keys.values[index],
                    easing: easing.map { "cubic-bezier(\(Format.spline($0).replacing(" ", with: ",")))" })
                // What it was before a jump, just before it; nothing before the start, or between two jumps at once.
                if let last = steps.last, last.percent == at {
                    steps.removeLast()
                    if at > 0, last.value != step.value, steps.last?.percent != at - Self.instant {
                        steps.append(Step(percent: at - Self.instant, value: last.value, easing: nil))
                    }
                }
                // Held, only its first and last moments.
                if steps.count > 1, steps[steps.count - 1].value == step.value,
                    steps[steps.count - 2].value == step.value
                {
                    steps.removeLast()
                }
                steps.append(step)
            }
            self.init(name: name, transform: transform, steps: steps, layer: layer)
        }

        /// Each value from its moment on.
        init(stepping name: String, _ steps: [(Moment, String)], length: Length, layer: Identity?) {
            self.init(
                name: name, transform: nil,
                steps: steps.map { moment, value in
                    Step(percent: min(100, moment.seconds / length.seconds * 100), value: value, easing: "step-end")
                }, layer: layer)
        }

        private init(name: String, transform: String?, steps: [Step], layer: Identity?) {
            (self.name, self.transform, self.steps, self.layer) = (name, transform, steps, layer)
        }

        /// Its values as CSS keyframes on an element, by a name that's theirs alone: the same in two drawings of a page
        /// only for the same keyframes.
        func keyframes(on tag: String) -> (name: String, rule: String) {
            var written = steps.map { step in
                "\(Format.number(step.percent, decimals: 3))%{\(name):\(value(step.value, on: tag))"
                    + (step.easing.map { ";animation-timing-function:\($0)" } ?? "") + "}"
            }
            // What's before its first and after its last value is that value, not the element's own.
            if let first = steps.first, first.percent > 0 {
                written.insert("0%{\(name):\(value(first.value, on: tag))}", at: 0)
            }
            if let last = steps.last, last.percent < 100 { written.append("to{\(name):\(value(last.value, on: tag))}") }
            let body = written.joined()
            let name = "blink-\(SVGRenderer.Format.hash(body))"
            return (name, "@keyframes \(name){\(body)}")
        }

        /// One of SVG's transforms as CSS writes it.
        static func function(_ transform: String, _ value: String) -> String {
            switch transform {
            case "translate":
                "translate(\(value.split(separator: ",").map { "\($0)px" }.joined(separator: ",")))"
            case "rotate": "rotate(\(value)deg)"
            default: "scale(\(value))"
            }
        }

        func value(_ value: String, on tag: String) -> String {
            switch (name, tag) {
            case ("transform", _):
                return transform.map { Self.function($0, value) } ?? value
            case ("x", "rect"), ("y", "rect"), ("width", "rect"), ("height", "rect"), ("rx", "rect"),
                ("stroke-width", _):
                return "\(value)px"
            case ("translate", _), ("rotate", _), ("scale", _), ("opacity", _), ("fill", _), ("fill-opacity", _),
                ("stroke", _), ("stop-color", _),
                ("stroke-dasharray", _),
                ("stroke-dashoffset", _), ("visibility", _), ("display", _), ("mask", _), ("clip-path", _):
                return value
            default:
                let what =
                    switch (name, tag) {
                    case ("stdDeviation", "feGaussianBlur"): "a blur, or glass, that changes how much it blurs"
                    case (_, "feDropShadow"): "a shadow that changes"
                    case ("d", _), ("points", _): "a line or an edge whose path changes"
                    case ("startOffset", _): "text that moves along a path"
                    case (_, "linearGradient"): "a gradient across something that changes its size"
                    default: "glass that changes its size, shape or tint"
                    }
                preconditionFailure(
                    "\(layer.map { "\($0): " } ?? "")\(what) can't follow a page's scrolling, as not every browser "
                        + "moves it with CSS")
            }
        }
    }
}

extension SVGRenderer {
    /// What a drawing moves with a page's section: the section, and the keyframes of everything that follows it, each
    /// once, gathered as it's drawn.
    final class Scrolling {
        private let section: ScrollSection
        private var keyframes: [String] = []
        private var names: Set<String> = []

        init(_ section: ScrollSection) { self.section = section }

        /// The class of every element that moves with the section.
        var className: String { "blink-follows-\(section.name)" }

        /// A course's keyframes on an element, by name.
        func name(of course: CSSCourse, on tag: String) -> String {
            let (name, rule) = course.keyframes(on: tag)
            if names.insert(name).inserted { keyframes.append(rule) }
            return name
        }

        /// The style of what it moves, then all the keyframes.
        var rules: [String] {
            [".\(className){\(section.animation)}"] + keyframes
        }
    }
}

extension SVGRenderer.Drawing {
    /// A filled outline that changes: Safari moves a clip's path with CSS, not a path's own. A rectangle over all it ever
    /// covers, clipped to it.
    func clipped(to paths: SVGRenderer.Keys<Layer.Path>, _ look: [SVGRenderer.Attribute]) -> String {
        let points = paths.values.flatMap { path in
            [path.start]
                + path.segments.flatMap { segment -> [Point] in
                    switch segment {
                    case .move(let to), .line(let to): [to]
                    case .quadratic(let control, let to): [control, to]
                    case .cubic(let control1, let control2, let to): [control1, control2, to]
                    case .close: []
                    }
                }
        }
        let (left, right) = (points.map(\.x).min() ?? 0, points.map(\.x).max() ?? 0)
        let (top, bottom) = (points.map(\.y).min() ?? 0, points.map(\.y).max() ?? 0)
        func number(_ value: Double) -> String { SVGRenderer.Format.number(value) }
        return SVGRenderer.element(
            "rect",
            [
                .plain(
                    "x=\"\(number(left - 1))\" y=\"\(number(top - 1))\" width=\"\(number(right - left + 2))\" "
                        + "height=\"\(number(bottom - top + 2))\"")
            ] + look + [
                attribute(
                    "clip-path",
                    paths.map { "path(\"\(SVGRenderer.Format.path($0).replacing(",", with: " "))\") view-box" })
            ])
    }
}
