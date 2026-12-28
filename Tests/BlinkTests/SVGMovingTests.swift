import Blink
import BlinkLayout
import Elementary
import Testing

@testable import BlinkWeb

struct SVGMovingTests {
    static var dot: Size { Size(width: 20, height: 20) }
    static var turn: Track<Angle> { Track(.zero).linear(to: .degrees(90), over: .seconds(1)) }

    static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
        Composition(
            Scene(size: Size(width: 200, height: 100), length: .seconds(1), elements),
            measure: CompositionTests.measure)
    }
    static func drawings(in page: String) -> [Substring] {
        page.split(separator: "<svg ", omittingEmptySubsequences: false).dropFirst().map { $0 }
    }

    /// A loop rests while it's out of sight; what plays once goes on.
    @Test func onlyALoopRests() {
        let scene = Self.composition {
            Rectangle().size(Self.dot).fill(.white).rotation(Self.turn).at(Point(x: 100, y: 50))
        }
        #expect(SceneSVG(scene, playing: .loop).render().contains("content-visibility:auto"))
        #expect(!SceneSVG(scene, playing: .once).render().contains("content-visibility:auto"))
    }

    /// A page holds what turns apart from what's still, which is one drawing.
    @Test func onlyWhatMovesIsOnItsOwn() throws {
        let page = SceneSVG(
            Self.composition {
                Rectangle().size(Self.dot).fill(.white).at(Point(x: 20, y: 50))
                Rectangle().size(Self.dot).fill(.white).rotation(Self.turn).at(Point(x: 100, y: 50))
                Rectangle().size(Self.dot).fill(.white).at(Point(x: 180, y: 50))
            }
        ).render()
        let drawings = Self.drawings(in: page)
        try #require(drawings.count == 2)
        #expect(!drawings[0].contains("animat"))
        #expect(
            drawings[1].contains("translate:450% 200%") && drawings[1].contains("animation:1s linear infinite both"))
        #expect(page.contains("{rotate:0deg}") && page.contains("{rotate:90deg}"))
    }

    /// What's in front of something that moves over it stays in front.
    @Test func whatMovesUnderSomethingStaysUnderIt() {
        let page = SceneSVG(
            Self.composition {
                Rectangle().size(Self.dot).fill(.white).at(Point(x: 20, y: 50))
                Rectangle().size(Self.dot).fill(.white)
                    .at(Track(Point(x: 20, y: 50)).linear(to: Point(x: 180, y: 50), over: .seconds(1)))
                Rectangle().size(Self.dot).fill(.white).at(Point(x: 100, y: 50))
            }
        ).render()
        #expect(Self.drawings(in: page).count == 3)
    }

    /// A colour that changes is drawn again on its own; a track that never leaves its colour doesn't change.
    @Test func aColourThatChangesIsOnItsOwn() {
        func page(to color: Color) -> String {
            SceneSVG(
                Self.composition {
                    Rectangle().size(Self.dot).fill(Track(Color.white).linear(to: color, over: .seconds(1)))
                        .at(Point(x: 20, y: 50))
                }
            ).render()
        }
        #expect(Self.drawings(in: page(to: .black)).count == 2)
        #expect(Self.drawings(in: page(to: .white)).count == 1)
    }

    /// In a scene that follows scrolling, the page fades what only fades, with all it holds; what moves as well stays
    /// in the drawing.
    @Test func whatOnlyFadesWithScrollingIsOnItsOwn() throws {
        let appears = Track(Opacity(0)).linear(to: .solid, over: .seconds(1))
        let page = SceneSVG(
            Self.composition {
                Rectangle().size(Self.dot).fill(.black).rotation(Self.turn).at(Point(x: 20, y: 50))
                Stack(.layered) {
                    Rectangle().size(Self.dot).fill(.white).at(Point(x: 80, y: 50))
                    Rectangle().size(Self.dot).fill(.black).at(Point(x: 100, y: 50))
                }.opacity(appears)
                Rectangle().size(Self.dot).fill(.white).rotation(Self.turn).opacity(appears).at(Point(x: 180, y: 50))
            }, playing: .scrolling(ScrollSection("story"))
        ).render()
        let drawings = Self.drawings(in: page)
        try #require(drawings.count == 3)
        let start = try #require(drawings[1].firstIndex(of: ">"))
        #expect(drawings[1][..<start].contains("animation-name:"))
        // An opacity that follows scrolling itself can stay behind in Safari.
        #expect(page.contains("{--blink-shown:0}") && !drawings[1].contains("{opacity:"))
        #expect(!drawings[1][start...].contains("animation-name:"))
        #expect(drawings[1].ranges(of: "<rect").count == 2)
        #expect(!page.contains("content-visibility"))
        // Only as big as what it draws, as a page keeps all of it: from 160 to 200 across and 80 to 100 down.
        #expect(drawings[1].contains("viewBox=\"160 80 40 20\""))
        #expect(drawings[1].contains("width:20%;height:20%;translate:400% 400%"))
    }

    /// A drawing's style holds no tag: a rule's `<`, as in `syntax:"<number>"`, is written as text. In a page a tag
    /// there would cut the style short, and Chrome would hold none of the keyframes after it.
    @Test func aDrawingsStyleHoldsNoTag() {
        let appears = Track(Opacity(0)).linear(to: .solid, over: .seconds(1))
        let page = SceneSVG(
            Self.composition {
                Rectangle().size(Self.dot).fill(.black).rotation(Self.turn).at(Point(x: 20, y: 50))
                Rectangle().size(Self.dot).fill(.white).opacity(appears).at(Point(x: 80, y: 50))
            }, playing: .scrolling(ScrollSection("story"))
        ).render()
        let styles = page.matches(of: /<defs><style>(.*?)<\/style>/).map { String($0.output.1) }
        #expect(styles.contains { $0.contains("@property --blink-shown{syntax:\"&lt;number&gt;\"") })
        #expect(styles.allSatisfy { !$0.contains("<") })
    }

    /// With nothing to set apart, a page's drawing is a file's.
    @Test func whatHasNothingToSetApartIsOneDrawing() {
        let still = Self.composition { Rectangle().size(Self.dot).fill(.white) }
        #expect(SceneSVG(still).render() == SVGRenderer.drawing(of: still))
        let blurred = Self.composition { Rectangle().size(Self.dot).fill(.white).rotation(Self.turn).blur(radius: 2) }
        #expect(SceneSVG(blurred).render() == SVGRenderer.drawing(of: blurred))
    }
}
