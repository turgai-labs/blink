import Blink
@_spi(Reading) import BlinkLayout
import Testing

@testable import BlinkWeb

/// A drawing has each thing of its scene for as long as it lives, as the composition says.
struct SVGLivesTests {
    private static let dot = Size(width: 20, height: 20)

    private static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
        Composition(
            Scene(size: Size(width: 400, height: 200), rate: .fps30, length: .seconds(4), elements),
            measure: CompositionTests.measure)
    }

    private static func stretch(_ from: Double, _ to: Double) -> ClosedRange<Moment> {
        Moment.start + .seconds(from)...Moment.start + .seconds(to)
    }

    /// A card in a run that fades in after the run starts and out before it's cut.
    private static var card: Composition {
        composition {
            Run(from: .start + .seconds(1), end: .after(.seconds(2))) {
                Rectangle().size(dot).fill(.white)
                    .opacity(
                        Track(Opacity.unseen).hold(for: .milliseconds(500)).move(to: .solid, over: .zero, .linear)
                            .hold(for: .seconds(1)).move(to: .unseen, over: .zero, .linear))
            }
        }
    }

    @Test func aDrawingHasItForAsLong() {
        let drawing = SVGRenderer.drawing(of: Self.card)
        #expect(drawing.contains("attributeName=\"display\" values=\"none;inline;none\" keyTimes=\"0;0.375;0.625\""))
        // Once: what holds it says nothing more.
        #expect(drawing.ranges(of: "attributeName=\"display\"").count == 1)
    }

    @Test func aStillHasOnlyWhatsInItsPicture() {
        #expect(!SVGRenderer.drawing(of: Self.card, at: .start + .seconds(1)).contains("<rect width=\"20\""))
        #expect(SVGRenderer.drawing(of: Self.card, at: .start + .seconds(2)).contains("<rect width=\"20\""))
    }
}
