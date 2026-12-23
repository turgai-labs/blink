public import Elementary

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
    func clipped(to paths: Keys<Layer.Path>, _ look: [SVGRenderer.Attribute]) -> String {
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
        func number(_ value: Double) -> String { Format.number(value) }
        return SVGRenderer.element(
            "rect",
            [
                .plain(
                    "x=\"\(number(left - 1))\" y=\"\(number(top - 1))\" width=\"\(number(right - left + 2))\" "
                        + "height=\"\(number(bottom - top + 2))\"")
            ] + look + [
                attribute(
                    "clip-path",
                    paths.map { "path(\"\(Format.path($0).replacing(",", with: " "))\") view-box" })
            ])
    }
}
