import Blink
import BlinkLayout
import Foundation
import Testing

@testable import BlinkWeb

/// A drawing that plays draws with each of its typefaces from its first frame, by a letter nobody sees, until the
/// scene's own text in it shows: a browser takes longer than a frame to draw with a typeface for the first time.
struct SVGReadyTypefaceTests {
    private static var geist: Typeface {
        get throws { try Typeface(name: "Geist", url: URL(string: "https://example.com/Geist.ttf")!) }
    }

    private static func drawing(@ElementBuilder _ elements: () -> Elements) -> String {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(4), elements)
        return SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
    }

    /// The letter nobody sees, as it's written.
    private static var letter: Regex<(Substring, Substring, Substring)> {
        /<text font-family="Geist" font-size="1" opacity="0"[^>]*>(<animate[^>]*\/>)([^<]*)<\/text>/
    }

    @Test func textThatShowsLaterHasItsTypefaceDrawnWithUntilItDoes() throws {
        let geist = try Self.geist
        let drawing = Self.drawing {
            Run(from: .start + .seconds(1)) { Text("look").font(.custom(geist, size: 40)) }
        }
        let found = try #require(drawing.firstMatch(of: Self.letter))
        // One of its own letters, there from the start and gone as the text shows, a quarter of the way in.
        #expect(found.output.2 == "k")
        #expect(found.output.1.contains("values=\"inline;none\""))
        #expect(found.output.1.contains("keyTimes=\"0;0.25\""))
    }

    @Test func textThereFromTheStartNeedsNothing() throws {
        let geist = try Self.geist
        #expect(!Self.drawing { Text("look").font(.custom(geist, size: 40)) }.contains("font-size=\"1\""))
    }

    @Test func itsTheFirstTextInTheTypefaceThatCounts() throws {
        let geist = try Self.geist
        let drawing = Self.drawing {
            Run(from: .start + .seconds(3)) { Text("late").font(.custom(geist, size: 40)) }
            Run(from: .start + .seconds(2)) { Text("soon").font(.custom(geist, size: 40)) }
        }
        #expect(try #require(drawing.firstMatch(of: Self.letter)).output.1.contains("keyTimes=\"0;0.5\""))
    }

    @Test func thePlatformsOwnFontNeedsNothing() {
        #expect(!Self.drawing { Run(from: .start + .seconds(1)) { Text("look") } }.contains("font-size=\"1\""))
    }

    @Test func aStillHasNone() throws {
        let geist = try Self.geist
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(4)) {
            Run(from: .start + .seconds(1)) { Text("look").font(.custom(geist, size: 40)) }
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        #expect(!SVGRenderer.drawing(of: composition, at: .start + .seconds(2)).contains("font-size=\"1\""))
    }

    @Test func whenTextFirstShows() throws {
        let geist = try Self.geist
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(4)) {
            Text("in the platform's own")
            Run(from: .start + .seconds(1), end: .after(.seconds(1))) {
                Run(from: .start + .milliseconds(500)) { Text("look").font(.custom(geist, size: 40)) }
            }
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        #expect(composition.firstShows(geist) == .start + .milliseconds(1500))
    }
}
