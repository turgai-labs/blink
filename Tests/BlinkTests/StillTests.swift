#if os(macOS)
    import Blink
    import BlinkCoreText
    import BlinkLayout
    @testable import BlinkUI
    import BlinkVideo
    import BlinkWeb
    import CoreGraphics
    import Foundation
    import ImageIO
    import Metal
    import SwiftUI
    import Testing
    import UniformTypeIdentifiers
    import WebKit

    /// Each output's drawing of each small scene against the still of it kept in `Tests/Stills`. Where one differs, what
    /// was kept, what's drawn now and where they differ are put side by side in `out/stills`. When the change is meant,
    /// `BLINK_KEEP_STILLS=1 swift test --filter StillTests` keeps what's drawn now.
    @MainActor @Suite(.serialized) struct StillTests {
        enum Output: String, CaseIterable { case video, swiftUI, svg }

        nonisolated static let repository = (0..<3).reduce(URL(filePath: #filePath)) { url, _ in
            url.deletingLastPathComponent()
        }
        nonisolated static let kept = repository.appending(path: "Tests/Stills")
        /// The macOS the stills were drawn on: another draws its fonts and its glass a little differently.
        nonisolated static let system = kept.appending(path: "macOS.txt")
        nonisolated static let isKeeping = ProcessInfo.processInfo.environment["BLINK_KEEP_STILLS"] != nil
        nonisolated static var thisSystem: String {
            let version = ProcessInfo.processInfo.operatingSystemVersion
            return "\(version.majorVersion).\(version.minorVersion)"
        }
        nonisolated static func canCompare() throws -> Bool {
            guard MTLCreateSystemDefaultDevice() != nil else { return false }
            return try isKeeping || String(contentsOf: system, encoding: .utf8) == thisSystem
        }
        /// How far a colour may be from the one kept, of 255: a blur isn't drawn quite the same each time.
        nonisolated static let tolerance = 4

        @Test(
            .enabled("needs a GPU, and the macOS the stills were drawn on") { try StillTests.canCompare() },
            arguments: StillScene.allCases, Output.allCases)
        func drawsAsKept(_ still: StillScene, _ output: Output) async throws {
            let typeface = try Typeface(name: "Geist", bytes: Self.bytes(of: "Fonts/Geist/Geist[wght].ttf"))
            let picture = try ImageAsset(name: "horizon", bytes: Self.bytes(of: "Examples/Assets/horizon.png"))
            let scene = still.scene(typeface: typeface, picture: picture)
            let drawn = try await Self.draw(scene, at: still.moment, by: output)
            let name = "\(still.rawValue)-\(output.rawValue).png"
            let file = Self.kept.appending(path: name)
            if Self.isKeeping {
                try FileManager.default.createDirectory(at: Self.kept, withIntermediateDirectories: true)
                try drawn.write(to: file)
                try Self.thisSystem.write(to: Self.system, atomically: true, encoding: .utf8)
                return
            }
            let before = try Pixels(contentsOf: file)
            let difference = before.difference(from: drawn)
            guard difference > Self.tolerance else { return }
            let folder = Self.repository.appending(path: "out/stills")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let sheet = folder.appending(path: name)
            try before.beside(drawn).write(to: sheet)
            Issue.record("differs by up to \(difference) of 255: see \(sheet.path(percentEncoded: false))")
        }

        /// A moment looks the same however it was come to: drawn on one stage after other moments, later and earlier,
        /// it's the still kept of it, with nothing of the others left in it.
        @Test(
            .enabled("needs a GPU, and the macOS the stills were drawn on") { try StillTests.canCompare() },
            arguments: StillScene.allCases, [Output.video, .swiftUI])
        func drawsTheSameAfterOtherMoments(_ still: StillScene, _ output: Output) async throws {
            let typeface = try Typeface(name: "Geist", bytes: Self.bytes(of: "Fonts/Geist/Geist[wght].ttf"))
            let picture = try ImageAsset(name: "horizon", bytes: Self.bytes(of: "Examples/Assets/horizon.png"))
            let scene = still.scene(typeface: typeface, picture: picture)
            let moments: [Moment] = [.milliseconds(100), .milliseconds(1900), .milliseconds(1200), still.moment]
            let drawn: Pixels
            switch output {
            case .video:
                let folder = FileManager.default.temporaryDirectory.appending(path: "blink-still-\(UUID())")
                defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
                let files = try await VideoRenderer().stills(scene, at: moments.map(scene.frame(at:)), to: folder)
                drawn = try Pixels(contentsOf: #require(files.last))
            case .swiftUI:
                let composition = Composition(scene, measure: .coreText)
                let (width, height) = (scene.size.width.points, scene.size.height.points)
                let staged = Staged(Decoded())
                func draw(_ moment: Moment) throws -> Pixels {
                    let picture = composition.picture(at: scene.frame(at: moment))
                    let renderer = ImageRenderer(
                        content: Canvas { context, _ in
                            context.fill(
                                Path(CGRect(x: 0, y: 0, width: width, height: height)),
                                with: .color(BlinkLayout.Picture.swiftUI(picture.background)))
                            staged.draw(picture, in: context)
                        }
                        .frame(width: width, height: height))
                    renderer.scale = 1
                    return try Pixels(#require(renderer.cgImage))
                }
                for moment in moments.dropLast() { _ = try draw(moment) }
                drawn = try draw(still.moment)
            case .svg: return
            }
            let name = "\(still.rawValue)-\(output.rawValue).png"
            let before = try Pixels(contentsOf: Self.kept.appending(path: name))
            let difference = before.difference(from: drawn)
            guard difference > Self.tolerance else { return }
            let folder = Self.repository.appending(path: "out/stills")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let sheet = folder.appending(path: "after-" + name)
            try before.beside(drawn).write(to: sheet)
            Issue.record("differs by up to \(difference) of 255: see \(sheet.path(percentEncoded: false))")
        }

        /// Two white boxes, one over half of the other, faded to half on black. Each faded by itself, where both are
        /// is lighter, as the one behind shows through the one in front. As one picture they fade together, and are one
        /// grey all over.
        @Test(.enabled("needs a GPU") { MTLCreateSystemDefaultDevice() != nil }, arguments: Output.allCases)
        func whatIsOnePictureFadesTogether(_ output: Output) async throws {
            func scene(isWhole: Bool) -> Blink.Scene {
                Scene(size: Size(width: 480, height: 270), length: .seconds(1), background: .black) {
                    let boxes = Ground(size: Size(width: 480, height: 270)) {
                        Rectangle().size(Size(width: 160, height: 120)).fill(.white).at(Point(x: 200, y: 135))
                        Rectangle().size(Size(width: 160, height: 120)).fill(.white).at(Point(x: 280, y: 135))
                    }
                    if isWhole { boxes.compositingGroup().opacity(0.5) } else { boxes.opacity(0.5) }
                }
            }
            /// How light it is in the first box alone, where both are, and in the second alone.
            func greys(_ pixels: Pixels) -> [Int] {
                [150, 240, 330].map { Int(pixels.colours[(135 * Pixels.width + $0) * 4]) }
            }
            let together = greys(try await Self.draw(scene(isWhole: true), at: .start, by: output))
            #expect(abs(together[0] - together[1]) <= Self.tolerance && abs(together[1] - together[2]) <= Self.tolerance)
            #expect((100...200).contains(together[1]))
            // A drawing's group is one picture whatever it's given: only the others fade each thing by itself.
            guard output != .svg else { return }
            let apart = greys(try await Self.draw(scene(isWhole: false), at: .start, by: output))
            #expect(apart[1] > apart[0] + 30 && abs(apart[0] - apart[2]) <= Self.tolerance)
            #expect(abs(apart[0] - together[0]) <= Self.tolerance)
        }

        private static func bytes(of path: String) throws -> [UInt8] {
            [UInt8](try Data(contentsOf: repository.appending(path: path)))
        }

        private static func draw(_ scene: Blink.Scene, at moment: Moment, by output: Output) async throws -> Pixels {
            let (width, height) = (scene.size.width.points, scene.size.height.points)
            switch output {
            case .video:
                let folder = FileManager.default.temporaryDirectory.appending(path: "blink-still-\(UUID())")
                defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
                let files = try await VideoRenderer().stills(scene, at: [scene.frame(at: moment)], to: folder)
                let file = try #require(files.first)
                return try Pixels(contentsOf: file)
            case .swiftUI:
                let view = try await SceneView.ready(
                    Composition(scene, measure: .coreText), at: scene.frame(at: moment))
                let renderer = ImageRenderer(content: view.frame(width: width, height: height))
                renderer.scale = 1
                return try Pixels(#require(renderer.cgImage))
            // Playing, as a page shows it, and held at the moment, in the engine Safari has.
            case .svg:
                let page = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: height))
                let drawing = SVGRenderer.drawing(of: Composition(scene, measure: .coreText))
                page.loadHTMLString(
                    "<!doctype html><meta charset=\"utf-8\"><body style=\"margin:0\">\(drawing)", baseURL: nil)
                while page.isLoading { try await Task.sleep(for: .milliseconds(5)) }
                _ = try await page.callAsyncJavaScript(
                    """
                    const drawing = document.querySelector("svg");
                    drawing.pauseAnimations();
                    drawing.setCurrentTime(seconds);
                    await document.fonts.ready;
                    """, arguments: ["seconds": moment.sinceStart / .seconds(1)], contentWorld: .page)
                // The first one can be taken before WebKit has drawn the glass. It has by the next. Animation frames
                // can't be waited for instead, as a page in no window has none.
                _ = try await page.takeSnapshot(configuration: nil)
                let shot = try await page.takeSnapshot(configuration: nil)
                return try Pixels(#require(shot.cgImage(forProposedRect: nil, context: nil, hints: nil)))
            }
        }
    }

    /// A picture's colours, as big as the small scenes are.
    private struct Pixels {
        static let (width, height) = (480, 270)
        var colours: [UInt8]
        var width = Self.width

        init(colours: [UInt8], width: Int) { (self.colours, self.width) = (colours, width) }

        init(_ image: CGImage) throws {
            colours = [UInt8](repeating: 0, count: Self.width * Self.height * 4)
            let context = try Self.context(&colours, width: Self.width)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        }

        init(contentsOf file: URL) throws {
            let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil), "no still at \(file.path())")
            try self.init(#require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        }

        private static func context(_ colours: inout [UInt8], width: Int) throws -> CGContext {
            let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
            return try #require(
                CGContext(
                    data: &colours, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        }

        /// The furthest one of its colours is from another's.
        func difference(from other: Pixels) -> Int {
            zip(colours, other.colours).reduce(0) { max($0, abs(Int($1.0) - Int($1.1))) }
        }

        /// This, another, and where they differ in white, side by side.
        func beside(_ other: Pixels) -> Pixels {
            var sheet: [UInt8] = []
            let row = width * 4
            for start in stride(from: 0, to: colours.count, by: row) {
                sheet += colours[start..<start + row]
                sheet += other.colours[start..<start + row]
                for pixel in stride(from: start, to: start + row, by: 4) {
                    let far = (pixel..<pixel + 4).map { abs(Int(colours[$0]) - Int(other.colours[$0])) }.max() ?? 0
                    let shade: UInt8 = far > StillTests.tolerance ? UInt8(min(255, 80 + far)) : 0
                    sheet += [shade, shade, shade, 255]
                }
            }
            return Pixels(colours: sheet, width: width * 3)
        }

        func write(to file: URL) throws {
            var colours = colours
            let image = try #require(Self.context(&colours, width: width).makeImage())
            let destination = try #require(
                CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            try #require(CGImageDestinationFinalize(destination))
        }
    }
#endif
