import Blink
import Testing

@_spi(Reading) @testable import BlinkLayout

struct GlassTests {
    static func items(_ scene: Scene, at moment: Moment = .start) -> [Picture.Item] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all
    }

    @Test func glassIsAFilterOnTheElementsPicture() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Text("Glass").glass(.regular.tint(Color(sRGB: 0xff0000)))
        }
        let filtered = FilterTests.filtered(Self.items(scene))
        #expect(filtered.count == 1)
        guard case .glass(let glass) = filtered.first?.filter else {
            Issue.record("no glass")
            return
        }
        #expect(glass.variant == .regular && glass.tint == Color(sRGB: 0xff0000) && glass.scale == 1)
        // Its shape is the text's own picture.
        #expect(filtered.first?.items.all.contains { if case .text = $0 { true } else { false } } == true)
    }

    /// A glass that only moves is as many pixels big in every frame, so what's made for its shape is kept.
    @Test func glassThatOnlyMovesKeepsItsSize() {
        let scene = Scene(size: Size(width: 1280, height: 720), length: .seconds(3)) {
            Circle().size(Size(width: 200, height: 200)).glass(.clear)
                .at(Track(Point(x: 820, y: 520)).slowInOut(to: Point(x: 1100, y: 520), over: .seconds(3)))
        }
        let composition = Composition(scene, measure: CompositionTests.measure)
        let sizes = (0..<180).compactMap { frame -> [Int]? in
            let items = composition.picture(at: .seconds(Double(frame) / 60)).items.all
            guard let filtered = FilterTests.filtered(items).first, case .glass(let look) = filtered.filter else {
                return nil
            }
            return Picture.area(of: filtered, look).flatMap {
                Picture.pixels(of: $0, at: 1, in: (1280, 720)).map { [$0.width, $0.height] }
            }
        }
        #expect(sizes.count == 180 && Set(sizes).count == 1)
    }

    @Test func glassIsDrawnAsBigAsItsLayerIs() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 40, height: 40)).glass(.clear).scale(2)
        }
        guard case .glass(let glass) = FilterTests.filtered(Self.items(scene)).first?.filter else {
            Issue.record("no glass")
            return
        }
        #expect(glass.variant == .clear && glass.scale == 2)
    }

    @Test func aGlassEffectIsAPaneBehindTheElementInItsShape() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Text("Play").padding(Insets(10)).glassEffect(.regular, in: .capsule)
        }
        let items = Self.items(scene)
        // A pane behind, its glass on it, and the text in front, not glass itself.
        let filtered = FilterTests.filtered(items)
        #expect(filtered.count == 1)
        let pane = filtered.first?.items.all.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle } else { nil }
        }.first
        #expect(pane.map { $0.radius.points >= $0.size.height.points / 2 } == true)
        let front = items.compactMap { if case .text(let text) = $0 { text } else { nil } }
        #expect(front.map(\.string) == ["Play"])
        #expect(
            items.firstIndex { if case .filtered = $0 { true } else { false } }! < items.firstIndex {
                if case .text = $0 { true } else { false }
            }!)
    }

    @Test func aGlassEffectInARectangleIsRoundedAsGiven() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 100, height: 60)).fill(.white).glassEffect(.clear, in: .rect(cornerRadius: 12))
        }
        let pane = FilterTests.filtered(Self.items(scene)).first?.items.all.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle } else { nil }
        }.first
        #expect(pane?.radius == 12)
    }

    @Test func glassSeesWhatsDrawnBeforeItAndNothingAfter() {
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            Rectangle().size(Size(width: 10, height: 10)).named("first")
            Stack(.layered) {
                Rectangle().size(Size(width: 20, height: 20)).named("second")
                Rectangle().size(Size(width: 30, height: 30)).glass(.clear).named("glass")
                // Seen through, as what's all under something solid isn't in the picture at all.
                Rectangle().size(Size(width: 40, height: 40)).fill(Color.white.with(alpha: 0.5)).named("after")
            }
            .mask { Rectangle().size(Size(width: 100, height: 100)) }
            Rectangle().size(Size(width: 50, height: 50)).fill(Color.white.with(alpha: 0.5)).named("last")
        }
        let items = Self.items(scene)
        func every(_ items: [Picture.Item]) -> [Picture.Item] {
            var every: [Picture.Item] = []
            for item in items { item.visit { every.append($0) } }
            return every
        }
        let glass = every(items).first { $0.isGlass }!
        let before = Picture.items(items, before: glass.identity)
        func boxes(_ items: [Picture.Item]) -> [Double] {
            every(items).compactMap { item -> Double? in
                if case .rectangle(let rectangle) = item { rectangle.size.width.points } else { nil }
            }
        }
        // Everything before it, the mask kept whole, and nothing from it on: not itself, and not what comes after.
        #expect(boxes(before) == [10, 20, 100])
    }
}

#if canImport(AVFoundation)
    import BlinkVideo
    import CoreGraphics
    import Foundation
    import ImageIO
    import Metal

    struct GlassDrawingTests {
        /// Glass over black, as the video output draws it: the middle of each pane as bright as Apple's glass makes
        /// black, measured, and black left black where there's no glass.
        @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a GPU"))
        func glassOverBlackIsAsBrightAsApplesIs() async throws {
            let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1), background: .black) {
                Circle().size(Size(width: 120, height: 120)).glass(.clear).at(Point(x: 100, y: 100))
                Circle().size(Size(width: 120, height: 120)).glass(.regular).at(Point(x: 300, y: 100))
            }
            let folder = FileManager.default.temporaryDirectory.appending(path: "blink-glass-\(UUID())")
            defer { try? FileManager.default.removeItem(at: folder) }
            let still = try #require(
                try await VideoRenderer().stills(scene, at: [scene.frame(at: .start)], to: folder).first)
            let source = try #require(CGImageSourceCreateWithURL(still as CFURL, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            func grey(_ x: Int, _ y: Int) throws -> Int {
                let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
                var pixel = [UInt8](repeating: 0, count: 4)
                let context = try #require(
                    CGContext(
                        data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.draw(
                    image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
                return Int(pixel[1])
            }
            // Apple's 120-point circles over black: clear 32, regular 103.
            #expect(abs(try grey(100, 100) - 32) <= 4)
            #expect(abs(try grey(300, 100) - 103) <= 4)
            #expect(try grey(200, 20) <= 2)
        }
    }
#endif
