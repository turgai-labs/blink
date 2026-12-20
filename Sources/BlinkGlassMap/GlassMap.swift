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
    public static let reach: Double = GlassOptics.rimShift.map { $0.1 }.max() ?? 0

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
        // Distance in pixels from each inside pixel to the nearest outside one; outside, none.
        let distance = Self.transformed(inside.map { $0 ? Double.infinity : 0 }, columns: columns, rows: rows).map {
            $0.squareRoot()
        }
        let inner = (distance.max() ?? 0) / pixels
        let strength = GlassOptics.strength(inner: inner)
        let smooth = Self.blurred(distance, columns: columns, rows: rows, sigma: 2 * pixels)
        func at(_ column: Int, _ row: Int) -> Double {
            smooth[min(rows - 1, max(0, row)) * columns + min(columns - 1, max(0, column))]
        }
        func byte(_ value: Double) -> UInt8 { UInt8(max(0, min(255, (value * 255).rounded()))) }
        let reach = Self.reach
        var bending = [UInt8](repeating: 0, count: columns * rows * 3)
        var outline = [UInt8](repeating: 0, count: columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                let index = row * columns + column
                guard inside[index] else {
                    (bending[index * 3], bending[index * 3 + 1]) = (128, 128)
                    // The dark line just outside its edge, by which way the edge facing it faces.
                    var inward = (x: 0.0, y: 0.0)
                    for dy in -1...1 {
                        for dx in -1...1 {
                            let (c, r) = (column + dx, row + dy)
                            if c >= 0, r >= 0, c < columns, r < rows, inside[r * columns + c] {
                                inward = (inward.x + Double(dx), inward.y + Double(dy))
                            }
                        }
                    }
                    let length = (inward.x * inward.x + inward.y * inward.y).squareRoot()
                    if length > 0.01 {
                        outline[index] = byte(GlassOptics.outline(facing: -inward.y / length) * min(1, 0.5 * pixels))
                    }
                    continue
                }
                let rising = (
                    x: at(column + 1, row) - at(column - 1, row), y: at(column, row + 1) - at(column, row - 1)
                )
                let length = (rising.x * rising.x + rising.y * rising.y).squareRoot()
                let out = length > 1e-4 ? (x: -rising.x / length, y: -rising.y / length) : (x: 0.0, y: 0.0)
                // How deep it is: from the pixel's middle to the edge, exactly, as the measured tables are; the smoothed
                // distance only says which way the edge faces.
                let depth = max(0, distance[index] - 0.5) / pixels
                let shift = min(strength * GlassOptics.along(GlassOptics.rimShift, depth), max(inner - depth, 0))
                bending[index * 3] = byte(0.5 - out.x * shift / (2 * reach))
                bending[index * 3 + 1] = byte(0.5 - out.y * shift / (2 * reach))
                bending[index * 3 + 2] = byte(2 * optics.rimLight(depth: depth) * out.y * out.y)
            }
        }
        (self.origin, self.columns, self.rows, self.pixels, self.bending, self.outline, self.inner) = (
            coverage.origin, columns, rows, pixels, bending, outline, inner
        )
    }

    /// Squared distances to the nearest zero, exactly, by Felzenszwalb and Huttenlocher's transform: down each
    /// column, then along each row.
    private static func transformed(_ values: [Double], columns: Int, rows: Int) -> [Double] {
        func line(_ f: [Double]) -> [Double] {
            let n = f.count
            var (v, z) = ([Int](repeating: 0, count: n), [Double](repeating: 0, count: n + 1))
            var k = 0
            (z[0], z[1]) = (-.infinity, .infinity)
            var first = 0
            while first < n, f[first] == .infinity { first += 1 }
            guard first < n else { return f }
            v[0] = first
            for q in (first + 1)..<max(first + 1, n) where f[q] < .infinity {
                var s = ((f[q] + Double(q * q)) - (f[v[k]] + Double(v[k] * v[k]))) / Double(2 * q - 2 * v[k])
                while s <= z[k] {
                    k -= 1
                    s = ((f[q] + Double(q * q)) - (f[v[k]] + Double(v[k] * v[k]))) / Double(2 * q - 2 * v[k])
                }
                k += 1
                (v[k], z[k], z[k + 1]) = (q, s, .infinity)
            }
            var result = [Double](repeating: 0, count: n)
            k = 0
            for q in 0..<n {
                while z[k + 1] < Double(q) { k += 1 }
                result[q] = Double((q - v[k]) * (q - v[k])) + f[v[k]]
            }
            return result
        }
        var grid = values
        for column in 0..<columns {
            let done = line((0..<rows).map { grid[$0 * columns + column] })
            for row in 0..<rows { grid[row * columns + column] = done[row] }
        }
        for row in 0..<rows {
            let done = line(Array(grid[(row * columns)..<((row + 1) * columns)]))
            grid.replaceSubrange((row * columns)..<((row + 1) * columns), with: done)
        }
        return grid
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

    /// Softened as a Gaussian of a deviation in pixels, across then down, its edges held.
    private static func blurred(_ values: [Double], columns: Int, rows: Int, sigma: Double) -> [Double] {
        let reach = Int((3 * sigma).rounded(.up))
        let raw = (-reach...reach).map { falling(Double($0 * $0) / (2 * sigma * sigma)) }
        let total = raw.reduce(0, +)
        let weights = raw.map { $0 / total }
        // Each line copied with its ends held out past it, so no tap needs a check.
        func pass(_ input: [Double], count: Int, lines: Int, at: (Int, Int) -> Int) -> [Double] {
            var output = input
            var line = [Double](repeating: 0, count: count + 2 * reach)
            for index in 0..<lines {
                for position in 0..<line.count {
                    line[position] = input[at(index, min(count - 1, max(0, position - reach)))]
                }
                line.withUnsafeBufferPointer { line in
                    weights.withUnsafeBufferPointer { weights in
                        for position in 0..<count {
                            var sum = 0.0
                            for tap in 0..<weights.count { sum += weights[tap] * line[position + tap] }
                            output[at(index, position)] = sum
                        }
                    }
                }
            }
            return output
        }
        let across = pass(values, count: columns, lines: rows) { row, column in row * columns + column }
        return pass(across, count: rows, lines: columns) { column, row in row * columns + column }
    }
}
