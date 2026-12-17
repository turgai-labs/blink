extension Composition.Sound {
    /// A stretch of the scene, in seconds, and the stretch of the clip whose sound plays in it, at one rate.
    public struct Stretch: Hashable {
        public let scene: ClosedRange<Double>
        public let clip: ClosedRange<Double>

        /// How many seconds of the clip a second of the scene plays.
        public var rate: Double { (clip.upperBound - clip.lowerBound) / (scene.upperBound - scene.lowerBound) }

        /// Whether another stretch carries straight on from this one: where it ends, at the same rate.
        func continues(into next: Stretch) -> Bool {
            next.scene.lowerBound == scene.upperBound && next.clip.lowerBound == clip.upperBound
                && abs(next.rate - rate) < 0.000_1
        }

        func joined(to next: Stretch) -> Stretch {
            Stretch(scene: scene.lowerBound...next.scene.upperBound, clip: clip.lowerBound...next.clip.upperBound)
        }

        /// The part of it whose clip lies within a range of the clip, the scene shortened to match; none when none
        /// does. A clip's sound is often a little shorter than its picture.
        public func within(_ range: ClosedRange<Double>) -> Stretch? {
            let (from, to) = (max(clip.lowerBound, range.lowerBound), min(clip.upperBound, range.upperBound))
            guard to > from, rate > 0 else { return nil }
            let start = scene.lowerBound + (from - clip.lowerBound) / rate
            return Stretch(scene: start...(start + (to - from) / rate), clip: from...to)
        }
    }

    /// What plays at each of a scene's frames, and at its end: one more than it has frames.
    private func playing(in scene: Blink.Scene, _ inputs: Inputs) -> [(moment: Blink.Video.Moment, volume: Volume)?] {
        let perSecond = Double(scene.rate.perSecond)
        return (0...scene.frames.count).map { playing(at: Moment(seconds: Double($0) / perSecond) ?? .start, inputs) }
    }

    /// Where the sound is heard: the stretches of a scene where its clip moves forward at one rate, from one frame
    /// to the next. Where the clip is held or goes backwards, there's none, and it's silent.
    public func stretches(in scene: Blink.Scene, _ inputs: Inputs = .none) -> [Stretch] {
        let perSecond = Double(scene.rate.perSecond)
        let playing = playing(in: scene, inputs)
        var stretches: [Stretch] = []
        for index in 0..<scene.frames.count {
            guard let here = playing[index], let next = playing[index + 1], next.moment > here.moment else { continue }
            let step = Stretch(
                scene: (Double(index) / perSecond)...(Double(index + 1) / perSecond),
                clip: here.moment.seconds...next.moment.seconds)
            if let last = stretches.last, last.continues(into: step) {
                stretches[stretches.count - 1] = last.joined(to: step)
            } else {
                stretches.append(step)
            }
        }
        return stretches
    }

    /// How loud it is at each of a scene's frames, and at its end: silent while it isn't in the scene.
    public func volumes(in scene: Blink.Scene, _ inputs: Inputs = .none) -> [Volume] {
        playing(in: scene, inputs).map { $0?.volume ?? .silent }
    }
}
