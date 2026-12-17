#if canImport(SwiftUI)
    internal import AVFoundation
    internal import BlinkAVFoundation
    internal import BlinkLayout
    internal import os

    /// A scene's sounds played along with a view, as its mix: started from a moment, paused, started again.
    final class SoundPlayer {
        private let player: AVPlayer

        private init(_ mix: SoundMix) {
            let item = AVPlayerItem(asset: mix.composition)
            item.audioMix = mix.audioMix
            item.audioTimePitchAlgorithm = SoundMix.pitch
            player = AVPlayer(playerItem: item)
        }

        /// The player for a composition's sounds; none when it has none, or its mix can't be made, which is logged.
        static func of(_ composition: Composition) async -> SoundPlayer? {
            do {
                return try await SoundMix.of(composition.sounds, in: composition.scene).map(SoundPlayer.init)
            } catch {
                Logger(subsystem: "Blink", category: "sound").error("the scene's sound couldn't be mixed: \(error)")
                return nil
            }
        }

        /// Plays from a moment of the scene.
        func play(from moment: Moment) {
            player.seek(
                to: CMTime(seconds: moment.seconds, preferredTimescale: 600), toleranceBefore: .zero,
                toleranceAfter: .zero)
            player.play()
        }

        func pause() { player.pause() }
    }
#endif
