import Blink
import BlinkLayout
import Testing

@testable import BlinkWeb

struct SVGPlayingTests {
    /// A dot that moves for a second under a mask that fades in, a square there for its second half, and glass that grows.
    static var composition: Composition {
        let size = Size(width: 200, height: 200)
        let scene = Scene(size: size, length: .seconds(1)) {
            Circle().size(Size(width: 20, height: 20)).fill(.white)
                .at(Track(Point(x: 0, y: 100)).linear(to: Point(x: 200, y: 100), over: .seconds(1)))
                .mask { Rectangle().size(size).opacity(Track<Opacity>(0).linear(to: 1, over: .milliseconds(500))) }
            Run(from: .start + .milliseconds(500), end: .after(.milliseconds(500))) {
                Rectangle().size(Size(width: 30, height: 30)).fill(Color(sRGB: 0x123456)).named("late")
            }
            Circle().size(
                Track(Size(width: 40, height: 40)).linear(to: Size(width: 90, height: 90), over: .seconds(1))
            ).glass(.clear).at(Point(x: 100, y: 100))
        }
        return Composition(scene, measure: CompositionTests.measure)
    }

    /// The dot and the square alone.
    static var moving: Composition {
        let scene = Scene(size: Size(width: 200, height: 200), length: .seconds(1)) {
            Circle().size(Size(width: 20, height: 20)).fill(.white)
                .at(Track(Point(x: 0, y: 100)).linear(to: Point(x: 200, y: 100), over: .seconds(1)))
            Run(from: .start + .milliseconds(500), end: .after(.milliseconds(500))) {
                Rectangle().size(Size(width: 30, height: 30)).fill(Color(sRGB: 0x123456)).named("late")
            }
        }
        return Composition(scene, measure: CompositionTests.measure)
    }

    @Test func aLoopStartsAgainAndOnceHoldsItsEnd() {
        let (loop, once) = (
            SVGRenderer.drawing(of: Self.composition), SVGRenderer.drawing(of: Self.composition, playing: .once)
        )
        #expect(loop.contains("repeatCount=\"indefinite\"") && !loop.contains("fill=\"freeze\""))
        #expect(once.contains("fill=\"freeze\"") && !once.contains("repeatCount"))
        // Nothing else differs.
        #expect(once.nameless.replacing("fill=\"freeze\"", with: "repeatCount=\"indefinite\"") == loop.nameless)
    }

    /// What lasts as long as the scene is there in the end that's held.
    @Test func whatClosesWithTheSceneStaysOpen() {
        let once = SVGRenderer.drawing(of: Self.composition, playing: .once)
        #expect(once.contains("attributeName=\"display\" values=\"none;inline\" keyTimes=\"0;0.5\""))
        #expect(!once.contains("values=\"none;inline;none\""))
    }

    @Test(arguments: [0, 250, 500, 1000]) func aStillHasNothingMoving(at milliseconds: Int) {
        let still = SVGRenderer.drawing(of: Self.composition, at: .start + .milliseconds(milliseconds))
        #expect(!still.contains("<animate"))
        // At its start its mask is faded out, so nothing of it is there; halfway the square is all over it, and it's
        // nothing then too.
        #expect(still.contains("translate(\(milliseconds / 5 - 10),90)") == (milliseconds > 0 && milliseconds != 500))
    }

    /// What doesn't show at its moment isn't in a still.
    @Test func aStillHoldsOnlyWhatShows() {
        func shows(at milliseconds: Int) -> Bool {
            let drawing = SVGRenderer.drawing(of: Self.composition, at: .start + .milliseconds(milliseconds))
            return drawing.contains("width=\"30\"")
        }
        #expect(!shows(at: 499) && shows(at: 500) && shows(at: 999))
    }

    /// Numbers are written with two decimals at most, and none they don't need.
    @Test(arguments: [
        (0, "0"), (0.004, "0"), (-0.004, "0"), (0.05, "0.05"), (-0.5, "-0.5"), (10.1, "10.1"), (100, "100"),
        (1200.456, "1200.46"), (-99.999, "-100"), (.infinity, "0"),
    ])
    func numbersAreAsShortAsTheyCanBe(value: Double, text: String) {
        #expect(Format.number(value) == text)
    }
}

extension String {
    /// A drawing without its own name in its ids, which is made from all that's in it.
    var nameless: String { replacing(/blink-([a-z]+)-[0-9a-z]+-/) { "blink-\($0.output.1)-" } }
}
