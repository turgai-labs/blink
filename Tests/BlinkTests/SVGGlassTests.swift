import Blink
import BlinkGlassMap
import BlinkLayout
import Foundation
import Testing

@testable import BlinkWeb

#if canImport(ImageIO)
    import ImageIO
#endif

struct SVGGlassTests {
    /// Glass over stripes, growing, beside a box it never reaches.
    static var scene: Scene {
        Scene(size: Size(width: 600, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 160, height: 160)).fill(Color(sRGB: 0xff3b30)).at(Point(x: 100, y: 100))
            Rectangle().size(Size(width: 100, height: 100)).fill(Color(sRGB: 0x0a84ff)).at(Point(x: 520, y: 100))
            // A capsule growing wider: its map in nine pieces, whose sides have no area.
            RoundedRectangle(cornerRadius: 37).size(
                Track(Size(width: 150, height: 74)).slowInOut(to: Size(width: 200, height: 74), over: .seconds(1))
            ).glass(.regular).at(Point(x: 120, y: 100))
        }
    }

    static var drawing: String {
        SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
    }

    @Test func glassCopiesOnlyWhatPassesUnderIt() {
        let copies = Self.drawing.nameless.matches(of: /<use href="#blink-layer-([^"]+)"/).map { String($0.output.1) }
        #expect(copies == ["shape_2d_0"])
    }

    /// Glass in the shape of text finds what's behind it too, though its pieces are known by more than its layer.
    @Test func textGlassCopiesWhatPassesUnderIt() {
        let scene = Scene(size: Size(width: 600, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 600, height: 200)).fill(Color(sRGB: 0xff3b30)).at(Point(x: 300, y: 100))
            Text("Glass").font(.system(size: 60)).glass(.clear).at(Point(x: 300, y: 100))
        }
        let drawing = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        #expect(drawing.nameless.contains("<use href=\"#blink-layer-shape_2d_0\""))
    }

    /// Glass over a group sees what the group draws, as one: its two circles covered together, its see-through frame
    /// not at all.
    @Test func glassOverAGroupCoversWhatItDraws() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Stack(.layered) {
                Rectangle().size(Size(width: 290, height: 180)).fill(Color(sRGB: 0xffffff).with(alpha: 0))
                Circle().size(Size(width: 180, height: 180)).fill(.white).at(Point(x: 90, y: 90))
                Circle().size(Size(width: 180, height: 180)).fill(.white).at(Point(x: 200, y: 90))
            }
            .glass(.clear).at(Point(x: 200, y: 100))
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        var glass: [Layer] = []
        composition.visitLayers { layer in
            if layer.filters.contains(where: { if case .glass = $0 { true } else { false } }) { glass.append(layer) }
        }
        guard let group = glass.first else {
            Issue.record("no glass")
            return
        }
        var coverage = Coverage(origin: .zero, width: 290, height: 180, pixels: 1)
        if let outline = group.outline(own: .start, scene: .start, .none, glyphs: [:]) { coverage.draw(outline) }
        func covered(_ x: Int, _ y: Int) -> Bool { coverage.covered[y * coverage.columns + x] }
        // Both circles' middles and where they overlap; not the frame's corners, which only the see-through box covers.
        #expect(covered(90, 90) && covered(200, 90) && covered(145, 90))
        #expect(!covered(2, 2) && !covered(287, 177))
    }

    /// Frosted glass isn't bent, but keeps its light, colour and shadow.
    @Test func frostedGlassIsNotBent() {
        let drawing = SVGRenderer.drawing(
            of: Composition(Self.still, measure: CompositionTests.measure), glass: .frosted)
        #expect(!drawing.contains("feDisplacementMap") && !drawing.contains("<feImage"))
        #expect(
            drawing.contains("plus-lighter") && drawing.contains("result=\"coloured\"") && drawing.contains("-shadow"))
        let exact = SVGRenderer.drawing(of: Composition(Self.still, measure: CompositionTests.measure))
        #expect(exact.contains("feDisplacementMap"))
    }

    /// Glass that holds still over stripes.
    static var still: Scene {
        Scene(size: Size(width: 600, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 160, height: 160)).fill(Color(sRGB: 0xff3b30)).at(Point(x: 100, y: 100))
            RoundedRectangle(cornerRadius: 37).size(Size(width: 150, height: 74)).glass(.regular).at(
                Point(x: 120, y: 100))
        }
    }

    /// WebKit drops a whole filter one of whose pictures has no area, as a capsule's side pieces would.
    @Test func noPieceOfAMapIsEmpty() {
        let images = Self.drawing.matches(of: /<feImage [^>]*>/).map { String($0.output) }
        #expect(!images.isEmpty)
        #expect(images.allSatisfy { !$0.contains("width=\"0\"") && !$0.contains("height=\"0\"") })
    }

    #if canImport(ImageIO)
        @Test func aPNGReadsBackAsItsPixels() throws {
            let rgb: [UInt8] = [255, 0, 0, 0, 255, 0, 0, 0, 255, 10, 20, 30]
            let file = SVGRenderer.PNG.file(width: 2, height: 2, pixels: rgb)
            let source = try #require(CGImageSourceCreateWithData(Data(file) as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 2 && image.height == 2)
            var pixels = [UInt8](repeating: 0, count: 16)
            let space = try #require(image.colorSpace)
            let context = try #require(
                CGContext(
                    data: &pixels, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 2))
            #expect((0..<4).flatMap { Array(pixels[$0 * 4..<$0 * 4 + 3]) } == rgb)
        }
    #endif

    /// Glass in a capsule is masked to a capsule in SVG, as in every output: its corners half its shorter side, though
    /// a capsule's radius is endless, which SVG can't write.
    @Test func capsuleGlassIsACapsule() {
        let scene = Scene(size: Size(width: 300, height: 200), length: .seconds(1), background: .black) {
            Rectangle().size(Size(width: 150, height: 74)).fill(Color.white.with(alpha: 0)).glassEffect(
                .regular, in: .capsule
            )
            .at(Point(x: 150, y: 100))
        }
        let drawing = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        #expect(drawing.contains("<rect width=\"150\" height=\"74\" rx=\"37\""))
    }

    /// Glass in a shape that fills only the foot of its frame is worked out over that foot, and its map is of that
    /// foot: the empty frame over it is nothing to a browser.
    @Test func glassIsWorkedOutOnlyOverWhatItCovers() throws {
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(1)) {
            Rectangle().size(Size(width: 400, height: 300)).fill(Color(sRGB: 0xff3b30)).at(Point(x: 200, y: 150))
            Path("M0 240H400V300H0Z", in: Size(width: 400, height: 300)).size(Size(width: 400, height: 300))
                .glass(.clear).at(Point(x: 200, y: 150))
        }
        let drawing = SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
        func number(_ name: String, in element: String) throws -> Double {
            let found = try #require(element.firstMatch(of: try Regex(" \(name)=\"([-0-9.]+)\"")))
            let text = try #require(found.output[1].substring)
            return try #require(Double(text))
        }
        let map = String(try #require(drawing.firstMatch(of: /<feImage [^>]*>/)?.output))
        #expect(try number("y", in: map) == 238 && number("height", in: map) == 64)
        let filter = String(try #require(drawing.firstMatch(of: /<filter [^>]*>/)?.output))
        #expect(try number("y", in: filter) >= 200 && number("height", in: filter) <= 102)
    }
}
