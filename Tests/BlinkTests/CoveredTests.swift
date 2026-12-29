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

    /// What's left out of a picture for being behind something mustn't be missed: a scene drawn with it left out looks
    /// the same as the scene drawn with everything in it.
    struct CoveredTests {
        private static func composition(@ElementBuilder _ elements: () -> Elements) -> Composition {
            Composition(
                Scene(size: Size(width: 400, height: 200), length: .seconds(3), elements),
                measure: CompositionTests.measure)
        }
        private static let dot = Size(width: 20, height: 20)
        private static var wall: Painted { Rectangle().size(Size(width: 200, height: 150)).fill(Color(sRGB: 0x203040)) }

        /// Scenes where things are behind others: all through, for a while, as something slides over them, as they move
        /// behind something, under a mask, behind glass, and with a shadow that falls outside what covers them.
        static var scenes: [Composition] {
            [
                composition {
                    Rectangle().size(dot).fill(.white).at(Point(x: 100, y: 100))
                    wall.at(Point(x: 100, y: 100))
                },
                composition {
                    Rectangle().size(dot).fill(.white).at(Point(x: 100, y: 100))
                    Run(from: .start + .seconds(1), end: .after(.seconds(1))) { wall.at(Point(x: 100, y: 100)) }
                },
                composition {
                    Rectangle().size(dot).fill(.white).at(Point(x: 100, y: 100))
                    Circle().size(dot).fill(.white).at(Point(x: 300, y: 60))
                    wall.at(Track(Point(x: -200, y: 100)).linear(to: Point(x: 600, y: 100), over: .seconds(3)))
                },
                composition {
                    Stack(.layered) {
                        Rectangle().size(dot).fill(.white)
                        Circle().size(dot).fill(Color(sRGB: 0xf07a28))
                    }
                    .at(Track(Point(x: 40, y: 60)).linear(to: Point(x: 360, y: 140), over: .seconds(3)))
                    .rotation(Track(Angle.degrees(0)).linear(to: .degrees(180), over: .seconds(3)))
                    wall.at(Point(x: 200, y: 100))
                },
                composition {
                    Stack(.layered) { Rectangle().size(dot).fill(.white) }
                        .shadow(color: .white, radius: 2, x: 45, y: 0).at(Point(x: 200, y: 100))
                    Rectangle().size(Size(width: 32, height: 32)).fill(.black).at(Point(x: 200, y: 100))
                },
                composition {
                    Rectangle().size(dot).fill(.white).at(Point(x: 200, y: 100)).blur(radius: 6)
                    Rectangle().size(Size(width: 30, height: 30)).fill(.black).at(Point(x: 200, y: 100))
                    RoundedRectangle(cornerRadius: 30).size(Size(width: 120, height: 90)).fill(Color(sRGB: 0x2864e8))
                        .at(Track(Point(x: 100, y: 100)).linear(to: Point(x: 300, y: 100), over: .seconds(3)))
                },
                composition {
                    Rectangle().size(dot).fill(.white).at(Point(x: 200, y: 100))
                    Rectangle().size(Size(width: 120, height: 60)).glass().at(Point(x: 200, y: 100))
                    Rectangle().size(Size(width: 40, height: 40)).fill(Color(sRGB: 0xf2708f)).at(Point(x: 200, y: 100))
                },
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

        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil }, arguments: 0..<7)
        func whatsLeftOutIsntMissed(_ index: Int) async throws {
            let composition = Self.scenes[index]
            let frames = [0, 500, 750, 1480, 1500, 2000, 2250, 2980].map {
                composition.scene.frame(at: .start + .milliseconds($0))
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: "blink-covered-\(UUID().uuidString)")
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let less = try await VideoRenderer().stills(of: composition, at: frames, to: folder.appending(path: "less"))
            let all = try await VideoRenderer().stills(
                of: composition.withNothingCovered, at: frames, to: folder.appending(path: "all"))
            for (frame, (one, other)) in zip(frames, zip(less, all)) {
                let (drawn, whole) = (try Self.pixels(of: one), try Self.pixels(of: other))
                // A blur isn't drawn quite the same each time.
                let furthest = zip(drawn, whole).map { abs(Int($0) - Int($1)) }.max() ?? 0
                #expect(furthest <= 4, "frame \(frame.index) is \(furthest) of 255 off with things left out")
            }
        }

        /// And these scenes do leave something out at some moment, so what's compared isn't the same picture twice: all
        /// but the two where nothing may be, the box whose shadow shows and the box seen through glass.
        @Test func theseScenesLeaveThingsOut() {
            for (index, composition) in Self.scenes.enumerated() {
                #expect(composition.covered.isEmpty == [4, 6].contains(index), "scene \(index)")
            }
        }
    }
#endif
