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
        /// The shortest stretch or silence a track is given: a tenth of a millisecond, a few samples.
        private static var shortest: CMTime { CMTime(value: 100, timescale: 1_000_000) }

        public static func of(_ sounds: [Composition.Sound], in scene: Blink.Scene) async throws -> SoundMix? {
            guard !sounds.isEmpty else { return nil }
            let composition = AVMutableComposition()
            var parameters: [AVMutableAudioMixInputParameters] = []
            let perSecond = Double(scene.rate.perSecond)
            let count = scene.frames.count
            // To the microsecond: a stretch can start or end anywhere in a frame.
            func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 1_000_000) }
            for sound in sounds {
                // The clip's asset kept while its track is used: a track only holds its asset weakly.
                let file =
                    switch sound.file {
                    case .video(let asset): try Clips.url(of: asset)
                    case .audio(let asset): try Clips.url(of: asset)
                    }
                let clip = AVURLAsset(url: file)
                guard let source = try await clip.loadTracks(withMediaType: .audio).first,
                    let track = composition.addMutableTrack(
                        withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                else { continue }
                let stretches = sound.stretches(in: scene)
                // Where the track has been filled to. Each stretch goes in at that, or after a silence when it starts
                // later: never before it, and never a silence too short to be one, which a track refuses.
                var filled = CMTime.zero
                // The sound the track has: often a little less than its movie, by its encoder's delay.
                let has = try await source.load(.timeRange)
                let (first, last) = (has.start.seconds, has.end.seconds)
                for whole in stretches {
                    guard let stretch = whole.within(first...last) else { continue }
                    let starts = time(stretch.scene.lowerBound)
                    let at = starts - filled > Self.shortest ? starts : filled
                    let (clipLength, sceneLength) = (
                        time(stretch.clip.upperBound - stretch.clip.lowerBound), time(stretch.scene.upperBound) - at
                    )
                    guard clipLength > Self.shortest, sceneLength > Self.shortest else { continue }
                    if at > filled { track.insertEmptyTimeRange(CMTimeRange(start: filled, end: at)) }
                    try track.insertTimeRange(
                        CMTimeRange(start: time(stretch.clip.lowerBound), duration: clipLength), of: source, at: at)
                    track.scaleTimeRange(CMTimeRange(start: at, duration: clipLength), toDuration: sceneLength)
                    filled = at + sceneLength
                }
                // Its volume, ramped from each frame to the next where it changes.
                let input = AVMutableAudioMixInputParameters(track: track)
                let volumes = sound.volumes(in: scene).map { Float($0.value) }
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
    }
#endif
