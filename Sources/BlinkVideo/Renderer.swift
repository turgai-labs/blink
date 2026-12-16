#if canImport(AVFoundation)
    public import Blink
    public import Foundation
    internal import BlinkCoreText
    internal import BlinkLayout
    internal import AVFoundation
    internal import CoreVideo
    internal import ImageIO
    internal import Metal
    internal import UniformTypeIdentifiers

    extension Video {
        /// Makes videos and pictures of scenes: the imperative shell, where the GPU and files are. An actor on its own serial
        /// queue, so the Core Animation, Metal and encoder objects it owns stay on one thread.
        public actor Renderer {
            private let queue = DispatchSerialQueue(label: "blink.video")
            public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
            private let device: any MTLDevice
            private let commands: any MTLCommandQueue

            public init() throws {
                guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else {
                    throw Failure.noGPU
                }
                (self.device, self.commands) = (device, commands)
            }

            /// Renders a scene's frames into a video file, replacing one already there.
            /// - Returns: how many frames were written.
            @discardableResult
            public func render(
                _ scene: Blink.Scene, to url: URL, format: Format = .hevc, draft: Draft = .full,
                inputs: @Sendable (Frame) -> Inputs = { _ in .none }
            ) async throws -> Int {
                let stage = try Stage(
                    scene: scene, scale: draft.scale, depth: format.depth, device: device, commands: commands)
                let framesPerSecond = max(1, scene.rate.perSecond / draft.everyNthFrame)
                if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                    try FileManager.default.removeItem(at: url)
                }

                let writer = try AVAssetWriter(outputURL: url, fileType: Encoding.fileType(format.codec))
                let input = AVAssetWriterInput(
                    mediaType: .video,
                    outputSettings: Encoding.settings(
                        format, width: stage.width, height: stage.height, framesPerSecond: framesPerSecond))
                let receiver = writer.inputPixelBufferReceiver(
                    for: input,
                    pixelBufferAttributes: CVPixelBufferCreationAttributes(
                        pixelFormatType: CVPixelFormatType(rawValue: Encoding.pixelFormat(format.depth)),
                        size: CVImageSize(width: stage.width, height: stage.height),
                        compatibility: [.metalTexture, .ioSurfaceCoreAnimation]))
                try writer.start()
                writer.startSession(atSourceTime: .zero)
                guard let pool = receiver.pixelBufferPool else {
                    throw Failure.writer(writer.error.map(String.init(describing:)) ?? "no pixel buffers")
                }

                let composition = Composition(scene, measure: .coreText)
                let frames = stride(from: 0, to: scene.frames.count, by: draft.everyNthFrame).map { scene.frames[$0] }
                for (index, frame) in frames.enumerated() {
                    stage.draw(composition.picture(at: frame, inputs(frame)))
                    let buffer = try pool.makeMutablePixelBuffer()
                    try buffer.withUnsafeBuffer { try stage.copy(into: $0) }
                    try await receiver.append(
                        CVReadOnlyPixelBuffer(buffer),
                        with: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(framesPerSecond)))
                }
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
                _ scene: Blink.Scene, at frames: [Frame], to directory: URL,
                inputs: @Sendable (Frame) -> Inputs = { _ in .none }
            ) throws -> [URL] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let stage = try Stage(scene: scene, scale: 1, depth: .sRGB8, device: device, commands: commands)
                let composition = Composition(scene, measure: .coreText)
                return try frames.map { frame in
                    stage.draw(composition.picture(at: frame, inputs(frame)))
                    let name =
                        String(repeating: "0", count: max(0, 4 - String(frame.index).count)) + String(frame.index)
                    let url = directory.appending(path: "frame-\(name).png")
                    try Self.writePNG(try stage.image(), to: url)
                    return url
                }
            }

            /// Chosen frames of a scene in a grid, to see a stretch of motion at a glance.
            public func sheet(_ scene: Blink.Scene, frames: [Frame], columns: Int, width: Int = 2400, to url: URL)
                throws
            {
                try grid(frames.map { (scene, $0) }, columns: columns, width: width, to: url)
            }

            /// The same frame of several variants of a scene side by side, each differing in one choice, to pick between them.
            public func wedge(_ variants: [Blink.Scene], at frame: Frame, columns: Int, width: Int = 2400, to url: URL)
                throws
            {
                try grid(variants.map { ($0, frame) }, columns: columns, width: width, to: url)
            }

            private func grid(_ cells: [(Blink.Scene, Frame)], columns: Int, width: Int, to url: URL) throws {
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
                    let stage = try Stage(scene: scene, scale: 1, depth: .sRGB8, device: device, commands: commands)
                    stage.draw(Composition(scene, measure: .coreText).picture(at: frame))
                    context.draw(try stage.image(), in: grid.rect(of: index))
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
    }
#endif
