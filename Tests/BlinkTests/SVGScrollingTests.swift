import Blink
import BlinkLayout
import Elementary
import Testing

@testable import BlinkWeb

struct SVGScrollingTests {
    static let section = ScrollSection("opening")

    static func drawing(
        lasting length: Length = .seconds(1), @ElementBuilder _ elements: () -> Elements
    ) -> String {
        let scene = Scene(size: Size(width: 200, height: 200), length: length, elements)
        return SVGRenderer.drawing(
            of: Composition(scene, measure: CompositionTests.measure), playing: .scrolling(section))
    }

    @Test func aSceneFollowsItsSectionWithCSSAlone() {
        let drawing = SVGRenderer.drawing(of: SVGPlayingTests.moving, playing: .scrolling(Self.section))
        #expect(!drawing.contains("<animate") && !drawing.contains("<script"))
        #expect(drawing.contains("animation-timeline:--opening;"))
        #expect(drawing.contains("0%{transform:translate(0px,100px)}100%{transform:translate(200px,100px)}"))
    }

    /// An element that says itself it isn't displayed never gets to run the animation that would show it.
    @Test func whatAppearsLaterIsHiddenByItsKeyframesOnly() {
        let drawing = SVGRenderer.drawing(of: SVGPlayingTests.moving, playing: .scrolling(Self.section))
        #expect(drawing.contains("0%{display:none;animation-timing-function:step-end}50%{display:inline"))
        #expect(!drawing.contains("display=\""))
    }

    /// CSS keeps only the last of two values at one share, so what's before a jump is just before it, however little of
    /// a long scene that is.
    @Test func aJumpStaysAJump() {
        let drawing = Self.drawing(lasting: .seconds(1000)) {
            Circle().size(Size(width: 20, height: 20)).fill(.white)
                .at(
                    Track(Point(x: 0, y: 0)).linear(to: Point(x: 50, y: 0), over: .seconds(500))
                        .move(to: Point(x: 150, y: 0), over: .seconds(250), .hold)
                        .linear(to: Point(x: 200, y: 0), over: .seconds(250)))
        }
        #expect(drawing.contains("74.999%{transform:translate(50px,0px)}75%{transform:translate(150px,0px)}"))
    }

    /// Safari moves a clip's path with CSS, but not a path's own.
    @Test func aFilledShapeThatChangesIsClippedToIt() {
        let drawing = Self.drawing {
            Morph(
                from: Path("M0 0L100 0L50 100Z", in: Size(width: 100, height: 100)), to: .circle,
                progress: Track(0).linear(to: 1, over: .seconds(1))
            ).fill(.white).frame(width: 100, height: 100)
        }
        #expect(drawing.contains("{clip-path:path(") && !drawing.contains("{d:"))
    }

    @Test func whatCSSCantMoveStopsTheDrawing() async {
        await #expect(processExitsWith: .failure) {
            _ = SVGScrollingTests.drawing {
                Circle().size(
                    Track(Size(width: 40, height: 40)).linear(to: Size(width: 90, height: 90), over: .seconds(1))
                ).glass(.clear)
            }
        }
    }

    @Test func aPageNamesItsSection() {
        #expect(
            Elementary.section(.follows(Self.section)) {}.render()
                == "<section style=\"view-timeline-name:--opening\"></section>")
    }
}
