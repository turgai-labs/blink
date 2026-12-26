public import Blink
public import BlinkLayout
public import JavaScriptKit

/// A scene playing on a page's canvas, as `ScenePlayer` plays one in SwiftUI: looping or paused, at any moment, with
/// its sound. One clock says which moment shows: the page's sound clock while sound plays, so picture and sound
/// can't drift, and the page's own clock before the page may make sound or when the scene has none. A scene whose
/// videos are muted or have no sound plays at once; one with sound plays silent until the viewer does something
/// in the page, as pages may make no sound before that.
public final class CanvasPlayer {
    private enum Clock { case page, sound }

    public let composition: Composition
    /// What it does when the scene ends: played once, it pauses on the scene's last frame.
    public let playing: Playing
    private let renderer: CanvasRenderer
    private let hasVideos: Bool
    /// The scene's sound: silent until it's loaded, and for a scene with none.
    private var sound: PageSound
    /// Where it's paused, or the moment that showed at a time on a clock, from which it plays on.
    private var paused: Moment? = .start
    private var anchor: (moment: Moment, time: Double, clock: Clock) = (.start, 0, .page)
    /// The page's frames, asked for only while it plays.
    private var frames = PageFrames()
    /// The moment last drawn while playing.
    private var last = Moment.start

    /// A player for a composition, on the page's canvas of this id, paused at its start.
    public init(_ composition: Composition, playing: Playing = .loop, canvas: String) throws(JSException) {
        (self.composition, self.playing, renderer) = (composition, playing, try CanvasRenderer(canvas: canvas))
        sound = PageSound(silent: composition.scene)
        hasVideos = !composition.videos.isEmpty
    }

    /// A player for a composition on a canvas, paused at its start.
    init(_ composition: Composition, playing: Playing = .loop, on canvas: CanvasElement) throws(JSException) {
        (self.composition, self.playing, renderer) = (composition, playing, try CanvasRenderer(canvas))
        sound = PageSound(silent: composition.scene)
        hasVideos = !composition.videos.isEmpty
    }

    /// Stops for good: its sound ends, it draws no more, and it lets go of all it holds.
    public func close() throws(JSException) {
        try pause()
        frames = PageFrames()
        sound = PageSound(silent: composition.scene)
        renderer.close()
    }

    /// Loads the scene's files and decodes its sound: the page waits for it, then the scene's start is drawn.
    public func load() async throws(JSException) {
        var files = PageFiles()
        try await withEffect(Loading(), by: &files) { (loading) async throws(JSException) in
            try await renderer.load(composition, with: &loading)
            sound = try await PageSound(
                composition, videos: { [renderer] in renderer.fileBytes(of: $0) }, with: &loading)
        }
        try draw()
        withEffect(Framing(), by: &frames) { framing in
            framing.hear { [self] in
                do {
                    try tick()
                } catch {
                    // What went wrong in the page is the page's to show: the next frame is still asked for.
                }
            }
        }
        try ask()
    }

    /// Asks the page for the next frame, while it plays.
    private func ask() throws(JSException) {
        guard paused == nil else { return }
        try withEffect(Framing(), by: &frames) { (framing) throws(JSException) in try framing.ask() }
    }

    public var isPlaying: Bool { paused == nil }
    /// Whether the picture last drawn was the scene's own, with every video's frame for its moment.
    public var isReady: Bool { renderer.isReady }

    /// The moment showing.
    public var moment: Moment {
        get throws(JSException) {
            if let paused { return paused }
            return showing(after: anchor.moment.seconds + (try now(anchor.clock) - anchor.time))
        }
    }

    /// The moment of the scene that shows after so many seconds of playing.
    private func showing(after played: Double) -> Moment {
        let length = max(composition.scene.length.seconds, 1 / Double(composition.scene.rate.perSecond))
        return switch playing {
        case .loop: .seconds(played.truncatingRemainder(dividingBy: length))
        case .once: min(.seconds(played), end)
        }
    }

    /// How long before it shows a video starts decoding, in seconds.
    private static var lead: Double { 0.25 }

    /// The moment of the scene's last frame.
    private var end: Moment {
        composition.scene.rate.moment(of: composition.scene.frames[composition.scene.frames.count - 1])
    }

    /// Plays from where it's paused; a scene played once, and over, from its start.
    public func play() throws(JSException) {
        guard let from = paused else { return }
        paused = nil
        try start(from: playing == .once && !(from < end) ? .start : from)
        try ask()
    }

    public func pause() throws(JSException) {
        guard paused == nil else { return }
        paused = try moment
        try withEffect(Framing(), by: &frames) { (framing) throws(JSException) in try framing.cancel() }
        try withEffect(Sounding(), by: &sound) { (sounding) throws(JSException) in try sounding.stop() }
    }

    /// Shows a moment, and plays on from it if it's playing.
    public func seek(to moment: Moment) throws(JSException) {
        if paused != nil { paused = moment } else { try start(from: moment) }
        try draw()
    }

    /// Asks the page to let the scene's sound play: call it from within something the viewer did, a click or a
    /// key. The sound joins the picture where it is.
    public func allowSound() throws(JSException) {
        try withEffect(Sounding(), by: &sound) { (sounding) throws(JSException) in try sounding.allow() }
    }

    /// Plays on from a moment, on the sound clock when the page lets sound play.
    private func start(from moment: Moment) throws(JSException) {
        last = moment
        let page = try now(.page)
        anchor = try withEffect(Sounding(), by: &sound) { (sounding) throws(JSException) in
            guard try sounding.isRunning else { return (moment, page, .page) }
            // A little ahead, so what's started isn't already late.
            let time = try sounding.now + 0.03
            try sounding.play(from: moment, at: time)
            return (moment, time, .sound)
        }
    }

    private func now(_ clock: Clock) throws(JSException) -> Double {
        switch clock {
        case .page:
            return try withEffect(Framing(), by: &frames) { (framing) throws(JSException) in try framing.now }
        case .sound:
            return try withEffect(Sounding(), by: &sound) { (sounding) throws(JSException) in try sounding.now }
        }
    }

    /// Before each time the page draws: the moment showing is drawn while it plays, and sound started when the
    /// page has just let it play, or the scene has gone round to its start.
    private func tick() throws(JSException) {
        withEffect(Framing(), by: &frames) { $0.came() }
        try ask()
        var showing = try moment
        // A moment before the last one drawn: the scene went round to its start, and its sound starts again.
        if showing < last {
            try start(from: .start)
            showing = try moment
        } else if anchor.clock == .page, try soundRuns {
            try start(from: showing)
            showing = try moment
        }
        last = showing
        // Only a scene with videos has any to start before they show.
        let next = hasVideos ? composition.picture(at: self.showing(after: showing.seconds + Self.lead)) : nil
        try renderer.draw(composition.picture(at: showing), before: next)
        if playing == .once, !(last < end) { try pause() }
    }

    /// Whether the page lets the scene's sound play.
    private var soundRuns: Bool {
        get throws(JSException) {
            try withEffect(Sounding(), by: &sound) { (sounding) throws(JSException) in try sounding.isRunning }
        }
    }

    private func draw() throws(JSException) { try renderer.draw(composition.picture(at: try moment)) }

    /// What the scene's sound would start, from a moment that's time zero: to check it by.
    public func soundSchedule(from moment: Moment) -> [[Double]] {
        sound.parts(from: moment, at: 0).flatMap { $0.starts }.map { [$0.when, $0.offset, $0.duration, $0.rate] }
    }
}
