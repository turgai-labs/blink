import Blink
import BlinkGlassMap
import BlinkLayout
import Testing

/// What an outline covers of an area's pixels.
struct CoverageTests {
    static func blank() -> Coverage { Coverage(origin: .zero, width: 10, height: 10, pixels: 1) }

    /// A stroke past any side of the area covers nothing of it.
    @Test(arguments: [(-50.0, 5.0), (50, 5), (5, -50), (5, 50)])
    func aStrokeOutsideCoversNothing(_ x: Double, _ y: Double) {
        var coverage = Self.blank()
        let path = Layer.Path(start: Point(x: x, y: y), segments: [.line(to: Point(x: x + 1, y: y + 1))])
        coverage.stroke([path], width: 2, .identity)
        #expect(!coverage.covered.contains(true))
    }

    /// Closing a part of a path goes back to where that part began, and what's next goes on from there.
    @Test func aCurveAfterAClosedPartStartsWhereThatPartDid() {
        func covered(_ next: [Layer.Path.Segment]) -> [Bool] {
            var coverage = Self.blank()
            let corner = Point(x: 5, y: 5)
            coverage.fill(
                [
                    Layer.Path(
                        start: .zero,
                        segments: [
                            .line(to: Point(x: 1, y: 0)), .move(to: corner), .line(to: Point(x: 6, y: 5)), .close,
                        ]
                            + next)
                ], .identity)
            return coverage.covered
        }
        let curve = Layer.Path.Segment.quadratic(control: Point(x: 9, y: 5), to: Point(x: 9, y: 9))
        #expect(covered([curve]) == covered([.move(to: Point(x: 5, y: 5)), curve]))
    }
}
