#if canImport(AVFoundation)
    public import Blink
    public import CoreGraphics
    internal import AVFoundation
    internal import Foundation

    /// Videos' frames, decoded where they're asked for: the frame showing at a moment of a clip, exactly, as
    /// AVFoundation's image generator gives it, turned as the clip is meant to be seen. It keeps each clip's last frame,
    /// so a frame held for a while is decoded once. Used in the isolation of whoever asks.
    public final class VideoFrames {
        private var assets: [VideoAsset: AVURLAsset] = [:]
        private var last: [VideoAsset: (moment: Video.Moment, image: CGImage)] = [:]

        public init() {}

        /// The frame of a clip showing at a moment of it.
        public func frame(of asset: VideoAsset, at moment: Video.Moment) async throws -> CGImage {
            if let last = last[asset], last.moment == moment { return last.image }
            let clip =
                try assets[asset]
                ?? {
                    let made = AVURLAsset(url: try Clips.url(of: asset))
                    assets[asset] = made
                    return made
                }()
            // A generator for this frame alone: AVFoundation decodes off this isolation, so nothing kept is handed over.
            let generator = AVAssetImageGenerator(asset: clip)
            generator.appliesPreferredTrackTransform = true
            (generator.requestedTimeToleranceBefore, generator.requestedTimeToleranceAfter) = (.zero, .zero)
            // A clip's end is the moment after its last frame: at or past it, the last frame shows.
            let seconds = min(moment.seconds, max(0, asset.length.seconds - 0.001))
            let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 6000)).image
            last[asset] = (moment, image)
            return image
        }
    }
#endif
