#if canImport(AVFoundation)
    public import Blink
    public import CoreGraphics
    internal import AVFoundation
    public import BlinkLayout
    internal import Foundation
    internal import OSLog
    internal import VideoToolbox

    /// Videos' frames, decoded where they're asked for: the frame showing at a moment of a clip, exactly, turned as
    /// the clip is meant to be seen. A clip asked for moment after moment, as one playing is, is read in order, each
    /// frame decoded once; a moment behind the last, or far ahead of it, is found by AVFoundation's image generator,
    /// which decodes from the frame before it that stands alone. It keeps each clip's last frame, so a frame held
    /// for a while is decoded once. Used in the isolation of whoever asks.
    public final class VideoFrames {
        /// What's known of a clip, and its reading in order from where it was last looked for.
        private final class Clip {
            let file: AVURLAsset
            /// How many units to a second its picture counts its time in, once it's asked.
            var timescale: Int?
            var last: (moment: Moment, image: CGImage)?
            var reading: Reading?

            init(_ file: AVURLAsset) { self.file = file }
        }
        private var clips: [VideoAsset: Clip] = [:]

        public init() {}

        /// The frames of the videos a picture shows, those inside masks too. Clips it shows nothing of are let go of.
        public func frames(of picture: Picture) async throws -> [Identity: CGImage] {
            var frames: [Identity: CGImage] = [:]
            let videos = picture.videos
            for video in videos { frames[video.identity] = try await frame(of: video.asset, at: video.moment) }
            keep(only: videos)
            return frames
        }

        /// Lets go of every clip but those of some videos.
        package func keep(only videos: [Picture.Video]) {
            let shown = Set(videos.map(\.asset))
            clips = clips.filter { shown.contains($0.key) }
        }

        /// The frame of a clip showing at a moment of it.
        public func frame(of asset: VideoAsset, at moment: Moment) async throws -> CGImage {
            let clip: Clip
            if let known = clips[asset] {
                clip = known
            } else {
                clip = Clip(AVURLAsset(url: try Clips.url(of: asset)))
                clips[asset] = clip
            }
            if let last = clip.last, last.moment == moment { return last.image }
            // The moment in the clip's own units, as its frames' times are: a frame's own moment is exactly its time.
            // A clip's end is the moment after its last frame: at or past it, the last frame shows.
            let perSecond = try await timescale(of: clip)
            let end = (Moment.start + asset.length).units(perSecond: perSecond)
            let units = max(0, min(moment.units(perSecond: perSecond), end - 1))
            let time = CMTime(value: CMTimeValue(units), timescale: CMTimeScale(perSecond))
            if let image = try clip.reading?.frame(at: time.seconds) {
                clip.last = (moment, image)
                return image
            }
            // A generator for this frame alone: AVFoundation decodes off this isolation, so nothing kept is handed over.
            let generator = AVAssetImageGenerator(asset: clip.file)
            generator.appliesPreferredTrackTransform = true
            (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (.zero, .zero)
            let image = try await generator.image(at: time).image
            // Going forward, the frames after this one are read in order from here.
            let forward = clip.last.map { moment > $0.moment } ?? true
            clip.last = (moment, image)
            clip.reading = forward ? await Reading.started(clip.file, at: time.seconds, named: asset.name) : nil
            return image
        }

        /// How many units to a second a clip's picture counts its time in.
        private func timescale(of clip: Clip) async throws -> Int {
            if let known = clip.timescale { return known }
            // A video always has a picture track: its asset is only made when it does.
            guard let track = try await clip.file.loadTracks(withMediaType: .video).first else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let found = max(1, Int(try await track.load(.naturalTimeScale)))
            clip.timescale = found
            return found
        }
    }

    /// A clip's frames read one after another from a moment of it, as a player reads them.
    private final class Reading {
        private let reader: AVAssetReader
        private let output: AVAssetReaderTrackOutput
        /// The frame showing where it's been read to, and the one after it, read but not yet reached.
        private var current: (time: Double, buffer: CVPixelBuffer)?
        private var next: (time: Double, buffer: CVPixelBuffer)?
        private var ended = false

        /// How far ahead of where it's read to a moment is still read up to, in seconds: further, it's a jump.
        private static var reach: Double { 2 }

        private init(reader: AVAssetReader, output: AVAssetReaderTrackOutput) {
            (self.reader, self.output) = (reader, output)
        }

        /// A reading of a clip from a little before a moment of it; none for a clip that's turned, which the
        /// generator turns, or one that can't be read this way, which is logged.
        static func started(_ clip: AVURLAsset, at seconds: Double, named name: String) async -> Reading? {
            do {
                guard let track = try await clip.loadTracks(withMediaType: .video).first,
                    try await track.load(.preferredTransform).isIdentity
                else { return nil }
                let reader = try AVAssetReader(asset: clip)
                let output = AVAssetReaderTrackOutput(
                    track: track,
                    outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
                output.alwaysCopiesSampleData = false
                // From a little before, so the frame already showing at the moment is among those read.
                reader.timeRange = CMTimeRange(
                    start: CMTime(seconds: max(0, seconds - 0.5), preferredTimescale: 6000), duration: .positiveInfinity
                )
                reader.add(output)
                guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
                return Reading(reader: reader, output: output)
            } catch {
                Logger(subsystem: "Blink", category: "video").error(
                    "\(name) isn't read in order, so each of its frames is found on its own: \(error)")
                return nil
            }
        }

        /// The frame showing at a moment, when it's at or a little ahead of where the reading is; none when it's
        /// behind, or too far ahead to be worth reading up to.
        func frame(at seconds: Double) throws -> CGImage? {
            if current == nil { current = try read() }
            guard let first = current, seconds >= first.time, seconds - first.time < Self.reach else { return nil }
            while true {
                if next == nil, !ended { next = try read() }
                guard let following = next, following.time <= seconds else { break }
                (current, next) = (following, nil)
            }
            guard let showing = current else { return nil }
            var image: CGImage?
            VTCreateCGImageFromCVPixelBuffer(showing.buffer, options: nil, imageOut: &image)
            return image
        }

        /// The next frame of the clip; none at its end.
        private func read() throws -> (time: Double, buffer: CVPixelBuffer)? {
            while let sample = output.copyNextSampleBuffer() {
                // A sample without a picture marks something else, an edit for one.
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                return (CMSampleBufferGetPresentationTimeStamp(sample).seconds, buffer)
            }
            ended = true
            if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadUnknown) }
            return nil
        }
    }
#endif
