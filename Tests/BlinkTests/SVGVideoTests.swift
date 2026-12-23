import Blink
import BlinkLayout
import Foundation
import Testing

@testable import BlinkWeb

struct SVGVideoTests {
    static var sky: VideoAsset {
        try! VideoAsset(
            name: "sky", url: URL(string: "https://example.com/sky.mp4")!, container: .mp4, pixels: (400, 200),
            length: .seconds(2), hasSound: false)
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

    static func file(_ name: String) throws -> [UInt8] {
        let tests = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return [UInt8](try Data(contentsOf: tests.appending(path: "Videos/\(name).mp4")))
    }

    static func source(_ name: String) throws -> VideoAsset.Source {
        try VideoAsset.Source(bytes: try file(name), url: try #require(URL(string: "\(name).mp4?a&b")))
    }

    /// As ffmpeg says of the same files: H.264 High, level 1; HEVC Main, level 1; AV1 Main, level 2, 8 bits.
    @Test(arguments: [("h264", "avc1.64000a"), ("hevc", "hvc1.1.6.L30.90"), ("av1", "av01.0.00M.08")])
    func aSourceKnowsItsCodec(name: String, codec: String) throws {
        #expect(try Self.source(name).codec == codec)
    }

    /// A browser plays the first it can: the page's choices in order, the last the one everything plays.
    @Test func aPageListsAVideosSources() throws {
        let video = try VideoAsset(
            name: "clip", sources: [Self.source("av1"), Self.source("hevc"), .init(bytes: Self.file("h264"))])
        let page = Self.drawing { Video(video) }
        let sources = page.matches(of: /<source src="([^"]{1,40})[^>]*>/).map { String($0.output.1) }
        #expect(sources.count == 3)
        #expect(sources.prefix(2) == ["av1.mp4?a&amp;b", "hevc.mp4?a&amp;b"] && sources[2].hasPrefix("data:video/mp4"))
        #expect(page.contains("type=\"video/mp4; codecs=&quot;av01.0.00M.08&quot;\""))
        #expect(!page.contains("<video src"))
    }

    /// One source is the video its file is.
    @Test func aVideoOfOneSourceIsItsFile() throws {
        let file = try Self.file("h264")
        #expect(try VideoAsset(name: "clip", sources: [.init(bytes: file)]) == VideoAsset(name: "clip", bytes: file))
        let linked = try VideoAsset(name: "clip", sources: [Self.source("h264")])
        #expect(Self.drawing { Video(linked) }.contains("<video src=\"h264.mp4?a&amp;b\""))
    }

    @Test func sourcesThatArentOneVideoSayWhy() throws {
        let (clip, small) = (try VideoAsset.Source(bytes: VideoTests.file()), try Self.source("av1"))
        #expect(throws: AssetFailure.noSources) { try VideoAsset(name: "clip", sources: []) }
        #expect(throws: AssetFailure.name("a clip", allowed: "letters, digits, - and _")) {
            try VideoAsset(name: "a clip", sources: [small])
        }
        #expect(throws: AssetFailure.size("av1.mp4?a&b", last: "a file given as bytes")) {
            try VideoAsset(name: "clip", sources: [small, clip])
        }
        #expect(throws: AssetFailure.file("a file given as bytes", isNot: "an MP4 or QuickTime video")) {
            try VideoAsset.Source(bytes: [1, 2, 3])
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
