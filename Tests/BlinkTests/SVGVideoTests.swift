import Blink
import BlinkLayout
import Foundation
import Testing

@testable import BlinkWeb

struct SVGVideoTests {
    static var sky: VideoAsset {
        VideoAsset(
            name: "sky", url: URL(string: "https://example.com/sky.mp4")!, container: .mp4, pixels: (400, 200),
            length: .seconds(2), hasSound: false)!
    }

    static func drawing(
        playing: SVGRenderer.Playing = .scrolling(SVGScrollingTests.section), @ElementBuilder _ elements: () -> Elements
    ) -> String {
        let scene = Scene(size: Size(width: 200, height: 100), length: .seconds(1), elements)
        return SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure), playing: playing)
    }

    /// The video is the page's own, between a drawing of what's behind it and one of what's before it.
    @Test func aVideoIsBetweenTwoDrawings() throws {
        let page = Self.drawing {
            Circle().size(Size(width: 20, height: 20)).fill(Color(sRGB: 0x111111))
            Video(Self.sky).size(Size(width: 200, height: 100))
                .at(Track(Point(x: 100, y: 50)).linear(to: Point(x: 200, y: 50), over: .seconds(1)))
            Circle().size(Size(width: 30, height: 30)).fill(Color(sRGB: 0x222222))
        }
        let parts = page.split(separator: "<video ")
        try #require(parts.count == 2)
        #expect(parts[0].contains("width=\"20\"") && !parts[0].contains("width=\"30\""))
        #expect(parts[1].hasPrefix("src=\"https://example.com/sky.mp4\" muted autoplay loop playsinline"))
        #expect(parts[1].contains("width=\"30\"") && !parts[1].contains("width=\"20\""))
        #expect(parts[0].contains("0%{transform:translate(100px,50px)}100%{transform:translate(200px,50px)}"))
        #expect(!page.contains("<script"))
    }

    @Test func aVideoIsCutToTheShapeItFills() {
        #expect(Self.drawing { Circle().fill(Self.sky).frame(width: 50, height: 50) }.contains("clip-path:path('"))
        #expect(!Self.drawing { Video(Self.sky) }.contains("clip-path"))
    }

    @Test func whatAPageCantDrawStopsTheDrawing() async {
        await #expect(processExitsWith: .failure) {
            _ = SVGVideoTests.drawing(playing: .loop) { Video(SVGVideoTests.sky) }
        }
        await #expect(processExitsWith: .failure) {
            _ = SVGVideoTests.drawing {
                Video(SVGVideoTests.sky)
                Circle().size(Size(width: 50, height: 50)).glass(.clear)
            }
        }
        await #expect(processExitsWith: .failure) {
            _ = SVGVideoTests.drawing { Video(SVGVideoTests.sky).mask { Circle().size(Size(width: 50, height: 50)) } }
        }
        await #expect(processExitsWith: .failure) {
            _ = SVGVideoTests.drawing { Circle().stroke(SVGVideoTests.sky, width: 5).frame(width: 50, height: 50) }
        }
        await #expect(processExitsWith: .failure) {
            _ = SVGVideoTests.drawing { Video(SVGVideoTests.sky).blur(radius: 4) }
        }
    }

    /// Two drawings on a page never take each other's definitions, and the same one is always written the same.
    @Test func drawingsOnAPageHaveNamesOfTheirOwn() {
        func drawing(_ color: UInt32) -> String {
            Self.drawing {
                Rectangle().fill(.linearGradient([.white, Color(sRGB: color)], from: .leading, to: .trailing))
                    .frame(width: 50, height: 50)
            }
        }
        func ids(_ drawing: String) -> Set<String> {
            Set(drawing.matches(of: /\ id="([^"]+)"/).map { String($0.output.1) })
        }
        let (one, other) = (drawing(0x112233), drawing(0x445566))
        #expect(!ids(one).isEmpty && ids(one).isDisjoint(with: ids(other)))
        #expect(one == drawing(0x112233) && !one.contains("\u{1}"))
    }
}
