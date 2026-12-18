import Blink
import BlinkLayout
import Foundation
import ImageIO
import Testing

@testable import BlinkWeb

struct SVGGlassTests {
    /// Glass over stripes, beside a box it never reaches.
    static var scene: Scene {
        Scene(size: Size(width: 600, height: 200), length: .seconds(1)) {
            Box(size: Size(width: 160, height: 160)).fill(Color(sRGB: 0xff3b30)).at(Point(x: 100, y: 100))
            Box(size: Size(width: 100, height: 100)).fill(Color(sRGB: 0x0a84ff)).at(Point(x: 520, y: 100))
            Box(size: Size(width: 150, height: 74)).radius(37).glass(.regular).at(Point(x: 120, y: 100))
        }
    }

    static var drawing: String {
        SVGRenderer.drawing(of: Composition(scene, measure: CompositionTests.measure))
    }

    @Test func glassCopiesOnlyWhatPassesUnderIt() {
        let copies = Self.drawing.matches(of: /<use href="#blink-layer-([^"]+)"/).map { String($0.output.1) }
        #expect(copies == ["box_2d_0"])
    }

    /// WebKit drops a whole filter one of whose pictures has no area, as a capsule's side pieces would.
    @Test func noPieceOfAMapIsEmpty() {
        let images = Self.drawing.matches(of: /<feImage [^>]*>/).map { String($0.output) }
        #expect(!images.isEmpty)
        #expect(images.allSatisfy { !$0.contains("width=\"0\"") && !$0.contains("height=\"0\"") })
    }

    @Test func aPNGReadsBackAsItsPixels() throws {
        let rgb: [UInt8] = [255, 0, 0, 0, 255, 0, 0, 0, 255, 10, 20, 30]
        let file = SVGRenderer.PNG.file(width: 2, height: 2, rgb: rgb)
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
}
