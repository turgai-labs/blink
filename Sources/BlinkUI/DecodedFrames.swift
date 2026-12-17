#if canImport(SwiftUI)
    internal import BlinkAVFoundation
    internal import BlinkLayout
    internal import CoreGraphics
    internal import Observation
    internal import os

    /// The frames a view shows of its videos: for each video, the newest frame decoded, while the next one it's asked
    /// for is decoded. One decode at a time for each video, so a view playing faster than frames decode shows the newest
    /// it has rather than falling behind. Frames given ready, for a still, are shown as given.
    @Observable final class DecodedFrames {
        private(set) var shown: [Identity: CGImage]
        @ObservationIgnored private let decoder = VideoFrames()
        /// The moment each video was last asked for, and whether one of its frames is being decoded.
        @ObservationIgnored private var wanted: [Identity: Video.Moment] = [:]
        @ObservationIgnored private var decoding: Set<Identity> = []
        @ObservationIgnored private let log = Logger(subsystem: "Blink", category: "video")

        init(ready: [Identity: CGImage] = [:]) { shown = ready }

        /// The frame to show for a video now: the newest decoded, asking for the one it wants.
        func frame(for video: BlinkLayout.Picture.Video) -> CGImage? {
            if wanted[video.identity] != video.moment {
                wanted[video.identity] = video.moment
                decode(video.identity, video.asset)
            }
            return shown[video.identity]
        }

        private func decode(_ identity: Identity, _ asset: VideoAsset) {
            guard !decoding.contains(identity), let moment = wanted[identity] else { return }
            decoding.insert(identity)
            Task {
                defer {
                    decoding.remove(identity)
                    // Asked for another moment meanwhile: decode that one next.
                    if wanted[identity] != moment { decode(identity, asset) }
                }
                do {
                    shown[identity] = try await decoder.frame(of: asset, at: moment)
                } catch {
                    log.error("\(asset.name) couldn't be decoded at \(moment.seconds) s: \(error)")
                }
            }
        }
    }
#endif
