public import Blink
public import BlinkLayout
internal import JavaScriptEventLoop
public import JavaScriptKit

/// A scene playing on a page's canvas, as `ScenePlayer` plays one in SwiftUI: looping or paused, at any moment, with
/// its sound. It lives where a page's players do, on the page's own thread, so all it holds, the canvas it draws on,
/// its sound and where it is, is touched only there, one thing at a time. One clock says which moment shows: the page's sound clock while
/// sound plays, so picture and sound can't drift, and the page's own clock before the page may make sound or when the
/// scene has none. A scene whose videos are muted or have no sound plays at once; one with sound plays silent until
/// the viewer does something in the page, as pages may make no sound before that.
@PageActor public final class CanvasPlayer {
    private enum Clock { case page, sound }

    private let composition: Composition
    /// What it does when the scene ends: played once, it pauses on the scene's last frame.
    private let playing: Playing
    private let renderer: CanvasRenderer
    private let hasVideos: Bool
    /// The scene's sound: silent for a scene with none.
    private var sound: PageSound
    /// Where it's paused, or the moment that showed at a time on a clock, from which it plays on.
    private var paused: Moment? = .start
    private var anchor: (moment: Moment, time: Double, clock: Clock) = (.start, 0, .page)
    /// Whether it's drawing a picture before each of the page's frames, which it does only while it plays.
    private var isRunning = false
    private var isClosed = false
    /// The moment last drawn while playing.
    private var last = Moment.start

    /// Has the page run what waits, as loading a player does: called once, from plain code, before the first player
    /// is loaded. Calling it again does nothing.
    public nonisolated static func prepare() { JavaScriptEventLoop.installGlobalExecutor() }

    /// A player for a composition, on the page's canvas of this id, with the scene's files loaded and its sound
    /// decoded: the page waits for it. Its start is drawn, and it's paused there.
    public nonisolated static func loaded(
        _ composition: sending Composition, playing: Playing = .loop, canvas: String
    ) async throws(JSException) -> CanvasPlayer {
        try await loaded(composition, playing: playing, renderer: try CanvasRenderer(canvas: canvas))
    }

    /// A player for a composition on a canvas, loaded, and paused at its start.
    nonisolated static func loaded(
        _ composition: sending Composition, playing: Playing = .loop, on canvas: sending CanvasElement
    ) async throws(JSException) -> CanvasPlayer {
        try await loaded(composition, playing: playing, renderer: try CanvasRenderer(canvas))
    }

    /// Loading is done before there's a player, where nothing else can reach what's being loaded.
    private nonisolated static func loaded(
        _ composition: sending Composition, playing: Playing, renderer: sending CanvasRenderer
    ) async throws(JSException) -> CanvasPlayer {
        var files = PageFiles()
        var decoded: PageSound? = nil
        try await withEffect(Loading(), by: &files) { (loading) async throws(JSException) in
            try await renderer.load(composition, with: &loading)
            decoded = try await PageSound(composition, videos: { renderer.fileBytes(of: $0) }, with: &loading)
        }
        let sound: PageSound
        if let made = decoded.take() { sound = made } else { sound = PageSound(silent: composition.scene) }
        let player = await CanvasPlayer(
            Loaded(composition: composition, renderer: renderer, sound: sound), playing: playing)
        try await player.draw()
        return player
    }

    /// What a player is made of, loaded: handed to it whole, as its parts know of each other.
    private struct Loaded: ~Copyable {
        let composition: Composition
        let renderer: CanvasRenderer
        var sound: PageSound
    }

    private init(_ loaded: consuming sending Loaded, playing: Playing) {
        (composition, renderer, self.playing) = (loaded.composition, loaded.renderer, playing)
        hasVideos = !loaded.composition.videos.isEmpty
        sound = loaded.sound
    }

    /// Stops for good: its sound ends, it draws no more, and it lets go of all it holds.
    public func close() throws(JSException) {
        try pause()
        isClosed = true
        sound = PageSound(silent: composition.scene)
        renderer.close()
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
        guard let from = paused, !isClosed else { return }
        paused = nil
        try start(from: playing == .once && !(from < end) ? .start : from)
        guard !isRunning else { return }
        isRunning = true
        Task { await run() }
    }

    /// While it plays: a picture before each of the page's frames. Paused or closed, it ends with the next frame.
    private func run() async {
        defer { isRunning = false }
        while paused == nil, !isClosed {
            await PageExecutor.shared.frame()
            guard paused == nil, !isClosed else { return }
            do {
                try tick()
            } catch {
                // What went wrong in the page is the page's to show: it plays on from the next frame.
            }
        }
    }

    public func pause() throws(JSException) {
        guard paused == nil else { return }
        paused = try moment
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
        case .page: return try PageExecutor.shared.now
        case .sound:
            return try withEffect(Sounding(), by: &sound) { (sounding) throws(JSException) in try sounding.now }
        }
    }

    /// Before each time the page draws: the moment showing is drawn, and sound started when the page has just let
    /// it play, or the scene has gone round to its start.
    private func tick() throws(JSException) {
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
