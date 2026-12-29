#if canImport(AVFoundation)
    public import Blink
    public import Foundation
    internal import BlinkCoreText
    internal import BlinkAVFoundation
    internal import BlinkLayout
    internal import AVFoundation
    internal import CoreVideo
    internal import ImageIO
    internal import Metal
    internal import UniformTypeIdentifiers

    /// Makes videos and pictures of scenes: the imperative shell, where the GPU and files are. Nonisolated: it renders
    /// in the isolation of whoever calls it, the main actor on Apple platforms unless a caller says otherwise, so a
    /// scene never has to cross from one isolation to another to be rendered.
    public struct VideoRenderer {
        private let device: any MTLDevice
        private let commands: any MTLCommandQueue

        public init() throws {
            guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else {
                throw Failure.noGPU
            }
            (self.device, self.commands) = (device, commands)
        }

        /// Renders a scene's frames into a video file, replacing one already there once the new one is whole: it's
        /// written beside it first, so a render that fails leaves the old file as it was.
        /// - Returns: how many frames were written.
        @discardableResult
        public func render(
            _ scene: Blink.Scene, to url: URL, format: Format = .hevc, draft: Draft = .full, scale: Scale = .none,
            inputs: (Frame) -> Inputs = { _ in .none }, isolation: isolated (any Actor)? = #isolation
        ) async throws -> Int {
            let files = FileManager.default
            let partial = url.deletingLastPathComponent().appending(
                path: ".\(url.deletingPathExtension().lastPathComponent)-\(UUID().uuidString).\(url.pathExtension)")
            let written: Int
            do {
                written = try await write(
                    scene, to: partial, format: format, draft: draft, scale: scale, inputs: inputs)
            } catch {
                // What was written of it goes; the file it was to replace was never touched.
                if files.fileExists(atPath: partial.path(percentEncoded: false)) {
                    do { try files.removeItem(at: partial) } catch let removal {
                        throw Failure.writer("\(error), and what was written of it, \(partial.path), stays: \(removal)")
                    }
                }
                throw error
            }
            if files.fileExists(atPath: url.path(percentEncoded: false)) {
                _ = try files.replaceItemAt(url, withItemAt: partial)
            } else {
                try files.moveItem(at: partial, to: url)
            }
            return written
        }

        /// Writes a scene's frames into a new video file. Each frame is stamped with its own time in the scene, so a
        /// draft of every nth frame lasts as long as the scene and keeps with its sound, its rate a fraction if it
        /// must be.
        private func write(
            _ scene: Blink.Scene, to url: URL, format: Format, draft: Draft, scale: Scale, inputs: (Frame) -> Inputs,
            isolation: isolated (any Actor)? = #isolation
        ) async throws -> Int {
            let fileType = Encoding.fileType(format.codec)
            let composition = Composition(scene, measure: .coreText)
            var stage = Stage(
                try LayerOutput(
                    scene: scene, scale: draft.scale * Self.pixels(scale), depth: format.depth, device: device,
                    commands: commands))
            let framesPerSecond = Double(scene.rate.perSecond) / Double(draft.everyNthFrame)
            let (width, height) = withEffect(Showing(), by: &stage) { $0.output { ($0.width, $0.height) } }
            let writer = try AVAssetWriter(outputURL: url, fileType: fileType)
            let input = AVAssetWriterInput(
                mediaType: .video,
                outputSettings: Encoding.settings(
                    format, width: width, height: height, framesPerSecond: framesPerSecond))
            let receiver = writer.inputPixelBufferReceiver(
                for: input,
                pixelBufferAttributes: CVPixelBufferCreationAttributes(
                    pixelFormatType: CVPixelFormatType(rawValue: Encoding.pixelFormat(format.depth)),
                    size: CVImageSize(width: width, height: height),
                    compatibility: [.metalTexture, .ioSurfaceCoreAnimation]))
            // The scene's sounds, mixed, written first, ahead of the picture.
            let sound = try await SoundMix.of(composition.sounds, in: scene).map {
                try SoundTrack(mix: $0, into: writer)
            }
            try writer.start()
            writer.startSession(atSourceTime: .zero)
            try await sound?.write()
            guard let pool = receiver.pixelBufferPool else {
                throw Failure.writer(writer.error.map(String.init(describing:)) ?? "no pixel buffers")
            }
            let videoFrames = VideoFrames()
            let frames = stride(from: 0, to: scene.frames.count, by: draft.everyNthFrame).map { scene.frames[$0] }
            // A frame that looks as the one before did is that one again, not drawn a second time.
            var last: (picture: Picture, buffer: CVReadOnlyPixelBuffer)?
            // Each picture from the last: only what the scene says may have changed is worked out again.
            var pictures = composition.pictures()
            // A frame the GPU is still drawing, and when it's shown: it's handed to the writer once the next one has
            // been given to the GPU, so one is drawn here while the one before is drawn there.
            var coming: (buffer: CVReadOnlyPixelBuffer, time: CMTime, drawn: AsyncStream<Void>)?
            func hand(_ frame: (buffer: CVReadOnlyPixelBuffer, time: CMTime, drawn: AsyncStream<Void>)) async throws {
                for await _ in frame.drawn {}
                try await receiver.append(frame.buffer, with: frame.time)
            }
            for frame in frames {
                let time = CMTime(value: CMTimeValue(frame.index), timescale: CMTimeScale(scene.rate.perSecond))
                let picture = pictures.picture(at: frame, inputs(frame))
                if let last, last.picture == picture {
                    // The frame before again: after it, once it's there.
                    if let before = coming.take() { try await hand(before) }
                    try await receiver.append(last.buffer, with: time)
                    continue
                }
                let stills = try await videoFrames.frames(of: picture)
                try withEffect(Showing(), by: &stage) { showing in
                    showing.output { $0.take(stills, for: picture) }
                    try showing.show(picture)
                }
                let drawn = try pool.makeMutablePixelBuffer()
                let commands = try drawn.withUnsafeBuffer { buffer in
                    try withEffect(Showing(), by: &stage) { showing in
                        try showing.output { try $0.copy(into: buffer) }
                    }
                }
                let buffer = CVReadOnlyPixelBuffer(drawn)
                last = (picture, buffer)
                if let before = coming.take() { try await hand(before) }
                coming = (buffer, time, commands)
            }
            if let before = coming.take() { try await hand(before) }
            receiver.finish()
            await writer.finishWriting()
            guard writer.status == .completed else {
                throw Failure.writer(
                    writer.error.map(String.init(describing:)) ?? "status \(writer.status.rawValue)")
            }
            return frames.count
        }

        /// Writes chosen frames as PNG pictures in Display P3, named by frame: `frame-0120.png`.
        @discardableResult
        public func stills(
            _ scene: Blink.Scene, at frames: [Frame], to directory: URL, scale: Scale = .none,
            inputs: (Frame) -> Inputs = { _ in .none }, isolation: isolated (any Actor)? = #isolation
        ) async throws -> [URL] {
            try await stills(
                of: Composition(scene, measure: .coreText), at: frames, to: directory, scale: scale, inputs: inputs,
                isolation: isolation)
        }

        /// How many pixels a point of the scene is drawn as: a scale, and never so small that nothing's drawn.
        private static func pixels(_ scale: Scale) -> Double { max(0.01, scale.factor) }

        /// The same of a scene that's laid out already.
        @discardableResult
        func stills(
            of composition: Composition, at frames: [Frame], to directory: URL, scale: Scale = .none,
            inputs: (Frame) -> Inputs = { _ in .none }, isolation: isolated (any Actor)? = #isolation
        ) async throws -> [URL] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var stage = Stage(
                try LayerOutput(
                    scene: composition.scene, scale: Self.pixels(scale), depth: .sRGB8, device: device,
                    commands: commands))
            let videoFrames = VideoFrames()
            var urls: [URL] = []
            var pictures = composition.pictures()
            for frame in frames {
                let picture = pictures.picture(at: frame, inputs(frame))
                let stills = try await videoFrames.frames(of: picture)
                let image = try withEffect(Showing(), by: &stage) { showing in
                    showing.output { $0.take(stills, for: picture) }
                    try showing.show(picture)
                    return try showing.output { try $0.image() }
                }
                let name =
                    String(repeating: "0", count: max(0, 4 - String(frame.index).count)) + String(frame.index)
                let url = directory.appending(path: "frame-\(name).png")
                try Self.writePNG(image, to: url)
                urls.append(url)
            }
            return urls
        }

        /// Chosen frames of a scene in a grid, to see a stretch of motion at a glance.
        public func sheet(
            _ scene: Blink.Scene, frames: [Frame], columns: Int, width: Int = 2400, to url: URL,
            isolation: isolated (any Actor)? = #isolation
        ) async throws {
            try await grid(frames.map { (scene, $0) }, columns: columns, width: width, to: url)
        }

        /// The same frame of several variants of a scene side by side, each differing in one choice, to pick between them.
        public func wedge(
            _ variants: [Blink.Scene], at frame: Frame, columns: Int, width: Int = 2400, to url: URL,
            isolation: isolated (any Actor)? = #isolation
        ) async throws {
            try await grid(variants.map { ($0, frame) }, columns: columns, width: width, to: url)
        }

        private func grid(
            _ cells: [(Blink.Scene, Frame)], columns: Int, width: Int, to url: URL,
            isolation: isolated (any Actor)? = #isolation
        ) async throws {
            let videoFrames = VideoFrames()
            guard let first = cells.first else { return }
            let grid = Grid(cells: cells.count, columns: columns, width: width, aspect: first.0.size)
            guard
                let context = CGContext(
                    data: nil, width: Int(grid.size.width), height: Int(grid.size.height), bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.displayP3)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw Failure.image }
            for (index, (scene, frame)) in cells.enumerated() {
                var stage = Stage(
                    try LayerOutput(scene: scene, scale: 1, depth: .sRGB8, device: device, commands: commands))
                let picture = Composition(scene, measure: .coreText).picture(at: frame)
                let stills = try await videoFrames.frames(of: picture)
                let image = try withEffect(Showing(), by: &stage) { showing in
                    showing.output { $0.take(stills, for: picture) }
                    try showing.show(picture)
                    return try showing.output { try $0.image() }
                }
                context.draw(image, in: grid.rect(of: index))
            }
            guard let image = context.makeImage() else { throw Failure.image }
            try Self.writePNG(image, to: url)
        }

        private static func writePNG(_ image: CGImage, to url: URL) throws {
            guard
                let destination = CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else {
                throw Failure.image
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw Failure.image }
        }
    }
#endif
