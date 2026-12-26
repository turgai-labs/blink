/// Where a scene is as it plays: paused at a moment, or playing on from one since a time. It has no clock: whoever
/// shows the scene gives it the time, in seconds on whatever clock they keep, and reads which moment that is. So
/// every output plays a scene by the same rule: round to its start in a loop, or held on its last frame once.
public struct Playhead: Hashable, Sendable {
    /// What it does when the scene ends.
    public let playing: Playing
    /// How long the scene is in seconds, a frame at least.
    public let length: Double
    /// The moment of the scene's last frame, where it stays once it has played.
    public let end: Moment
    private var state: State

    private enum State: Hashable, Sendable {
        case paused(Moment)
        /// Playing on from a moment, which it was at this time.
        case playing(from: Moment, since: Double)
    }

    /// A scene's playhead, paused at its start.
    public init(_ scene: Scene, playing: Playing = .loop) {
        self.playing = playing
        length = max(scene.length.seconds, 1 / Double(scene.rate.perSecond))
        end = scene.rate.moment(of: scene.frames[scene.frames.count - 1])
        state = .paused(.start)
    }

    public var isPlaying: Bool { if case .playing = state { true } else { false } }

    /// The time its start was at, while it plays: on the clock it was played by.
    public var began: Double? {
        if case .playing(let from, let since) = state { since - from.seconds } else { nil }
    }

    /// How many seconds it has played at a time, this time round a loop; where it's paused, when it is.
    public func played(at time: Double) -> Double {
        switch state {
        case .paused(let moment): moment.seconds
        case .playing(let from, let since):
            switch playing {
            case .loop: (from.seconds + time - since).truncatingRemainder(dividingBy: length)
            case .once: max(0, from.seconds + time - since)
            }
        }
    }

    /// How many times it has played round at a time, while it plays in a loop.
    public func rounds(at time: Double) -> Int {
        guard playing == .loop, case .playing(let from, let since) = state else { return 0 }
        return Int((from.seconds + time - since) / length)
    }

    /// The moment showing at a time.
    public func moment(at time: Double) -> Moment { held(.seconds(played(at: time))) }

    /// The moment that shows after so many seconds of playing from the scene's start.
    public func moment(after played: Double) -> Moment {
        switch playing {
        case .loop: .seconds(played.truncatingRemainder(dividingBy: length))
        case .once: held(.seconds(played))
        }
    }

    /// A moment no later than it gets to: played once, the scene's last frame.
    public func held(_ moment: Moment) -> Moment {
        switch playing {
        case .loop: moment
        case .once: min(moment, end)
        }
    }

    /// Whether a moment is where a scene played once stays.
    public func isLast(_ moment: Moment) -> Bool { playing == .once && !(moment < end) }

    /// Where it plays from when it's played: where it's paused; from its start, played once and over.
    public var resumesFrom: Moment {
        switch state {
        case .paused(let moment): isLast(moment) ? .start : moment
        case .playing(let from, _): from
        }
    }

    /// Plays on from a moment, which it's at at this time.
    public mutating func play(from moment: Moment, at time: Double) { state = .playing(from: moment, since: time) }

    /// Plays on from where it resumes.
    public mutating func play(at time: Double) { play(from: resumesFrom, at: time) }

    /// Pauses where it is at a time.
    public mutating func pause(at time: Double) { state = .paused(moment(at: time)) }

    /// Pauses on a moment.
    public mutating func pause(on moment: Moment) { state = .paused(moment) }
}
