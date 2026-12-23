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
    /// The scene's sound; none when it has none.
    private var sound: SoundOutput?
    /// Where it's paused, or the moment that showed at a time on a clock, from which it plays on.
    private var paused: Moment? = .start
    private var anchor: (moment: Moment, time: Double, clock: Clock) = (.start, 0, .page)
    private var frame: JSTypedClosure<(Double) -> Void>?
    /// The page's number for the call it's been asked to make before it next draws: only while it plays.
    private var request: Double?
    /// The moment last drawn while playing.
    private var last = Moment.start

    /// A player for a composition, on the page's canvas of this id, paused at its start.
    public init(_ composition: Composition, playing: Playing = .loop, canvas: String) throws(JSException) {
        (self.composition, self.playing, renderer) = (composition, playing, try CanvasRenderer(canvas: canvas))
    }

    /// A player for a composition on a canvas, paused at its start.
    init(_ composition: Composition, playing: Playing = .loop, on canvas: CanvasElement) throws(JSException) {
        (self.composition, self.playing, renderer) = (composition, playing, try CanvasRenderer(canvas))
    }

    /// Stops for good: its sound ends, and it draws no more.
    func close() throws(JSException) {
        try pause()
        frame?.release()
        frame = nil
    }

    /// Loads the scene's files and decodes its sound: the page waits for it, then the scene's start is drawn.
    public func load() async throws(JSException) {
        try await renderer.load(composition)
        let sounds = composition.sounds
        if !sounds.isEmpty {
            let output = try SoundOutput(scene: composition.scene)
            try await output.load(sounds, videos: { [renderer] in renderer.fileBytes(of: $0) })
            sound = output
        }
        try draw()
        let frame = JSTypedClosure<(Double) -> Void> { [self] _ in
            do {
                try tick()
            } catch {
                // What went wrong in the page is the page's to show: the next frame is still asked for.
            }
        }
        self.frame = frame
        try ask()
    }

    /// Asks the page for the next frame, while it plays.
    private func ask() throws(JSException) {
        guard paused == nil, request == nil, let frame else { return }
        request = try requestAnimationFrame(frame)
    }

    public var isPlaying: Bool { paused == nil }
    /// Whether the picture last drawn was the scene's own, with every video's frame for its moment.
    public var isReady: Bool { renderer.isReady }

    /// The moment showing.
    public var moment: Moment {
        get throws(JSException) {
            if let paused { return paused }
            let length = max(composition.scene.length.seconds, 1 / Double(composition.scene.rate.perSecond))
            let played = anchor.moment.seconds + (try now(anchor.clock) - anchor.time)
            return switch playing {
            case .loop: .seconds(played.truncatingRemainder(dividingBy: length))
            case .once: min(.seconds(played), end)
            }
        }
    }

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
        if let request { try cancelAnimationFrame(request) }
        request = nil
        try sound?.stop()
    }

    /// Shows a moment, and plays on from it if it's playing.
    public func seek(to moment: Moment) throws(JSException) {
        if paused != nil { paused = moment } else { try start(from: moment) }
        try draw()
    }

    /// Asks the page to let the scene's sound play: call it from within something the viewer did, a click or a
    /// key. The sound joins the picture where it is.
    public func allowSound() throws(JSException) { try sound?.resume() }

    /// Plays on from a moment, on the sound clock when the page lets sound play.
    private func start(from moment: Moment) throws(JSException) {
        last = moment
        if let sound, try sound.isRunning {
            // A little ahead, so what's started isn't already late.
            let time = try sound.now + 0.03
            anchor = (moment, time, .sound)
            try sound.play(from: moment, at: time)
        } else {
            anchor = (moment, try now(.page), .page)
        }
    }

    private func now(_ clock: Clock) throws(JSException) -> Double {
        switch clock {
        case .page: return try pagePerformance.now() / 1000
        case .sound: return try sound?.now ?? 0
        }
    }

    /// Before each time the page draws: the moment showing is drawn while it plays, and sound started when the
    /// page has just let it play, or the scene has gone round to its start.
    private func tick() throws(JSException) {
        request = nil
        try ask()
        var showing = try moment
        // A moment before the last one drawn: the scene went round to its start, and its sound starts again.
        if showing < last {
            try start(from: .start)
            showing = try moment
        } else if anchor.clock == .page, let sound, try sound.isRunning {
            try start(from: showing)
            showing = try moment
        }
        last = showing
        try renderer.draw(composition.picture(at: showing))
        if playing == .once, !(last < end) { try pause() }
    }

    private func draw() throws(JSException) { try renderer.draw(composition.picture(at: try moment)) }

    /// What the scene's sound would start, from a moment that's time zero: to check it by.
    public func soundSchedule(from moment: Moment) -> [[Double]] {
        (sound?.schedule(from: moment) ?? []).flatMap { $0 }.map { [$0.when, $0.offset, $0.duration, $0.rate] }
    }
}
