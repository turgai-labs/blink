import Blink
@_spi(Reading) import BlinkLayout
import BlinkWeb
import Testing

struct ShapeTests {
    static func scene(@ElementBuilder _ elements: () -> Elements) -> Scene {
        Scene(size: Size(width: 400, height: 200), length: .seconds(2)) { elements() }
    }
    /// The first shape drawn at a moment: a box, or a path.
    static func drawn(_ scene: Scene, at moment: Moment = .start) -> Picture.Item? {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).everyItem.first {
            switch $0 {
            case .rectangle, .path: true
            default: false
            }
        }
    }
    static func rectangle(_ scene: Scene, at moment: Moment = .start) -> Picture.Rectangle? {
        if case .rectangle(let rectangle) = drawn(scene, at: moment) { rectangle } else { nil }
    }
    static var star: Path {
        Path("M50 5L61 39L97 39L68 60L79 95L50 74L21 95L32 60L3 39L39 39Z", in: Size(width: 100, height: 100))
    }
    static var progress: Track<Double> { Track(0).move(to: 1, over: .seconds(2), .linear) }

    @Test func aRoundedShapeIsABox() {
        let scene = Self.scene { RoundedRectangle(cornerRadius: 12).fill(.white).frame(width: 100, height: 60) }
        #expect(Self.rectangle(scene)?.radius == 12 && Self.rectangle(scene)?.size == Size(width: 100, height: 60))
    }

    /// 60 across, in the middle of 100, and as round as it goes.
    @Test func aCircleIsTheBiggestInItsFrame() {
        let box = Self.rectangle(Self.scene { Circle().frame(width: 100, height: 60) })
        #expect(box?.size == Size(width: 60, height: 60) && box?.radius == 30)
        #expect(box?.center == Point(x: 200, y: 100))
    }

    @Test func glassGoesInAnyShape() {
        let scene = Self.scene { Text("Play").padding(Insets(10)).glassEffect(.regular, in: .circle) }
        let glassy = Composition(scene, measure: CompositionTests.measure).picture(at: .start).everyItem.compactMap {
            if case .filtered(let filtered) = $0 { filtered.items.all.first } else { nil }
        }
        guard case .rectangle(let pane) = glassy.first else {
            Issue.record("no pane")
            return
        }
        #expect(pane.size.width == pane.size.height && pane.radius.points == pane.size.width.points / 2)
    }

    /// One rule for every shape, painted or not: a size of its own, moving or still, a place behind something, and a
    /// stroke that's drawn on.
    @Test func everyShapeTakesTheSameModifiers() {
        let growing = Track(Size(width: 20, height: 20)).linear(to: Size(width: 60, height: 60), over: .seconds(2))
        func widths(_ element: some Element) -> [Double?] {
            let scene = Self.scene { element }
            return [Self.rectangle(scene), Self.rectangle(scene, at: .seconds(1))].map { $0?.size.width.points }
        }
        #expect(widths(Rectangle().size(growing)) == [20, 40])
        #expect(widths(Circle().size(growing)) == [20, 40])
        #expect(widths(Circle().fill(.white).size(growing)) == [20, 40])
        #expect(widths(Capsule().stroke(.white).size(growing)) == [20, 40])

        #expect(Self.rectangle(Self.scene { Text("ab").padding(5).background(Circle().fill(.white)) })?.radius == 15)
        guard case .path(let star) = Self.drawn(Self.scene { Text("ab").padding(5).background(Self.star) }) else {
            Issue.record("no star behind")
            return
        }
        // As big as the frame it's behind, 30 by 30, not as its view box.
        #expect(star.path.length < 30 * 5)

        for stroked in [Rectangle().stroke(.white).trim(to: 0.5), Circle().stroke(.white).trim(to: 0.5)] {
            guard case .path = Self.drawn(Self.scene { stroked.size(Size(width: 40, height: 40)) }) else {
                Issue.record("all of it is drawn")
                return
            }
        }
    }

    /// A corner radius that moves is a track of outlines: time is in the track, not in the outline.
    @Test func aMovingRadiusIsATrackOfOutlines() {
        let shape = RoundedRectangle(
            cornerRadius: Track(Distance(clamping: 0)).move(to: 20, over: .seconds(2), .linear))
        guard case .track = shape._outline else {
            Issue.record("not a track")
            return
        }
        #expect(Self.rectangle(Self.scene { shape.frame(width: 100, height: 60) }, at: .seconds(1))?.radius == 10)
    }

    /// Between two of the family a morph is a box all the way, which SVG writes as a rectangle.
    @Test func aCircleMorphsIntoACard() {
        let scene = Self.scene {
            Morph(from: .circle, to: .rect(cornerRadius: 10), progress: Self.progress).fill(.white)
                .frame(width: 200, height: 100)
        }
        let halfway = Self.rectangle(scene, at: .seconds(1))
        #expect(halfway?.size == Size(width: 150, height: 100) && halfway?.radius == 30)
        let svg = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        #expect(svg.contains("<rect") && !svg.contains("<path"))
    }

    /// Between any others it's a path that changes; it's drawn as what it is at either end, and SVG animates its data.
    @Test func aStarMorphsIntoACircle() {
        let scene = Self.scene {
            Morph(from: Self.star, to: .circle, progress: Self.progress).fill(.white).frame(width: 100, height: 100)
        }
        guard case .path(let first) = Self.drawn(scene), case .path(let halfway) = Self.drawn(scene, at: .seconds(1))
        else {
            Issue.record("not paths")
            return
        }
        #expect(first.path != halfway.path)
        let svg = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        // One move: its two ends, in the same segments, and its curve. SVG blends them, smoothly.
        let values = svg.split(separator: "attributeName=\"d\" values=\"").last?.prefix { $0 != "\"" }
        let ends = (values ?? "").split(separator: ";").map { $0.filter(\.isLetter) }
        #expect(ends.count == 2 && ends[0] == ends[1])
    }
}
