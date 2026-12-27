public import BlinkLayout

/// An outline drawn into pixels, black and white: how the SVG renderer sees a layer's shape, since an SVG has no
/// pixels until a browser shows it. Drawn once, where the drawing is written: paths filled by the nonzero rule,
/// strokes as wide as they are, placed outlines where they're placed, unions together, intersections where both
/// cover. A pixel is covered where its middle is.
public struct Coverage {
    /// Where its top left pixel's corner is, in the space it's drawn in, and how many pixels a point.
    public let origin: Point
    public let columns: Int
    public let rows: Int
    public let pixels: Double
    public internal(set) var covered: [Bool]

    /// Pixels already known to be covered or not, row by row from the top left: from a picture's opacity.
    public init(origin: Point, columns: Int, rows: Int, pixels: Double, covered: [Bool]) {
        precondition(covered.count == columns * rows, "coverage has every pixel")
        (self.origin, self.columns, self.rows, self.pixels, self.covered) = (origin, columns, rows, pixels, covered)
    }

    public init(origin: Point, width: Double, height: Double, pixels: Double) {
        (self.origin, self.pixels) = (origin, pixels)
        (columns, rows) = (max(1, Int((width * pixels).rounded(.up))), max(1, Int((height * pixels).rounded(.up))))
        covered = Array(repeating: false, count: columns * rows)
    }

    /// The part of it that holds all that's covered and so many points around that, as far as it goes; all of it when
    /// nothing's covered. What a shape leaves empty in its frame is nothing to make a map of, or to work glass out
    /// over.
    public func trimmed(keeping margin: Double) -> Coverage {
        let held = (0..<rows).filter { row in covered[(row * columns)..<((row + 1) * columns)].contains(true) }
        guard let top = held.first, let bottom = held.last else { return self }
        let across = (0..<columns).filter { column in (top...bottom).contains { covered[$0 * columns + column] } }
        guard let left = across.first, let right = across.last else { return self }
        let around = Int((margin * pixels).rounded(.up))
        let (xs, ys) = (
            max(0, left - around)...min(columns - 1, right + around),
            max(0, top - around)...min(rows - 1, bottom + around)
        )
        return Coverage(
            origin: Point(
                x: origin.x + Double(xs.lowerBound) / pixels, y: origin.y + Double(ys.lowerBound) / pixels),
            columns: xs.count, rows: ys.count, pixels: pixels,
            covered: ys.flatMap { row in covered[(row * columns + xs.lowerBound)...(row * columns + xs.upperBound)] })
    }

    /// A pixel's middle, in the space it's drawn in.
    public func middle(_ column: Int, _ row: Int) -> Point {
        Point(x: origin.x + (Double(column) + 0.5) / pixels, y: origin.y + (Double(row) + 0.5) / pixels)
    }

    /// Paths filled by the nonzero rule, row by row: where their edges cross each row, which way, and covered
    /// wherever they've wound round.
    public mutating func fill(_ paths: [Layer.Path], _ place: Layer.Transform) {
        let edges = paths.flatMap { Self.edges(of: $0, place) }
        // One list, for each row again.
        var crossings: [(x: Double, winding: Int)] = []
        for row in 0..<rows {
            let y = middle(0, row).y
            crossings.removeAll(keepingCapacity: true)
            for (a, b) in edges where (a.y <= y) != (b.y <= y) {
                crossings.append((a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y), b.y > a.y ? 1 : -1))
            }
            crossings.sort { $0.x < $1.x }
            var winding = 0
            for (index, crossing) in crossings.enumerated() {
                winding += crossing.winding
                guard winding != 0, index + 1 < crossings.count else { continue }
                let from = max(0, Int(((crossing.x - origin.x) * pixels - 0.5).rounded(.up)))
                let to = min(columns - 1, Int(((crossings[index + 1].x - origin.x) * pixels - 0.5).rounded(.down)))
                if from <= to { for column in from...to { covered[row * columns + column] = true } }
            }
        }
    }

    /// Paths stroked as wide as given: every pixel whose middle is within half the width of them.
    public mutating func stroke(_ paths: [Layer.Path], width: Double, _ place: Layer.Transform) {
        let half = width * place.scale / 2
        guard half > 0 else { return }
        for (a, b) in paths.flatMap({ Self.edges(of: $0, place, closing: false) }) {
            let (left, right) = (min(a.x, b.x) - half, max(a.x, b.x) + half)
            let (top, bottom) = (min(a.y, b.y) - half, max(a.y, b.y) + half)
            let (firstColumn, lastColumn) = (
                max(0, Int((left - origin.x) * pixels)), min(columns - 1, Int((right - origin.x) * pixels))
            )
            let (firstRow, lastRow) = (
                max(0, Int((top - origin.y) * pixels)), min(rows - 1, Int((bottom - origin.y) * pixels))
            )
            // All of it can be past the area.
            guard firstColumn <= lastColumn, firstRow <= lastRow else { continue }
            let (dx, dy) = (b.x - a.x, b.y - a.y)
            let length = dx * dx + dy * dy
            for row in firstRow...lastRow {
                for column in firstColumn...lastColumn {
                    let p = middle(column, row)
                    let t = length > 0 ? max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length)) : 0
                    let (x, y) = (a.x + t * dx - p.x, a.y + t * dy - p.y)
                    if x * x + y * y <= half * half { covered[row * columns + column] = true }
                }
            }
        }
    }

    /// A path as straight edges, placed: curves in short steps, each subpath closed when filling.
    private static func edges(of path: Layer.Path, _ place: Layer.Transform, closing: Bool = true) -> [(
        Point, Point
    )] {
        var edges: [(Point, Point)] = []
        var (first, last) = (place(path.start), place(path.start))
        func to(_ point: Point) {
            edges.append((last, point))
            last = point
        }
        func curve(_ steps: Int, _ point: (Double) -> Point) {
            for step in 1...steps { to(place(point(Double(step) / Double(steps)))) }
        }
        // Where it is, and where the part it's in began, before they're placed.
        var (unplaced, began) = (path.start, path.start)
        for segment in path.segments {
            switch segment {
            case .move(let point):
                if closing { to(first) }
                (first, last, unplaced, began) = (place(point), place(point), point, point)
            case .line(let point):
                to(place(point))
                unplaced = point
            case .quadratic(let control, let end):
                let start = unplaced
                curve(12) { t in
                    let u = 1 - t
                    return Point(
                        x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                        y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
                }
                unplaced = end
            case .cubic(let control1, let control2, let end):
                let start = unplaced
                curve(16) { t in
                    let u = 1 - t
                    let (a, b, c, d) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                    return Point(
                        x: a * start.x + b * control1.x + c * control2.x + d * end.x,
                        y: a * start.y + b * control1.y + c * control2.y + d * end.y)
                }
                unplaced = end
            case .close:
                to(first)
                unplaced = began
            }
        }
        if closing { to(first) }
        return edges
    }
}

extension Coverage {
    /// An outline drawn in, placed.
    public mutating func draw(_ outline: Layer.Outline, _ place: Layer.Transform = .identity) {
        switch outline {
        case .rect(let size, let radius): fill([.rounded(size, radius: radius)], place)
        case .path(let path): fill([path], place)
        case .stroke(let path, let width): stroke([path], width: width, place)
        case .placed(let held, let placement): draw(held, place.after(placement))
        case .union(let outlines): for each in outlines { draw(each, place) }
        case .intersection(let first, let second):
            let blank = Coverage(
                origin: origin, width: Double(columns) / pixels, height: Double(rows) / pixels, pixels: pixels)
            var (one, other) = (blank, blank)
            one.draw(first, place)
            other.draw(second, place)
            for index in covered.indices where one.covered[index] && other.covered[index] { covered[index] = true }
        }
    }
}
