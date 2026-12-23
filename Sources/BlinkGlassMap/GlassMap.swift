public import BlinkLayout

/// The map a pane of glass is bent and lit by, made from what its shape covers, as the Metal glass makes its own from
/// its shape's pixels: each covered pixel's distance from the nearest uncovered one found exactly, by Felzenszwalb's
/// transform; that smoothed and its slope taken, which way the edge faces; then bending and light from the measured
/// tables, and outside, how dark the line along the edge is. Plain pixels, in the standard library only, for any
/// output to draw with as its engine does: as a picture in a page, an image, a texture.
public struct GlassMap {
    /// Where its top left pixel's corner is, in the space its shape is in, and how many pixels a point.
    public let origin: Point
    public let columns: Int
    public let rows: Int
    public let pixels: Double
    /// Three bytes a pixel, rows from the top: red and green how far in to read, across and down, a half for none,
    /// over twice `reach`; blue the light along the edge, doubled.
    public let bending: [UInt8]
    /// One byte a pixel: how dark the line just outside the edge is there.
    public let outline: [UInt8]
    /// The radius in points of the biggest circle inside its shape: how big the glass is, which its softening goes by.
    public let inner: Double

    /// How far in, in points, bending reads at most: what the map's red and green are fractions of, doubled.
    public static let reach: Double = GlassOptics.farthestShift

    /// How big it is, in points.
    public var size: Size {
        Size(width: Distance(clamping: Double(columns) / pixels), height: Distance(clamping: Double(rows) / pixels))
    }

    /// The map of an outline over a frame this big and a margin around it; none when it covers nothing.
    public init?(_ outline: Layer.Outline, frame: Size, optics: GlassOptics, margin: Double = 2, pixels: Double = 2) {
        var coverage = Coverage(
            origin: Point(x: -margin, y: -margin), width: frame.width.points + 2 * margin,
            height: frame.height.points + 2 * margin, pixels: pixels)
        coverage.draw(outline)
        self.init(coverage, optics: optics)
    }

    /// The map of what's covered, lit as a kind of glass is; none when nothing is.
    public init?(_ coverage: Coverage, optics: GlassOptics) {
        let (columns, rows, inside, pixels) = (coverage.columns, coverage.rows, coverage.covered, coverage.pixels)
        guard columns > 2, rows > 2, inside.contains(true) else { return nil }
        // Distance in pixels from each inside pixel to the nearest outside one, squared; outside, none.
        let squared = Self.distances(inside, columns: columns, rows: rows)
        let farthest = squared.biggest
        let inner = farthest.squareRoot() / pixels
        // How deep it is: from the pixel's middle to the edge, exactly, as the measured tables are; the smoothed
        // distance only says which way the edge faces. Squared, a distance is a whole number, so the few there are
        // before the map is flat are looked up once each.
        let deepest = GlassOptics.bendingDepth * pixels + 0.5
        let depths = (0...Int(min(deepest * deepest, farthest))).map { squared in
            let depth = max(0, Double(squared).squareRoot() - 0.5) / pixels
            return (shift: optics.shift(depth: depth, inner: inner), light: optics.rimLight(depth: depth))
        }
        let smooth = Self.softened(squared, below: Double(depths.count), columns: columns, sigma: 2 * pixels)
        func byte(_ value: Double) -> UInt8 { UInt8(max(0, min(255, (value * 255).rounded()))) }
        let reach = Self.reach
        var bending = [UInt8](repeating: 0, count: columns * rows * 3)
        var outline = [UInt8](repeating: 0, count: columns * rows)
        var near = UniqueArray(repeating: false, count: columns)
        for row in 0..<rows {
            let (above, below) = (max(0, row - 1), min(rows - 1, row + 1))
            // Whether each column is covered in this row or the ones beside it.
            for column in 0..<columns {
                near[column] =
                    inside[above * columns + column] || inside[row * columns + column]
                    || inside[below * columns + column]
            }
            for column in 0..<columns {
                let index = row * columns + column
                let (left, right) = (max(0, column - 1), min(columns - 1, column + 1))
                (bending[index * 3], bending[index * 3 + 1]) = (128, 128)
                guard inside[index] else {
                    guard near[left] || near[column] || near[right] else { continue }
                    // The dark line just outside its edge, by which way the edge facing it faces.
                    var inward = (x: 0.0, y: 0.0)
                    for r in above...below {
                        for c in left...right where inside[r * columns + c] {
                            inward = (inward.x + Double(c - column), inward.y + Double(r - row))
                        }
                    }
                    let length = (inward.x * inward.x + inward.y * inward.y).squareRoot()
                    if length > 0.01 {
                        outline[index] = byte(GlassOptics.outline(facing: -inward.y / length) * min(1, 0.5 * pixels))
                    }
                    continue
                }
                let distance = squared[row, column]
                guard distance < Double(depths.count) else { continue }
                let (shift, light) = depths[Int(distance)]
                let rising = (
                    x: smooth[row, right] - smooth[row, left], y: smooth[below, column] - smooth[above, column]
                )
                let length = (rising.x * rising.x + rising.y * rising.y).squareRoot()
                let out = length > 1e-4 ? (x: -rising.x / length, y: -rising.y / length) : (x: 0.0, y: 0.0)
                bending[index * 3] = byte(0.5 - out.x * shift / (2 * reach))
                bending[index * 3 + 1] = byte(0.5 - out.y * shift / (2 * reach))
                bending[index * 3 + 2] = byte(2 * light * out.y * out.y)
            }
        }
        (self.origin, self.columns, self.rows, self.pixels, self.bending, self.outline, self.inner) = (
            coverage.origin, columns, rows, pixels, bending, outline, inner
        )
    }

    /// Numbers over a map's pixels, row by row, each row filled up to whole eights: eight neighbours are worked on at
    /// once. There's only ever one of each, so it's written to without asking whether it's shared.
    private struct Grid: ~Copyable {
        typealias Eight = SIMD8<Double>

        let rows: Int
        /// How many eights a row takes.
        let stride: Int
        private(set) var eights: UniqueArray<Eight>

        init(columns: Int, rows: Int) {
            (self.rows, stride) = (rows, (columns + 7) / 8)
            eights = UniqueArray(repeating: .zero, count: stride * rows)
        }

        /// The biggest of them.
        var biggest: Double {
            var most = Eight.zero
            for index in eights.indices { most = pointwiseMax(most, eights[index]) }
            return most.max()
        }

        subscript(row: Int, column: Int) -> Double {
            get { eights[row * stride + column >> 3][column & 7] }
            set { eights[row * stride + column >> 3][column & 7] = newValue }
        }
        /// Goes through rows in order, making each eight from what it is and the one in the row so far from it.
        mutating func update(
            _ rows: some Sequence<Int>, from step: Int, _ made: (_ here: Eight, _ there: Eight) -> Eight
        ) {
            let stride = stride
            var all = eights.mutableSpan
            for row in rows {
                for at in row * stride..<(row + 1) * stride { all[at] = made(all[at], all[at + step * stride]) }
            }
        }

        subscript(row: Int, eight eight: Int) -> Eight {
            get { eights[row * stride + eight] }
            set { eights[row * stride + eight] = newValue }
        }
    }

    /// Squared distances to the nearest uncovered pixel, exactly, by Felzenszwalb and Huttenlocher's transform: down
    /// each column, then along each row.
    private static func distances(_ inside: [Bool], columns: Int, rows: Int) -> Grid {
        // Down a column it's a count of pixels: from the last uncovered one above, or below. None is farther than any.
        let none = 1e9
        var down = Grid(columns: columns, rows: rows)
        for row in 0..<rows {
            for column in 0..<columns where inside[row * columns + column] { down[row, column] = none }
        }
        down.update(1..<rows, from: -1) { here, above in pointwiseMin(here, above + 1) }
        down.update((0..<(rows - 1)).reversed(), from: 1) { here, below in pointwiseMin(here, below + 1) }
        // Along a row, each covered run with the uncovered pixels beside it, which are nearer than any past them.
        var squared = Grid(columns: columns, rows: rows)
        var f = UniqueArray(repeating: 0.0, count: columns)
        var result = UniqueArray(repeating: 0.0, count: columns)
        var v = UniqueArray(repeating: 0, count: columns)
        var z = UniqueArray(repeating: 0.0, count: columns + 1)
        for row in 0..<rows {
            var column = 0
            while column < columns {
                guard inside[row * columns + column] else {
                    column += 1
                    continue
                }
                var end = column
                while end < columns, inside[row * columns + end] { end += 1 }
                let run = max(0, column - 1)..<min(columns, end + 1)
                for at in run {
                    let distance = down[row, at]
                    f[at - run.lowerBound] = distance < none ? distance * distance : .infinity
                }
                line(f, run.count, into: &result, &v, &z)
                for at in column..<end { squared[row, at] = result[at - run.lowerBound] }
                column = end
            }
        }
        return squared
    }

    /// One line's, of the first `n` of `f` into `result`, in room each line uses again.
    private static func line(
        _ f: borrowing UniqueArray<Double>, _ n: Int, into result: inout UniqueArray<Double>,
        _ v: inout UniqueArray<Int>, _ z: inout UniqueArray<Double>
    ) {
        var k = 0
        z[0] = -.infinity
        z[1] = .infinity
        var first = 0
        while first < n, f[first] == .infinity { first += 1 }
        guard first < n else {
            for q in 0..<n { result[q] = f[q] }
            return
        }
        v[0] = first
        for q in (first + 1)..<max(first + 1, n) where f[q] < .infinity {
            var s = ((f[q] + Double(q * q)) - (f[v[k]] + Double(v[k] * v[k]))) / Double(2 * q - 2 * v[k])
            while s <= z[k] {
                k -= 1
                s = ((f[q] + Double(q * q)) - (f[v[k]] + Double(v[k] * v[k]))) / Double(2 * q - 2 * v[k])
            }
            k += 1
            v[k] = q
            z[k] = s
            z[k + 1] = .infinity
        }
        k = 0
        for q in 0..<n {
            while z[k + 1] < Double(q) { k += 1 }
            result[q] = Double((q - v[k]) * (q - v[k])) + f[v[k]]
        }
    }

    /// e to the minus `x`, for `x` from 0, in the standard library only: halved until small, its series there, then
    /// squared back.
    private static func falling(_ x: Double) -> Double {
        var (small, halvings) = (x, 0)
        while small > 0.01 {
            small /= 2
            halvings += 1
        }
        var value = 1 - small + small * small / 2 - small * small * small / 6 + small * small * small * small / 24
        for _ in 0..<halvings { value *= value }
        return value
    }

    /// Distances, from squared ones, softened as a Gaussian of a deviation in pixels, across then down, the edges held:
    /// where a squared one is below a limit, and right beside there, which is where it's read.
    private static func softened(_ squared: borrowing Grid, below limit: Double, columns: Int, sigma: Double) -> Grid {
        let reach = Int((3 * sigma).rounded(.up))
        let raw = (-reach...reach).map { falling(Double($0 * $0) / (2 * sigma * sigma)) }
        let total = raw.reduce(0, +)
        let weights = raw.map { $0 / total }
        var across = Grid(columns: columns, rows: squared.rows)
        var smooth = Grid(columns: columns, rows: squared.rows)
        // Each row copied with its ends held out past it, so no tap needs a check.
        var line = UniqueArray(repeating: 0.0, count: squared.stride * 8 + 2 * reach)
        for row in 0..<squared.rows {
            for at in 0..<squared.stride {
                let distances = squared[row, eight: at].squareRoot()
                for index in 0..<8 { line[reach + at * 8 + index] = distances[index] }
            }
            for at in 0..<reach { line[at] = line[reach] }
            for at in (reach + columns)..<line.count { line[at] = line[reach + columns - 1] }
            for at in 0..<across.stride {
                let near = line.span.extracting(at * 8..<at * 8 + 8 + 2 * reach)
                var sum = Grid.Eight.zero
                for tap in weights.indices { sum += weights[tap] * near.eight(at: tap) }
                across[row, eight: at] = sum
            }
        }
        func isRead(_ squared: borrowing Grid, _ row: Int, _ at: Int) -> Bool {
            guard row >= 0, row < squared.rows, at >= 0, at < squared.stride else { return false }
            let distances = squared[row, eight: at]
            return any((distances .> 0) .& (distances .< limit))
        }
        for row in 0..<squared.rows {
            for at in 0..<smooth.stride
            where isRead(squared, row, at) || isRead(squared, row - 1, at) || isRead(squared, row + 1, at)
                || isRead(squared, row, at - 1) || isRead(squared, row, at + 1)
            {
                var sum = Grid.Eight.zero
                for tap in weights.indices {
                    sum += weights[tap] * across[min(squared.rows - 1, max(0, row + tap - reach)), eight: at]
                }
                smooth[row, eight: at] = sum
            }
        }
        return smooth
    }
}

extension Span<Double> {
    /// Eight in a row, from one of them.
    fileprivate func eight(at start: Int) -> SIMD8<Double> {
        let eight = extracting(start..<start + 8)
        return SIMD8(eight[0], eight[1], eight[2], eight[3], eight[4], eight[5], eight[6], eight[7])
    }
}
