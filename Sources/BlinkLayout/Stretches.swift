extension Composition.Sound {
    /// A stretch of the scene, in seconds, and the stretch of the clip whose sound plays in it, at one rate.
    public struct Stretch: Hashable {
        public let scene: ClosedRange<Double>
        public let clip: ClosedRange<Double>

        /// How many seconds of the clip a second of the scene plays.
        public var rate: Double { (clip.upperBound - clip.lowerBound) / (scene.upperBound - scene.lowerBound) }

        /// Whether another stretch carries straight on from this one: where it ends, at the same rate.
        func continues(into next: Stretch) -> Bool {
            // The clip's seconds are read from exact moments an instant apart: the same to a millionth.
            next.scene.lowerBound == scene.upperBound && abs(next.clip.lowerBound - clip.upperBound) < 0.000_001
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
    private func playing(in scene: Blink.Scene, _ inputs: Inputs) -> [(moment: Moment, volume: Volume)?] {
        (0...scene.frames.count).map { playing(at: Self.moment(ofFrame: $0, in: scene), inputs) }
    }

    private static func moment(ofFrame index: Int, in scene: Blink.Scene) -> Moment {
        Moment(sinceStart: .seconds(index) / scene.rate.perSecond)
    }

    /// Where the sound is heard: the stretches of a scene where its clip moves forward at one rate, through one
    /// frame after another. Where the clip is held or goes backwards, there's none, and it's silent. A stretch is
    /// read from a moment to the instant before another, so the last of a file before it ends, or starts again, is
    /// heard whole. Where a sound starts, ends or starts again inside a frame, that instant is found, and it's heard
    /// up to it and from it.
    public func stretches(in scene: Blink.Scene, _ inputs: Inputs = .none) -> [Stretch] {
        let instant = Duration(attoseconds: 1)
        /// The clip going forward from one moment of the scene to the instant before another; none when it doesn't.
        func forward(from: Moment, to: Moment) -> ClosedRange<Double>? {
            guard from < to, let here = playing(at: from, inputs),
                let last = playing(at: to.advanced(by: .zero - instant), inputs), last.moment > here.moment
            else { return nil }
            return here.moment.seconds...last.moment.seconds
        }
        /// Where, between two moments, something stops being so, to the nanosecond: the last moment found where it
        /// is, and the first where it isn't. It is at `from`, and isn't at `to`.
        func turn(from: Moment, to: Moment, _ holds: (Moment) -> Bool) -> (last: Moment, first: Moment) {
            var (lo, hi) = (from, to)
            while hi.since(lo) > .nanoseconds(1) {
                let middle = lo.advanced(by: hi.since(lo) / 2)
                if holds(middle) { lo = middle } else { hi = middle }
            }
            return (lo, hi)
        }
        var stretches: [Stretch] = []
        func add(_ clip: ClosedRange<Double>?, scene: ClosedRange<Double>) {
            guard let clip else { return }
            let step = Stretch(scene: scene, clip: clip)
            if let last = stretches.last, last.continues(into: step) {
                stretches[stretches.count - 1] = last.joined(to: step)
            } else {
                stretches.append(step)
            }
        }
        let perSecond = Double(scene.rate.perSecond)
        for index in 0..<scene.frames.count {
            let (from, to) = (Self.moment(ofFrame: index, in: scene), Self.moment(ofFrame: index + 1, in: scene))
            let (starts, ends) = (Double(index) / perSecond, Double(index + 1) / perSecond)
            if let clip = forward(from: from, to: to) {
                add(clip, scene: starts...ends)
            } else if let here = playing(at: from, inputs) {
                // It stops going forward inside the frame, where it ends or starts again: heard up to there, and
                // from there if it goes on.
                let stop = turn(from: from, to: to) { moment in
                    playing(at: moment, inputs).map { $0.moment >= here.moment } ?? false
                }
                // Read to the instant after the last moment it still goes forward at.
                let until = stop.last.advanced(by: instant)
                if until.seconds > starts { add(forward(from: from, to: until), scene: starts...until.seconds) }
                if stop.first.seconds < ends {
                    add(forward(from: stop.first, to: to), scene: stop.first.seconds...ends)
                }
            } else if playing(at: to.advanced(by: .zero - instant), inputs) != nil {
                // It starts inside the frame.
                let start = turn(from: from, to: to) { playing(at: $0, inputs) == nil }
                if start.first.seconds < ends {
                    add(forward(from: start.first, to: to), scene: start.first.seconds...ends)
                }
            }
        }
        return stretches
    }

    /// How loud it is at each of a scene's frames, and at its end: silent while it isn't in the scene.
    public func volumes(in scene: Blink.Scene, _ inputs: Inputs = .none) -> [Volume] {
        playing(in: scene, inputs).map { $0?.volume ?? .silent }
    }
}
