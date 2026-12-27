import Blink
import BlinkLayout
import Testing

@testable import BlinkWeb

/// A composition says between which frames something of its scene shows, and a drawing that plays is hidden, all of it,
/// outside them: a browser keeps a surface for a drawing that's only empty, and none for one that's hidden. The stretches
/// are found to an eighth of a second, so one starts up to that long before something shows.
struct SVGShownTests {
    private static let clear = Color(displayP3: 1, 1, 1, alpha: .unseen)
    private static let dot = Size(width: 20, height: 20)

    /// A stretch of a scene, from one second of it to another.
    private static func stretch(_ from: Double, _ to: Double) -> ClosedRange<Moment> {
        Moment.start + .seconds(from)...Moment.start + .seconds(to)
    }

    private static func composition(
        background: Color = clear, @ElementBuilder _ elements: () -> Elements
    ) -> Composition {
        let scene = Scene(
            size: Size(width: 400, height: 200), rate: .fps30, length: .seconds(4), background: background, elements)
        return Composition(scene, measure: CompositionTests.measure)
    }

    // MARK: When something shows

    @Test func whatsInARunShowsFromItsStartToItsCut() {
        let composition = Self.composition {
            Run(from: .start + .seconds(1), end: .after(.seconds(2))) { Rectangle().size(Self.dot).fill(.white) }
        }
        #expect(composition.shown == [Self.stretch(0.875, 3)])
    }

    @Test func whatComesTwiceShowsInTwoStretches() {
        let composition = Self.composition {
            Run(from: .start, end: .after(.seconds(1))) { Rectangle().size(Self.dot).fill(.white) }
            Run(from: .start + .seconds(3)) { Rectangle().size(Self.dot).fill(.white) }
        }
        #expect(composition.shown == [Self.stretch(0, 1), Self.stretch(2.875, 4)])
    }

    @Test func whatsClearScaledToNothingOrPaintedClearDoesntShow() {
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(.white)
                .opacity(Track(Opacity.unseen).hold(for: .seconds(1)).linear(to: .solid, over: .seconds(1)))
            Rectangle().size(Self.dot).fill(.white)
                .scale(Track(Scale(clamping: 0)).hold(for: .seconds(2)).linear(to: .none, over: .seconds(1)))
            Rectangle().size(Self.dot).fill(Self.clear)
        }
        #expect(composition.shown == [Self.stretch(1, 4)])
    }

    @Test func nothingEverShowsInASceneOfClearThings() {
        #expect(Self.composition { Rectangle().size(Self.dot).fill(Self.clear) }.shown.isEmpty)
    }

    @Test func aSceneWithABackgroundShowsAllAlong() {
        let composition = Self.composition(background: .black) {
            Run(from: .start + .seconds(1)) { Rectangle().size(Self.dot).fill(.white) }
        }
        #expect(composition.shown == [Self.stretch(0, 4)])
    }

    // MARK: The drawing

    private static var late: Composition {
        composition {
            Run(from: .start + .seconds(1), end: .after(.seconds(2))) { Rectangle().size(dot).fill(.white) }
        }
    }

    @Test func aDrawingThatPlaysIsHiddenUntilSomethingShowsAndAfter() {
        let drawing = SVGRenderer.drawing(of: Self.late)
        #expect(
            drawing.hasPrefix(
                "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 400 200\" visibility=\"hidden\">"))
        #expect(
            drawing.contains(
                "<animate attributeName=\"visibility\" values=\"hidden;visible;hidden\" keyTimes=\"0;0.21875;0.75\""))
    }

    @Test func oneThatFollowsScrollingIsHiddenByItsKeyframes() {
        let drawing = SVGRenderer.drawing(of: Self.late, playing: .scrolling(ScrollSection("story")))
        #expect(drawing.contains("visibility=\"hidden\" class=\"blink-follows-story\""))
        #expect(drawing.contains("0%{visibility:hidden;animation-timing-function:step-end}21.875%{visibility:visible"))
        #expect(drawing.contains("75%{visibility:hidden"))
    }

    @Test func oneThatShowsAllAlongHasNothingAdded() {
        let drawing = SVGRenderer.drawing(of: Self.composition { Rectangle().size(Self.dot).fill(.white) })
        #expect(!drawing.contains("visibility"))
    }

    @Test func aStillIsNeverHidden() {
        #expect(!SVGRenderer.drawing(of: Self.late, at: .start).contains("visibility"))
    }

    @Test func inAPageTheBoxOfItsPiecesIsHidden() {
        // A shape that moves is a piece of its own in a page; it's clear for the first second.
        let composition = Self.composition {
            Rectangle().size(Self.dot).fill(.white)
                .at(Track(Point(x: 20, y: 20)).linear(to: Point(x: 300, y: 90), over: .seconds(2)))
                .opacity(Track(Opacity.unseen).hold(for: .seconds(1)).linear(to: .solid, over: .seconds(1)))
        }
        let page = SVGRenderer.drawing(
            of: composition, for: .page, showing: .playing(.loop), inputs: .none, sampling: 30, glass: .exact)
        let box = try? #require(page.firstMatch(of: /<div class="blink-shown" style="([^"]*)">/))
        #expect(box?.output.1.contains("animation:4s linear infinite both;animation-name:blink-") == true)
        #expect(page.contains("{0%{visibility:hidden;animation-timing-function:step-end}25%{visibility:visible"))
    }
}
