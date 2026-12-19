import Blink
import BlinkLayout
import Testing

struct ShapeTests {
    static func layer(_ scene: Scene) -> Layer? {
        Composition(scene, measure: CompositionTests.measure).everyLayer.first {
            switch $0.content {
            case .box, .path: true
            default: false
            }
        }
    }

    @Test func aRoundedShapeIsABox() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            RoundedRectangle(cornerRadius: 12).fill(.white).frame(width: 100, height: 60)
        }
        guard case .box(let box) = Self.layer(scene)?.content else {
            Issue.record("not a box")
            return
        }
        #expect(box.radius.value(at: .start, .none) == 12)
    }

    @Test func aCircleIsTheBiggestInItsFrame() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Circle().frame(width: 100, height: 60)
        }
        guard case .path(let shape) = Self.layer(scene)?.content else {
            Issue.record("not a path")
            return
        }
        // Its leftmost and rightmost points: 60 across, in the middle of 100.
        let xs =
            [shape.path.start.x]
            + shape.path.segments.compactMap { segment -> Double? in
                if case .cubic(_, _, let to) = segment { to.x } else { nil }
            }
        #expect(abs((xs.min() ?? 0) - 20) < 0.001 && abs((xs.max() ?? 0) - 80) < 0.001)
    }

    @Test func glassGoesInAnyShape() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Text("Play").padding(Insets(10)).glassEffect(.regular, in: .circle)
        }
        let glassy = Composition(scene, measure: CompositionTests.measure).everyLayer.first {
            $0.filters.contains { if case .glass = $0 { true } else { false } }
        }
        guard case .path = glassy?.content else {
            Issue.record("the pane isn't the circle")
            return
        }
    }
}
