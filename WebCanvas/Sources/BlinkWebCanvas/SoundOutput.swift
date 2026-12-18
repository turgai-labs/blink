import Blink
import BlinkLayout
internal import JavaScriptEventLoop
import JavaScriptKit

/// A scene's sounds played in a page, as its mix is on Apple platforms: each sound's stretches started against the
/// page's sound clock, at their rates, as loud as its volume says frame by frame. A stretch played faster or slower
/// is higher or lower with it, where Apple's mix keeps its pitch.
final class SoundOutput {
    /// What's started: a clip's stretch from a time on the sound clock.
    struct Start: Hashable {
        let when: Double
        let offset: Double
        let duration: Double
        let rate: Double
    }

    private let context: AudioContext
    private let scene: Blink.Scene
    /// Each sound with its clip's decoded sound and how long that is.
    private var sounds: [(sound: Composition.Sound, buffer: JSObject, length: Double)] = []
    private var playing: [(source: AudioBufferSource, gain: AudioGain)] = []

    init(scene: Blink.Scene) throws(JSException) {
        (context, self.scene) = (try AudioContext(), scene)
    }

    /// Decodes each sound from its file: a video's is the file its picture came from, already here; an audio's is
    /// its bytes, or fetched from its URL. One the page can't get or decode is logged and stays silent.
    func load(_ sounds: [Composition.Sound], videos: (VideoAsset) -> [UInt8]?) async throws(JSException) {
        for sound in sounds {
            let bytes: [UInt8]? =
                switch sound.file {
                case .video(let asset): videos(asset)
                case .audio(let asset): await Self.bytes(of: asset.source)
                }
            guard let bytes, let file = JSTypedArray<UInt8>(bytes).jsObject.buffer.object else {
                try pageConsole.error("Blink: the sound \(sound.file.name) couldn't be loaded")
                continue
            }
            do {
                guard let buffer = try await JSPromise(try context.decodeAudioData(file))?.value.object,
                    let length = buffer.duration.number
                else { continue }
                self.sounds.append((sound, buffer, length))
            } catch {
                try pageConsole.error("Blink: the sound \(sound.file.name) couldn't be decoded")
            }
        }
    }

    /// A file's bytes: what it was given, or what's at its URL; none when that can't be fetched.
    private static func bytes(of source: FileSource) async -> [UInt8]? {
        switch source {
        case .file(let bytes): return bytes
        case .url(let url):
            do {
                guard let response = try await JSPromise(try fetchFile(url.absoluteString))?.value.object,
                    response.ok.boolean == true,
                    let read = try await JSPromise(from: response.bytes!())?.value,
                    let bytes = JSTypedArray<UInt8>.construct(from: read)
                else { return nil }
                return bytes.withUnsafeBytes { Array($0) }
            } catch {
                return nil
            }
        }
    }

    /// Whether the page may make sound yet, and its sound clock runs.
    var isRunning: Bool {
        get throws(JSException) { try context.state == "running" }
    }

    /// Seconds on the sound clock.
    var now: Double {
        get throws(JSException) { try context.currentTime }
    }

    /// Asks the page to let it make sound: allowed from within something the viewer did.
    func resume() throws(JSException) { _ = try context.resume() }

    /// What plays from a moment of the scene on: each stretch still to come, or under way, from the time on the
    /// sound clock that moment is.
    func starts(from moment: Moment, at time: Double, of sound: Composition.Sound, length: Double) -> [Start] {
        sound.stretches(in: scene).compactMap { whole -> Start? in
            guard let stretch = whole.within(0...length), stretch.scene.upperBound > moment.seconds else { return nil }
            let from = max(stretch.scene.lowerBound, moment.seconds)
            let offset = stretch.clip.lowerBound + (from - stretch.scene.lowerBound) * stretch.rate
            return Start(
                when: time + from - moment.seconds, offset: offset, duration: stretch.clip.upperBound - offset,
                rate: stretch.rate)
        }
    }

    /// Plays the scene's sounds from a moment of it, which is a time on the sound clock; whatever played stops.
    func play(from moment: Moment, at time: Double) throws(JSException) {
        try stop()
        let perSecond = Double(scene.rate.perSecond)
        for (sound, buffer, length) in sounds {
            let gain = try context.createGain()
            try gain.connect(try context.destination)
            // Its volume from each frame to the next, from the frame the moment is in.
            let volumes = sound.volumes(in: scene).map { $0.value }
            let first = min(volumes.count - 1, max(0, Int(moment.seconds * perSecond)))
            try gain.gain.setValueAtTime(volumes[first], time)
            for index in first..<(volumes.count - 1) where volumes[index] != volumes[index + 1] {
                let from = max(time, time + Double(index) / perSecond - moment.seconds)
                try gain.gain.setValueAtTime(volumes[index], from)
                try gain.gain.linearRampToValueAtTime(
                    volumes[index + 1], time + Double(index + 1) / perSecond - moment.seconds)
            }
            for start in starts(from: moment, at: time, of: sound, length: length) {
                let source = try context.createBufferSource()
                try source.setBuffer(buffer)
                try source.playbackRate.setValueAtTime(start.rate, time)
                try source.connect(gain)
                try source.start(start.when, start.offset, start.duration)
                playing.append((source, gain))
            }
        }
    }

    func stop() throws(JSException) {
        for (source, gain) in playing {
            try source.stop()
            try gain.disconnect()
        }
        playing = []
    }

    /// What would start for each sound from a moment that's time zero: to check a scene's sound by.
    func schedule(from moment: Moment) -> [[Start]] {
        sounds.map { starts(from: moment, at: 0, of: $0.sound, length: $0.length) }
    }
}
