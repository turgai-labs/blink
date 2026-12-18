#if canImport(AVFoundation)
    import Blink
    import BlinkAVFoundation
    import CoreGraphics
    import Testing

    struct VideoFramesTests {
        static func bytes(_ image: CGImage) -> [UInt8] {
            var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(
                    data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return bytes
        }

        /// A clip asked for moment after moment is read in order; each frame it gives is the one found on its own,
        /// which is exact: on frames and between them, faster than the clip, held, and stepping back.
        @Test func framesReadInOrderAreTheFramesFoundOnTheirOwn() async throws {
            let clip = try #require(try VideoTests.clip())
            // Sixtieths added up, which leaves some a hair short of the frame they're meant for.
            let playing = stride(from: 0.0, to: 0.4, by: 1.0 / 60).map { $0 }
            let between = stride(from: 1.0, to: 1.3, by: 1.0 / 60).map { $0 + 0.4 / 60 }
            let faster = stride(from: 2.0, to: 2.6, by: 1.7 / 60).map { $0 }
            let held = [3.0, 3.0, 3.0]
            let back = [3.5, 3.45, 3.4, 3.35]
            let ending = [5.9, 5.95, 6.0, 6.5]
            let course = playing + between + faster + held + back + ending
            let inOrder = VideoFrames()
            var (different, read) = (0, 0)
            for seconds in course {
                let moment = Moment(sinceStart: .seconds(seconds))
                let together = try await inOrder.frame(of: clip, at: moment)
                // A reader of its own for each: nothing before it to read on from.
                let alone = try await VideoFrames().frame(of: clip, at: moment)
                read += 1
                if Self.bytes(together) != Self.bytes(alone) { different += 1 }
            }
            #expect(read == course.count && different == 0)
        }

        /// Each frame of a 29.97 clip at its own moment, read in order and found on its own, is that frame: what
        /// shows half a frame later, and not what shows half a frame before.
        @Test func aNTSCClipsFramesShowAtTheirOwnMoments() async throws {
            let clip = try NTSCClipTests.clip()
            let half = Duration.seconds(1001) / 60000
            let inOrder = VideoFrames()
            for frame in 1..<29 {
                let moment = NTSCClipTests.moment(ofFrame: frame)
                let exact = try await inOrder.frame(of: clip, at: moment)
                let alone = try await VideoFrames().frame(of: clip, at: moment)
                let within = try await VideoFrames().frame(of: clip, at: moment.advanced(by: half))
                let before = try await VideoFrames().frame(of: clip, at: moment.advanced(by: .zero - half))
                #expect(Self.bytes(exact) == Self.bytes(within), "frame \(frame) read in order")
                #expect(Self.bytes(alone) == Self.bytes(within), "frame \(frame) found on its own")
                #expect(Self.bytes(alone) != Self.bytes(before), "frame \(frame) isn't the one before")
            }
        }
    }
#endif
