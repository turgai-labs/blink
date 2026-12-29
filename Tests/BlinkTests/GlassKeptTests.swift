// Drawn by the video output, which is Apple's: nothing of this is built elsewhere.
#if canImport(AVFoundation)
    import Blink
    import CoreGraphics
    import Foundation
    import ImageIO
    import Metal
    import Testing

    @testable import BlinkLayout
    @testable import BlinkVideo

    /// What's kept of glass from one picture to the next is never shown as what the glass has become: a moment drawn after
    /// others looks as it does drawn by itself.
    struct GlassKeptTests {
        /// Glass over a striped ground that fades out, slides, and grows, one after another.
        static func composition(_ glass: some Element) -> Composition {
            Composition(
                Scene(size: Size(width: 200, height: 120), length: .seconds(1), background: .black) {
                    for stripe in 0..<10 {
                        Rectangle().size(Size(width: 10, height: 120)).fill(.white).at(
                            Point(x: Double(10 + stripe * 20), y: 60))
                    }
                    glass
                }, measure: CompositionTests.measure)
        }
        static var fading: [Composition] {
            let fades = Track(Opacity.solid).linear(to: .unseen, over: .seconds(1))
            let slides = Track(Point(x: 60, y: 60)).linear(to: Point(x: 140, y: 60), over: .seconds(1))
            let grows = Track(Size(width: 40, height: 40)).linear(to: Size(width: 90, height: 90), over: .seconds(1))
            let ball = Size(width: 70, height: 70)
            return [
                composition(Circle().size(ball).glass(.clear).opacity(fades).at(Point(x: 100, y: 60))),
                composition(Circle().size(ball).opacity(fades).glass(.clear).at(Point(x: 100, y: 60))),
                composition(Circle().size(ball).glass().opacity(fades).at(slides)),
                composition(Circle().size(ball).glass(.clear).at(slides)),
                composition(Circle().size(grows).glass(.clear).at(Point(x: 100, y: 60))),
            ]
        }

        private static func pixels(of file: URL) throws -> [UInt8] {
            let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            var colours = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let made = CGContext(
                data: &colours, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            let context = try #require(made)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return colours
        }

        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil }, arguments: 0..<5)
        func aMomentDrawnAfterOthersIsItself(_ index: Int) async throws {
            let composition = Self.fading[index]
            let folder = FileManager.default.temporaryDirectory.appending(path: "blink-glass-\(UUID().uuidString)")
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let moments = [0, 250, 500, 750].map { composition.scene.frame(at: .start + .milliseconds($0)) }
            let after = try await VideoRenderer().stills(of: composition, at: moments, to: folder.appending(path: "after"))
            for (place, frame) in moments.enumerated() {
                let alone = try await VideoRenderer().stills(
                    of: composition, at: [frame], to: folder.appending(path: "alone-\(place)"))
                let (one, other) = (try Self.pixels(of: after[place]), try Self.pixels(of: #require(alone.first)))
                let furthest = zip(one, other).map { abs(Int($0) - Int($1)) }.max() ?? 0
                #expect(furthest <= 4, "frame \(frame.index) is \(furthest) of 255 off drawn after others")
            }
        }

        /// Glass that changes shape while it's off the picture comes back as what it is: what was kept of its shape before
        /// it left isn't it any more.
        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
        func glassThatChangesOffThePictureComesBackAsItIs() async throws {
            let (here, away) = (Point(x: 100, y: 60), Point(x: 400, y: 60))
            let place = Track(here).hold(for: .milliseconds(100)).linear(to: away, over: .milliseconds(100))
                .hold(for: .milliseconds(400)).linear(to: here, over: .milliseconds(100))
            let corners = Track<Distance>(0).hold(for: .milliseconds(300)).linear(to: 35, over: .milliseconds(200))
            let composition = Self.composition(
                RoundedRectangle(cornerRadius: corners).size(Size(width: 70, height: 70)).glass(.clear).at(place))
            let folder = FileManager.default.temporaryDirectory.appending(path: "blink-glass-\(UUID().uuidString)")
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let moments = [0, 250, 400, 550, 800].map { composition.scene.frame(at: .start + .milliseconds($0)) }
            let after = try await VideoRenderer().stills(of: composition, at: moments, to: folder.appending(path: "after"))
            let alone = try await VideoRenderer().stills(
                of: composition, at: [moments[4]], to: folder.appending(path: "alone"))
            let (one, other) = (try Self.pixels(of: after[4]), try Self.pixels(of: #require(alone.first)))
            let furthest = zip(one, other).map { abs(Int($0) - Int($1)) }.max() ?? 0
            #expect(furthest <= 4, "back in the picture it's \(furthest) of 255 off what it is")
        }

        /// Glass that's fading is still glass: at a quarter as opaque it still bends what's behind it, a quarter as much
        /// seen, and isn't gone.
        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
        func glassThatFadesIsStillThere() async throws {
            let folder = FileManager.default.temporaryDirectory.appending(path: "blink-glass-\(UUID().uuidString)")
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let frame = Self.fading[0].scene.frame(at: .start + .milliseconds(750))
            let faded = try await VideoRenderer().stills(
                of: Self.fading[0], at: [frame], to: folder.appending(path: "faded"))
            let none = try await VideoRenderer().stills(
                of: Self.composition(Group {}), at: [frame], to: folder.appending(path: "none"))
            let (one, other) = (try Self.pixels(of: #require(faded.first)), try Self.pixels(of: #require(none.first)))
            #expect(zip(one, other).contains { abs(Int($0) - Int($1)) > 4 })
        }
    }
#endif
