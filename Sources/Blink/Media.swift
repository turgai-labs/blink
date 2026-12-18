/// An element that plays a file with sound, a `Video` or an `Audio`: what the web's `HTMLMediaElement` is to its
/// `<video>` and `<audio>`. Only media has a volume, and can be muted. Its time is changed as any element's is, and
/// stays media when it is, so a volume can be given before, on the clip's own time, or after, on the time of what
/// holds it; given both, it's as loud as the two together.
public protocol Media: Element {}

/// Media given a volume or a time of its own.
public struct MediaElements: Media {
    let nodes: [Node]

    public var body: Elements { Elements(nodes) }
    public var _nodes: [Node] { nodes }
}

extension Media {
    /// How loud it is, over the time it has where this is given: from silent, 0, to as recorded, 1.
    public func volume(_ volume: Animated<Volume>) -> some Media {
        MediaElements(nodes: _nodes.map { $0.sounding { $0.volumes.append(volume) } })
    }
    public func volume(_ volume: some AnimatedConvertible<Volume>) -> some Media { self.volume(volume.animated) }
    /// Its sound isn't played.
    public func muted() -> some Media { MediaElements(nodes: _nodes.map { $0.sounding { $0.isMuted = true } }) }

    /// It this many times as fast, its picture and its sound together. 2 is twice as fast, 0.5 half.
    public func playbackRate(_ rate: Double) -> some Media { timed(.rate(rate.isFinite ? max(0, rate) : 1)) }
    /// Which moment of it shows and sounds, over the time of what holds it: a track holds it, eases it or runs it
    /// back.
    public func currentTime(_ time: Animated<Moment>) -> some Media { timed(.course(time)) }
    public func currentTime(_ time: some AnimatedConvertible<Moment>) -> some Media { currentTime(time.animated) }
    /// It starting again from its first moment every so long.
    public func loop(every length: Length) -> some Media { timed(.rate(1), loop: length) }

    private func timed(_ pace: Run.Pace, loop: Length? = nil) -> MediaElements {
        let window = Run.Window(start: .start, end: .withHolder, pace: pace, loop: loop)
        return MediaElements(nodes: _nodes.map { $0.timed(window) })
    }
}
