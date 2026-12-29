#if canImport(AVFoundation)
    import AVFoundation
    import Blink
    import BlinkVideo
    import Foundation
    import ImageIO
    import Metal
    import Testing

    /// Videos rendered to files: a render that fails leaves what was there, and a draft keeps its scene's time.
    struct VideoRendererTests {
        static var folder: URL {
            FileManager.default.temporaryDirectory.appending(path: "blink-video-\(UUID())", directoryHint: .isDirectory)
        }

        /// A render that fails partway, once its file is being written, leaves the file it was to replace as it was,
        /// and nothing of its own beside it.
        @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a GPU"))
        func aFailedRenderLeavesTheFileItWasToReplace() async throws {
            let folder = Self.folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let url = folder.appending(path: "scene.mov")
            let old = Data("the video already here".utf8)
            try old.write(to: url)
            // A clip whose file isn't there: decoding it fails as the frame showing it is drawn.
            let missing = try VideoAsset(
                name: "missing", url: folder.appending(path: "nowhere.mp4"), container: .mp4,
                pixels: (width: 64, height: 36), length: .seconds(1), hasSound: false)
            let scene = Scene(size: Size(width: 64, height: 36), rate: .fps30, length: .seconds(1)) {
                Video(missing).at(Point(x: 32, y: 18))
            }
            await #expect(throws: (any Error).self) { try await VideoRenderer().render(scene, to: url) }
            #expect(try Data(contentsOf: url) == old)
            #expect(
                try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)) == ["scene.mov"]
            )
        }

        /// An emoji has no outline, which text is drawn by: it's drawn in its own colours, not its text's.
        @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a GPU"))
        func emojiAreDrawnInTheirOwnColours() async throws {
            let folder = Self.folder
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let scene = Scene(size: Size(width: 100, height: 100), length: .seconds(1), background: .black) {
                Text("🔴").font(.system(size: 60)).color(.white).at(Point(x: 50, y: 50))
            }
            let still = try #require(
                try await VideoRenderer().stills(scene, at: [scene.frame(at: .start)], to: folder).first)
            let image = try #require(
                CGImageSourceCreateWithURL(still as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            var middle = [UInt8](repeating: 0, count: 4)
            let context = try #require(
                CGContext(
                    data: &middle, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: -50, y: -50, width: 100, height: 100))
            #expect(middle[0] > 150 && middle[1] < 100 && middle[2] < 100)
        }

        /// A scene of 100 points square, drawn with three pixels to a point, is a picture of 300: sharper, not bigger in
        /// the scene.
        @Test func aStillIsDrawnWithSoManyPixelsToAPoint() async throws {
            let folder = Self.folder
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let scene = Scene(size: Size(width: 100, height: 100), length: .seconds(1), background: .black) {
                Rectangle().size(Size(width: 50, height: 100)).fill(.white).at(Point(x: 25, y: 50))
            }
            let still = try #require(
                try await VideoRenderer().stills(scene, at: [scene.frame(at: .start)], to: folder, scale: 3).first)
            let image = try #require(
                CGImageSourceCreateWithURL(still as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) })
            #expect(image.width == 300 && image.height == 300)
            var pixels = [UInt8](repeating: 0, count: 8)
            let context = try #require(
                CGContext(
                    data: &pixels, width: 2, height: 1, bitsPerComponent: 8, bytesPerRow: 8,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            // The picture's row in the middle, two pixels either side of where the box ends.
            context.draw(image, in: CGRect(x: -149, y: -150, width: 300, height: 300))
            #expect(pixels[0] > 240 && pixels[4] < 15)
        }

        /// A draft of every fourth frame of a scene at 30 frames a second shows each frame at its own time in the
        /// scene, 7.5 frames a second: its last, the scene's 57th frame, at 56/30 of a second.
        @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil, "needs a GPU"))
        func aDraftShowsEachFrameAtItsTimeInTheScene() async throws {
            let folder = Self.folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { #expect(throws: Never.self) { try FileManager.default.removeItem(at: folder) } }
            let url = folder.appending(path: "draft.mov")
            let scene = Scene(size: Size(width: 64, height: 36), rate: .fps30, length: .seconds(2)) {
                Rectangle().size(Size(width: 20, height: 20)).fill(.white).at(Point(x: 32, y: 18))
            }
            let draft = try #require(VideoRenderer.Draft(scale: 1, everyNthFrame: 4))
            let written = try await VideoRenderer().render(scene, to: url, draft: draft)
            #expect(written == 15)
            let asset = AVURLAsset(url: url)
            let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(output)
            reader.startReading()
            var times: [Double] = []
            // Only buffers holding a picture: the reader hands back markers too, with no samples.
            while let sample = output.copyNextSampleBuffer() {
                if CMSampleBufferGetNumSamples(sample) > 0 {
                    times.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
                }
            }
            #expect(times.count == 15)
            #expect(abs((times.max() ?? 0) - 56.0 / 30) < 0.001)
        }
    }
#endif
