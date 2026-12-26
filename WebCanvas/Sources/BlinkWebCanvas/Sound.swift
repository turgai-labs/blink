import Blink
import BlinkLayout
internal import JavaScriptEventLoop
import JavaScriptKit

/// Making a scene's sound in a page: done outside. Asked for through a token, in a scope around a page's sound.
struct Sounding: Outside {
    typealias Performer = PageSound
}

/// A scene's sounds in a page, as its mix is on Apple platforms: each sound's stretches started against the page's
/// sound clock, at their rates, as loud as its volume says frame by frame. A stretch played faster or slower is
/// higher or lower with it, where Apple's mix keeps its pitch. It owns the page's sound clock and what plays on it:
/// dropped, it stops, and gives the clock back. Nothing outside this file can reach either.
struct PageSound: ~Copyable {
    /// What's started: a clip's stretch from a time on the sound clock.
    struct Start: Hashable {
        let when: Double
        let offset: Double
        let duration: Double
        let rate: Double
    }

    /// How loud a sound is from a time on the sound clock: at once, or reached evenly from the time before.
    struct Volume: Hashable {
        let value: Double
        let time: Double
        let isReached: Bool
    }

    /// What one sound does from a moment on.
    struct Part: Hashable {
        let volumes: [Volume]
        let starts: [Start]
    }

    private let scene: Blink.Scene
    /// The page's sound clock; none for a scene with no sounds, as a page has only so many.
    private let context: AudioContext?
    /// Each sound with its clip's decoded sound and how long that is.
    private var sounds: [(sound: Composition.Sound, buffer: JSObject, length: Double)] = []
    private var playing: [(source: AudioBufferSource, gain: AudioGain)] = []

    /// A scene's sounds, each decoded from its file: a video's is the file its picture came from, already here; an
    /// audio's is its bytes, or fetched from its URL. One the page can't get or decode is logged and stays silent.
    init(
        _ composition: Composition, videos: (VideoAsset) -> [UInt8]?, with loading: inout Token<Loading>
    ) async throws(JSException) {
        scene = composition.scene
        let wanted = composition.sounds
        guard !wanted.isEmpty else {
            context = nil
            return
        }
        let context = try AudioContext()
        var decoded: [(sound: Composition.Sound, buffer: JSObject, length: Double)] = []
        for sound in wanted {
            let bytes: [UInt8]? =
                switch sound.file {
                case .video(let asset): videos(asset)
                case .audio(let asset): await Self.bytes(of: asset.source, with: &loading)
                }
            guard let bytes, let file = JSTypedArray<UInt8>(bytes).jsObject.buffer.object else {
                try pageConsole.error("Blink: the sound \(sound.file.name) couldn't be loaded")
                continue
            }
            do {
                guard let buffer = try await JSPromise(try context.decodeAudioData(file))?.value.object,
                    let length = buffer.duration.number
                else { continue }
                decoded.append((sound, buffer, length))
            } catch {
                try pageConsole.error("Blink: the sound \(sound.file.name) couldn't be decoded")
            }
        }
        (self.context, sounds) = (context, decoded)
    }

    /// No sound: what a player has before its scene's is loaded.
    init(silent scene: Blink.Scene) { (self.scene, context) = (scene, nil) }

    deinit {
        let (context, playing) = (context, playing)
        logged { () throws(JSException) in
            for (source, gain) in playing {
                try source.stop()
                try gain.disconnect()
            }
            _ = try context?.close()
        }
    }

    /// A file's bytes: what it was given, or what's at its URL; none when that can't be fetched.
    private static func bytes(of source: FileSource, with loading: inout Token<Loading>) async -> [UInt8]? {
        do {
            return try await loading.bytes(of: source)
        } catch {
            return nil
        }
    }

    // What's decided, as plain values: nothing here is done to the page.

    /// What each sound does from a moment of the scene on, which is a time on the sound clock: how loud it is from
    /// each frame to the next, and each stretch still to come, or under way.
    func parts(from moment: Moment, at time: Double) -> [Part] {
        let perSecond = Double(scene.rate.perSecond)
        return sounds.map { sound, _, length in
            // Its volume from each frame to the next, from the frame the moment is in.
            let levels = sound.volumes(in: scene).map { $0.value }
            let first = min(levels.count - 1, max(0, Int(moment.seconds * perSecond)))
            var volumes = [Volume(value: levels[first], time: time, isReached: false)]
            for index in first..<(levels.count - 1) where levels[index] != levels[index + 1] {
                let from = max(time, time + Double(index) / perSecond - moment.seconds)
                volumes.append(Volume(value: levels[index], time: from, isReached: false))
                volumes.append(
                    Volume(
                        value: levels[index + 1], time: time + Double(index + 1) / perSecond - moment.seconds,
                        isReached: true))
            }
            return Part(volumes: volumes, starts: starts(from: moment, at: time, of: sound, length: length))
        }
    }

    private func starts(from moment: Moment, at time: Double, of sound: Composition.Sound, length: Double) -> [Start] {
        sound.stretches(in: scene).compactMap { whole -> Start? in
            guard let stretch = whole.within(0...length), stretch.scene.upperBound > moment.seconds else { return nil }
            let from = max(stretch.scene.lowerBound, moment.seconds)
            let offset = stretch.clip.lowerBound + (from - stretch.scene.lowerBound) * stretch.rate
            return Start(
                when: time + from - moment.seconds, offset: offset, duration: stretch.clip.upperBound - offset,
                rate: stretch.rate)
        }
    }

    // What's done to the page: only from here, and only for a token.

    fileprivate var isRunning: Bool {
        get throws(JSException) { try context?.state == "running" }
    }

    fileprivate var now: Double {
        get throws(JSException) { try context?.currentTime ?? 0 }
    }

    fileprivate func allow() throws(JSException) { _ = try context?.resume() }

    fileprivate mutating func stop() throws(JSException) {
        for (source, gain) in playing {
            try source.stop()
            try gain.disconnect()
        }
        playing = []
    }

    fileprivate mutating func play(_ parts: [Part], at time: Double) throws(JSException) {
        try stop()
        guard let context else { return }
        for (part, sound) in zip(parts, sounds) {
            let gain = try context.createGain()
            try gain.connect(try context.destination)
            for volume in part.volumes {
                if volume.isReached {
                    try gain.gain.linearRampToValueAtTime(volume.value, volume.time)
                } else {
                    try gain.gain.setValueAtTime(volume.value, volume.time)
                }
            }
            for start in part.starts {
                let source = try context.createBufferSource()
                try source.setBuffer(sound.buffer)
                try source.playbackRate.setValueAtTime(start.rate, time)
                try source.connect(gain)
                try source.start(start.when, start.offset, start.duration)
                playing.append((source, gain))
            }
        }
    }
}

extension Token where Effect == Sounding {
    /// Whether the page may make sound yet, and its sound clock runs.
    var isRunning: Bool {
        get throws(JSException) { try performer.isRunning }
    }

    /// Seconds on the sound clock.
    var now: Double {
        get throws(JSException) { try performer.now }
    }

    /// Asks the page to let it make sound: allowed from within something the viewer did.
    func allow() throws(JSException) { try performer.allow() }

    /// Plays the scene's sounds from a moment of it, which is a time on the sound clock; whatever played stops.
    mutating func play(from moment: Moment, at time: Double) throws(JSException) {
        try performer.play(performer.parts(from: moment, at: time), at: time)
    }

    mutating func stop() throws(JSException) { try performer.stop() }
}

/// The page's sound: a clock of its own, and nodes joined from sources to what's heard. A page may make no sound
/// before its viewer has done something in it: until then a context is `suspended`, and its clock stands still.
@JSClass(from: .global) struct AudioContext {
    @JSFunction init() throws(JSException)
    /// Seconds on its clock, which sounds are started against.
    @JSGetter var currentTime: Double
    /// `running` once the page may make sound, `suspended` before.
    @JSGetter var state: String
    @JSGetter var destination: AudioDestination
    /// Asks to run, which the page allows from within something the viewer did; answers with a promise.
    @JSFunction func resume() throws(JSException) -> JSObject
    /// Ends it for good, with all it holds: a page has only so many.
    @JSFunction func close() throws(JSException) -> JSObject
    /// Decodes a file's whole sound, answering with a promise of its buffer.
    @JSFunction func decodeAudioData(_ file: JSObject) throws(JSException) -> JSObject
    @JSFunction func createBufferSource() throws(JSException) -> AudioBufferSource
    @JSFunction func createGain() throws(JSException) -> AudioGain
}

/// What's heard.
@JSClass struct AudioDestination {}

/// A stretch of a decoded sound, played once.
@JSClass struct AudioBufferSource {
    @JSSetter func setBuffer(_ buffer: JSObject) throws(JSException)
    /// How fast it plays: faster is higher, as a tape.
    @JSGetter var playbackRate: AudioValue
    @JSFunction func connect(_ gain: AudioGain) throws(JSException)
    /// Plays from a time on the context's clock, from so far into the buffer, for so long of it.
    @JSFunction func start(_ when: Double, _ offset: Double, _ duration: Double) throws(JSException)
    @JSFunction func stop() throws(JSException)
}

/// How loud what passes through it is.
@JSClass struct AudioGain {
    @JSGetter var gain: AudioValue
    @JSFunction func connect(_ destination: AudioDestination) throws(JSException)
    @JSFunction func disconnect() throws(JSException)
}

/// A value of a node that can be set to change at times on the context's clock.
@JSClass struct AudioValue {
    @JSFunction func setValueAtTime(_ value: Double, _ time: Double) throws(JSException)
    @JSFunction func linearRampToValueAtTime(_ value: Double, _ time: Double) throws(JSException)
}
