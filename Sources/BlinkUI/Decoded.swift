#if canImport(SwiftUI)
    internal import BlinkAVFoundation
    internal import BlinkCoreText
    internal import BlinkLayout
    internal import CoreGraphics
    internal import Observation
    internal import os

    /// The pictures a view draws, decoded: its images, and the frames of its videos. For each video, the newest frame decoded, while the next one it's asked
    /// for is decoded. One decode at a time for each video, so a view playing faster than frames decode shows the newest
    /// it has rather than falling behind. Frames given ready, for a still, are shown as given. It's its
    /// view's own, and goes with it; what its picture no longer shows goes before.
    @Observable final class Decoded {
        private(set) var shown: [Identity: CGImage]
        @ObservationIgnored private let decoder = VideoFrames()
        /// The moment each video was last asked for, and whether one of its frames is being decoded.
        @ObservationIgnored private var wanted: [Identity: Moment] = [:]
        @ObservationIgnored private var decoding: Set<Identity> = []
        @ObservationIgnored private let log = Logger(subsystem: "Blink", category: "video")

        init(ready: [Identity: CGImage] = [:]) { shown = ready }

        @ObservationIgnored private var images: [ImageAsset: CGImage] = [:]

        /// A picture file decoded, as long as some view holds it: two that draw the same one share it.
        private struct Drawn { weak var picture: CGImage? }
        private static var drawn: [ImageAsset: Drawn] = [:]

        /// The picture an item is painted with: an image's, or the frame its video shows; none while there's none.
        func picture(of item: BlinkLayout.Picture.Item) -> CGImage? {
            if let video = item.video { return frame(for: video) }
            guard case .picture(let image) = item.paint, case .image(let asset) = image.content else { return nil }
            if let kept = images[asset] { return kept }
            let picture = Self.drawn[asset]?.picture ?? Pictures.decoded(asset)
            images[asset] = picture
            Self.drawn = Self.drawn.filter { $0.value.picture != nil }
            Self.drawn[asset] = picture.map(Drawn.init)
            return picture
        }

        /// Lets go of all but what a picture shows.
        func keep(only picture: BlinkLayout.Picture) {
            let videos = picture.videos
            let here = Set(videos.map(\.identity))
            if !shown.keys.allSatisfy(here.contains) { shown = shown.filter { here.contains($0.key) } }
            wanted = wanted.filter { here.contains($0.key) }
            decoder.keep(only: videos)
            let assets = picture.images
            images = images.filter { assets.contains($0.key) }
        }

        /// The frame to show for a video now: the newest decoded, asking for the one it wants.
        private func frame(for video: BlinkLayout.Picture.Video) -> CGImage? {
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
                    if let next = wanted[identity], next != moment { decode(identity, asset) }
                }
                do {
                    let frame = try await decoder.frame(of: asset, at: moment)
                    // Unless it has left meanwhile.
                    if wanted[identity] != nil { shown[identity] = frame }
                } catch {
                    log.error("\(asset.name) couldn't be decoded at \(moment.seconds) s: \(error)")
                }
            }
        }
    }
#endif
