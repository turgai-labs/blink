import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

/// A solid shape hides what's all inside its outline, whatever shape it is; what's inside the box around it but outside
/// the shape itself still shows.
struct SolidTests {
    private static let dot = Size(width: 20, height: 20)

    /// How many things are in the picture of a dot at a place with something drawn over the scene's middle.
    private static func shown(dotAt place: Point, @ElementBuilder under front: () -> Elements) -> Int {
        let composition = Composition(
            Scene(size: Size(width: 400, height: 400), length: .seconds(1)) {
                Rectangle().size(dot).fill(.white).at(place)
                front()
            }, measure: CompositionTests.measure)
        return composition.picture(at: .start).items.all.count
    }

    private static var circle: some Element {
        Circle().size(Size(width: 200, height: 200)).fill(.black).at(Point(x: 200, y: 200))
    }

    @Test func aCircleHidesWhatsInsideIt() {
        #expect(Self.shown(dotAt: Point(x: 200, y: 200)) { Self.circle } == 1)
        // Near its edge, and still all inside.
        #expect(Self.shown(dotAt: Point(x: 200, y: 125)) { Self.circle } == 1)
    }

    @Test func whatsInItsBoxButOutsideItShows() {
        // In the corner of the box around the circle, where the circle isn't.
        #expect(Self.shown(dotAt: Point(x: 115, y: 115)) { Self.circle } == 2)
        // Half under its edge.
        #expect(Self.shown(dotAt: Point(x: 200, y: 100)) { Self.circle } == 2)
    }

    @Test func aTurnedBoxHidesWhatsInsideItAsItsTurned() {
        let turned = {
            Rectangle().size(Size(width: 200, height: 200)).fill(.black).rotation(.degrees(45)).at(
                Point(x: 200, y: 200))
        }
        #expect(Self.shown(dotAt: Point(x: 200, y: 200)) { turned() } == 1)
        // Inside the box as it would be upright, outside it as it's turned.
        #expect(Self.shown(dotAt: Point(x: 115, y: 115)) { turned() } == 2)
        // Past the upright box's side, inside the turned one's point.
        #expect(Self.shown(dotAt: Point(x: 200, y: 85)) { turned() } == 1)
    }

    @Test func aRoundedBoxHidesUpToItsRoundCorners() {
        let rounded = {
            RoundedRectangle(cornerRadius: 60).size(Size(width: 200, height: 200)).fill(.black).at(
                Point(x: 200, y: 200))
        }
        #expect(Self.shown(dotAt: Point(x: 200, y: 115)) { rounded() } == 1)
        #expect(Self.shown(dotAt: Point(x: 113, y: 113)) { rounded() } == 2)
    }

    @Test func whatsSeeThroughHidesNothing() {
        #expect(Self.shown(dotAt: Point(x: 200, y: 200)) { Self.circle.opacity(0.5) } == 2)
    }
}
