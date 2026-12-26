import Blink
import BlinkLayout
import Elementary
import Testing

@testable import BlinkWeb

/// In a page, a browser draws all of a drawing again when anything in it changes. So anything that only moves,
/// whatever it holds, is a drawing of its own there, drawn once and moved by the page.
struct SVGCarriedTests {
    private static func page(@ElementBuilder _ elements: () -> Elements) -> String {
        SceneSVG(
            Composition(
                Scene(size: Size(width: 600, height: 400), length: .seconds(2), elements),
                measure: CompositionTests.measure)
        ).render()
    }

    private static var chip: some Element {
        Text("on time").font(.system(size: 30))
            .padding(Insets(horizontal: 20, vertical: 10))
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(sRGB: 0x112530)))
    }

    private static var across: Track<Point> {
        Track(Point(x: 100, y: 200)).linear(to: Point(x: 500, y: 200), over: .seconds(2))
    }

    @Test func aGroupThatOnlyMovesIsADrawingOfItsOwn() {
        let page = Self.page {
            Rectangle().fill(Color(sRGB: 0x2864e8)).size(Size(width: 80, height: 80)).at(Point(x: 300, y: 80))
            Self.chip.at(Self.across)
        }
        // What's still, and the chip: text and background together, moved by the page.
        #expect(page.matches(of: #/<svg /#).count == 2)
        #expect(page.contains(/@keyframes [^{]+\{[^}]*translate:/))
        #expect(!page.contains("<animateTransform"))
        // Its words are still words.
        #expect(page.contains(">on time<"))
    }

    @Test func oneWhoseDrawingChangesStaysInTheDrawing() {
        let page = Self.page {
            Text("on time").font(.system(size: 30))
                .color(Track(Color(sRGB: 0xffffff)).linear(to: Color(sRGB: 0xff3b30), over: .seconds(2)))
                .padding(Insets(horizontal: 20, vertical: 10))
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(sRGB: 0x112530)))
                .at(Self.across)
        }
        #expect(page.matches(of: #/<svg /#).count == 1)
    }

    @Test func inAFileItsOneDrawing() {
        let scene = Scene(size: Size(width: 600, height: 400), length: .seconds(2)) { Self.chip.at(Self.across) }
        let drawing = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        #expect(drawing.matches(of: #/<svg /#).count == 1)
    }
}
