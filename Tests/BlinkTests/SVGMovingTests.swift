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

    /// With nothing to set apart, a page's drawing is a file's.
    @Test func whatHasNothingToSetApartIsOneDrawing() {
        let still = Self.composition { Rectangle().size(Self.dot).fill(.white) }
        #expect(SceneSVG(still).render() == SVGRenderer.drawing(of: still))
        let blurred = Self.composition { Rectangle().size(Self.dot).fill(.white).rotation(Self.turn).blur(radius: 2) }
        #expect(SceneSVG(blurred).render() == SVGRenderer.drawing(of: blurred))
    }
}
