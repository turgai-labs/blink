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

    /// The property that says how opaque what a page fades is, and what makes it a number CSS can go through.
    static let shown = "--blink-shown"
    static let shownRule = "@property \(shown){syntax:\"<number>\";inherits:false;initial-value:1}"

    /// How far through its scrolling a scene is, for a page's script to read.
    static let at = "--blink-at"
    static let atRule =
        "@property \(at){syntax:\"<number>\";inherits:false;initial-value:0}@keyframes blink-at{from{\(at):0}to{\(at):1}}"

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
        let name = "blink-\(Format.hash(body))"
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
            ("stroke-dashoffset", _), ("visibility", _), ("display", _), ("mask", _), ("clip-path", _),
            (Self.shown, _):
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
