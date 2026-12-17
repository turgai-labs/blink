#if canImport(AVFoundation)
    public import Blink
    public import BlinkLayout
    public import AVFoundation

    /// A scene's sounds mixed, as AVFoundation plays and exports them: a composition with a track for each sound, and
    /// how loud each is when. Where a clip plays forward at a steady rate, its sound is put in for that stretch of the
    /// scene, scaled to fit, played with its pitch kept; where it's frozen or goes backwards, it's silent. Each sound's
    /// volume follows its track, frame by frame.
    public struct SoundMix {
        public let composition: AVMutableComposition
        public let audioMix: AVAudioMix
        /// How a clip played faster or slower keeps its pitch.
        public static var pitch: AVAudioTimePitchAlgorithm { .spectral }

        /// The mix of a scene's sounds, followed at each of its frames; none when it has no sound.
        public static func of(_ sounds: [Composition.Sound], in scene: Blink.Scene) async throws -> SoundMix? {
            guard !sounds.isEmpty else { return nil }
            let composition = AVMutableComposition()
            var parameters: [AVMutableAudioMixInputParameters] = []
            let perSecond = Double(scene.rate.perSecond)
            let count = scene.frames.count
            func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
            for sound in sounds {
                // The clip's asset kept while its track is used: a track only holds its asset weakly.
                let clip = AVURLAsset(url: try Clips.url(of: sound.asset))
                guard let source = try await clip.loadTracks(withMediaType: .audio).first,
                    let track = composition.addMutableTrack(
                        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                let playing = (0...count).map { index in
                    sound.playing(at: Moment(seconds: Double(index) / perSecond) ?? .start)
                }
                // Stretches where the clip moves forward at one rate, from one frame to the next.
                var stretches: [Stretch] = []
                for index in 0..<count {
                    guard let here = playing[index], let next = playing[index + 1], next.moment > here.moment else {
                        continue
                    }
                    let step = Stretch(
                        scene: (Double(index) / perSecond)...(Double(index + 1) / perSecond),
                        clip: here.moment.seconds...next.moment.seconds)
                    if let last = stretches.last, last.continues(into: step) {
                        stretches[stretches.count - 1] = last.joined(to: step)
                    } else {
                        stretches.append(step)
                    }
                }
                var end = 0.0
                // The sound the track has: often a little less than its movie, by its encoder's delay.
                let has = try await source.load(.timeRange)
                let (first, last) = (has.start.seconds, has.end.seconds)
                for whole in stretches {
                    guard let stretch = whole.within(first...last) else { continue }
                    if stretch.scene.lowerBound > end {
                        track.insertEmptyTimeRange(CMTimeRange(start: time(end), end: time(stretch.scene.lowerBound)))
                    }
                    let at = time(stretch.scene.lowerBound)
                    let clipLength = time(stretch.clip.upperBound - stretch.clip.lowerBound)
                    try track.insertTimeRange(
                        CMTimeRange(start: time(stretch.clip.lowerBound), duration: clipLength), of: source, at: at)
                    track.scaleTimeRange(
                        CMTimeRange(start: at, duration: clipLength),
                        toDuration: time(stretch.scene.upperBound - stretch.scene.lowerBound))
                    end = stretch.scene.upperBound
                }
                // Its volume, ramped from each frame to the next where it changes.
                let input = AVMutableAudioMixInputParameters(track: track)
                let volumes = playing.map { Float($0?.volume.value ?? 0) }
                input.setVolume(volumes[0], at: .zero)
                for index in 0..<count where volumes[index] != volumes[index + 1] {
                    input.setVolumeRamp(
                        fromStartVolume: volumes[index], toEndVolume: volumes[index + 1],
                        timeRange: CMTimeRange(
                            start: time(Double(index) / perSecond), end: time(Double(index + 1) / perSecond)))
                }
                parameters.append(input)
            }
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = parameters
            return SoundMix(composition: composition, audioMix: audioMix)
        }

        /// A stretch of the scene, in seconds, and the stretch of the clip that plays in it.
        private struct Stretch {
            let scene: ClosedRange<Double>
            let clip: ClosedRange<Double>

            /// How many seconds of the clip a second of the scene plays.
            var rate: Double { (clip.upperBound - clip.lowerBound) / (scene.upperBound - scene.lowerBound) }

            /// Whether another stretch carries straight on from this one: where it ends, at the same rate.
            func continues(into next: Stretch) -> Bool {
                next.scene.lowerBound == scene.upperBound && next.clip.lowerBound == clip.upperBound
                    && abs(next.rate - rate) < 0.000_1
            }

            func joined(to next: Stretch) -> Stretch {
                Stretch(scene: scene.lowerBound...next.scene.upperBound, clip: clip.lowerBound...next.clip.upperBound)
            }

            /// The part of it whose clip lies within a range of the clip, the scene shortened to match; none when none
            /// does.
            func within(_ range: ClosedRange<Double>) -> Stretch? {
                let (from, to) = (max(clip.lowerBound, range.lowerBound), min(clip.upperBound, range.upperBound))
                guard to > from, rate > 0 else { return nil }
                let start = scene.lowerBound + (from - clip.lowerBound) / rate
                return Stretch(scene: start...(start + (to - from) / rate), clip: from...to)
            }
        }
    }
#endif
