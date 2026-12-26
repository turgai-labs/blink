#if os(macOS)
    import Blink
    import BlinkCoreText
    import BlinkLayout
    @testable import BlinkVideo
    import Foundation
    import Metal
    import Testing

    /// A renderer that goes on drawing a scene goes on holding as much, and no more. Each in a process of its own: what
    /// the GPU holds is counted for the whole process, and other tests draw at the same time.
    struct RendererMemoryTests {
        static let kilobyte = 1024

        /// A stage for a scene, and what the GPU holds once a picture has been drawn on it a few times, each waited for
        /// as a renderer waits for the frames it writes.
        private struct Drawing: ~Copyable {
            let composition: Composition
            let device: any MTLDevice
            let commands: any MTLCommandQueue
            var stage: Stage<LayerOutput>

            init(_ scene: Scene) throws {
                // All that can fail comes before anything of it is set.
                guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else {
                    throw VideoRenderer.Failure.noTexture
                }
                let output = try LayerOutput(scene: scene, scale: 2, depth: .sRGB8, device: device, commands: commands)
                composition = Composition(scene, measure: .coreText)
                (self.device, self.commands) = (device, commands)
                stage = Stage(output)
            }

            mutating func held(drawing moments: [Moment]) throws -> Int {
                for moment in moments {
                    let picture = composition.picture(at: moment)
                    try autoreleasepool { try withEffect(Showing(), by: &stage) { try $0.show(picture) } }
                    guard let done = commands.makeCommandBuffer() else { throw VideoRenderer.Failure.noTexture }
                    done.commit()
                    done.waitUntilCompleted()
                }
                return device.currentAllocatedSize
            }
        }

        /// How much more the GPU holds after glass has moved across a scene twice more: its shape is made anew now and
        /// then, as it lands on other pixels, and what it had has to go.
        static func growthAsGlassMoves() throws -> Int {
            var drawing = try Drawing(
                Scene(size: Size(width: 320, height: 180), length: .seconds(2)) {
                    Rectangle().size(Size(width: 150, height: 150)).fill(Color(sRGB: 0xe07a90)).at(Point(x: 160, y: 90))
                    RoundedRectangle(cornerRadius: 15).size(Size(width: 130, height: 80)).glass()
                        .at(Track(Point(x: 80, y: 90)).linear(to: Point(x: 240, y: 90), over: .seconds(2)))
                })
            let across = (0..<8).map { Moment.start + .milliseconds($0 * 97) }
            let held = try drawing.held(drawing: across)
            return try drawing.held(drawing: across + across) - held
        }

        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
        func glassThatMovesHoldsNoMoreAsItGoes() async {
            await #expect(processExitsWith: .success) {
                let growth = try RendererMemoryTests.growthAsGlassMoves()
                guard growth <= 256 * RendererMemoryTests.kilobyte else {
                    print("holds \(growth / RendererMemoryTests.kilobyte) KB more")
                    exit(EXIT_FAILURE)
                }
            }
        }

        /// What the GPU holds for something under a panel: before it has ever shown, then while it shows and once the
        /// panel covers it, so many times over.
        static func shownAndCovered(times: Int, softened: Bool) throws -> (before: Int, shown: [Int], covered: [Int]) {
            // Something softened is drawn big: what's kept of softening it is as big as it is, and a little is kept of
            // having drawn anything but plain shapes at all, however small.
            let size = softened ? Size(width: 1280, height: 720) : Size(width: 320, height: 180)
            let middle = Point(x: size.width.points / 2, y: size.height.points / 2)
            var drawing = try Drawing(
                Scene(size: size, length: .seconds(2)) {
                    Rectangle().size(Size(width: 150, height: 150)).fill(Color(sRGB: 0xe07a90)).at(middle)
                    if softened {
                        Rectangle().size(Size(width: 900, height: 500)).fill(.white).at(middle).blur(radius: 6)
                    } else {
                        RoundedRectangle(cornerRadius: 15).size(Size(width: 130, height: 80)).glass().at(middle)
                    }
                    Rectangle().size(size).fill(Color(sRGB: 0x102030))
                        .opacity(Track(1).hold(for: .seconds(1)).linear(to: 0, over: .milliseconds(1)))
                })
            let (covered, shown) = (
                [Moment](repeating: .start, count: 3), [Moment](repeating: .milliseconds(1500), count: 3)
            )
            var held = (before: try drawing.held(drawing: covered), shown: [Int](), covered: [Int]())
            for _ in 0..<times {
                held.shown.append(try drawing.held(drawing: shown))
                held.covered.append(try drawing.held(drawing: covered))
            }
            return held
        }

        /// What's all behind something solid holds none of its own: glass has its textures while it shows, and lets go of
        /// them once a panel covers it. What stays is small, and what the system keeps of having drawn glass at all:
        /// no more the next time it's covered, nor the time after.
        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
        func whatsHiddenHoldsNoneOfItsOwn() async {
            await #expect(processExitsWith: .success) {
                // Five times. Each time it's covered it lets go of its textures; and what's held while it's covered
                // rises by a little once, early on, and by nothing like a glass's textures over all five.
                let held = try RendererMemoryTests.shownAndCovered(times: 5, softened: false)
                let kilobyte = RendererMemoryTests.kilobyte
                let letGo = zip(held.shown, held.covered).map { $0 - $1 }.min() ?? 0
                guard letGo > 2000 * kilobyte, held.covered[4] - held.covered[0] <= 512 * kilobyte else {
                    print(
                        "shown \(held.shown.map { $0 / kilobyte }) KB, covered \(held.covered.map { $0 / kilobyte }) KB"
                    )
                    exit(EXIT_FAILURE)
                }
            }
        }

        /// What Core Animation softens layers with goes once nothing's softened: it keeps that for as long as its
        /// renderer lasts, so a covered blur would go on holding most of what it held while it showed.
        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil })
        func whatsSoftenedAndCoveredLeavesNothing() async {
            await #expect(processExitsWith: .success) {
                let held = try RendererMemoryTests.shownAndCovered(times: 3, softened: true)
                let kilobyte = RendererMemoryTests.kilobyte
                let (while_, after) = (held.shown[2] - held.before, held.covered[2] - held.before)
                guard while_ > 512 * kilobyte, after <= while_ / 4 else {
                    print("holds \(after / kilobyte) KB once it's covered, of \(while_ / kilobyte) KB while it showed")
                    exit(EXIT_FAILURE)
                }
            }
        }

        /// Glass that's all behind a panel isn't in the picture at all.
        @Test func whatsCoveredIsntInThePicture() {
            let composition = SeenTests.composition {
                RoundedRectangle(cornerRadius: 15).size(Size(width: 130, height: 80)).glass()
                Rectangle().size(Size(width: 200, height: 100)).fill(Color(sRGB: 0x102030))
            }
            #expect(composition.picture(at: .start).everyItem.count == 1)
        }
    }
#endif
