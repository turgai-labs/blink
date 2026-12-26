import Blink
import BlinkLayout
internal import JavaScriptEventLoop
import JavaScriptKit

/// Decoding a video's frames in a page: done outside. Asked for through a token, in a scope around a page's video.
struct Decoding: Outside {
    typealias Performer = PageVideo
}

/// A video in a page: its file, and the browser's decoder with the frames it's given. It owns them: dropped, the
/// decoder ends and every frame is let go. Nothing outside this file can reach either.
struct PageVideo: ~Copyable {
    private let decoded: DecodedVideo

    /// A video with its file unpacked, fetched by the page first when it's given by its URL.
    init(_ asset: VideoAsset, with loading: inout Token<Loading>) async {
        decoded = DecodedVideo(asset)
        await decoded.load(with: &loading)
    }

    deinit {
        // Its decoder calls back into it, so it's told to end: nothing else would.
        let decoded = decoded
        logged { () throws(JSException) in try decoded.close() }
    }

    /// The file's bytes: its sound is decoded from them too.
    var bytes: [UInt8]? { decoded.bytes }

    fileprivate func show(_ moments: [Moment]) throws(JSException) { try decoded.show(moments) }
    fileprivate func rest() throws(JSException) { try decoded.rest() }
    fileprivate func withFrame<Result>(
        at moment: Moment, _ body: (VideoFrame, _ isExact: Bool) throws(JSException) -> Result
    ) throws(JSException) -> Result? {
        try decoded.withFrame(at: moment, body)
    }
}

extension Token where Effect == Decoding {
    /// Decodes what shows at these moments of the clip, those showing now first, and lets go of what they don't need.
    func show(_ moments: [Moment]) throws(JSException) { try performer.show(moments) }

    /// Lets go of every frame, as it isn't shown: asked for one again, it decodes from there.
    func rest() throws(JSException) { try performer.rest() }

    /// Lends the frame showing at a moment of the clip, and whether it's that moment's own or, while that one
    /// decodes, the nearest there is. None before there's any.
    func withFrame<Result>(
        at moment: Moment, _ body: (VideoFrame, _ isExact: Bool) throws(JSException) -> Result
    ) throws(JSException) -> Result? {
        try performer.withFrame(at: moment, body)
    }
}

/// A video's frames as the browser decodes them, for the moments of the clip that are shown now or soon: forwards,
/// backwards, held or jumped to. A frame decodes from the last sample before it that decodes on its own, so one that's
/// needed feeds the decoder from there, a little past it, and the frames from there on are what's kept, the nearest of
/// them when they're more than a budget of memory. One asked for before it's decoded shows the nearest there is, and is
/// there a few frames later.
private final class DecodedVideo {
    private let name: String
    /// The file's bytes, once they're here: its sound is decoded from them too.
    private(set) var bytes: [UInt8]?
    /// The file's bytes and the samples in it, once it's here.
    private var file: (bytes: [UInt8], picture: VideoAsset.Samples)?
    private var decoder: VideoDecoder?
    /// Decoded frames, by their sample's place.
    private var frames = Owned<Int, Frame>()
    /// The sample decoding last started from, and the next to give the decoder.
    private var (start, next) = (0, 0)
    /// The latest moment the decoder has given a frame for since it started: frames come in the order they show,
    /// so one before it that isn't kept was let go.
    private var decodedThrough: Moment?
    /// Whether the decoder was told the samples have ended, after which it starts again from a sample that decodes
    /// on its own.
    private var ended = false
    /// Which sample each frame is of, by the time in microseconds its sample was given to the decoder with: frames
    /// come back carrying it.
    private var places: [Int: Int] = [:]
    /// The samples showing now or soon, the first now: the frames they need are the ones kept.
    private var needed: [Int] = []
    // Functions the page calls, kept as long as the video is.
    private var callbacks: [JSObject] = []
    private var errors: [JSTypedClosure<(JSObject) -> Void>] = []
    private var outputs: [JSTypedClosure<(VideoFrame) -> Void>] = []

    /// How many samples past the one asked for the decoder is given: frames stored out of order show only once
    /// those after them are in, and playing on needs the next ones soon.
    private static var ahead: Int { 12 }
    /// How much memory decoded frames may hold, a frame taking a byte and a half a pixel.
    private static var budget: Int { 256 * 1024 * 1024 }

    private let source: FileSource

    init(_ asset: VideoAsset) { (name, source) = (asset.name, asset.source) }

    /// Unpacks the video's file, fetched by the page first when it's given by its URL.
    func load(with loading: inout Token<Loading>) async {
        do {
            guard let bytes = try await loading.bytes(of: source) else { return fail("isn't at its URL") }
            unpack(bytes)
        } catch {
            fail("couldn't be fetched from its URL")
        }
    }

    /// Decodes what shows at these moments of the clip, those showing now first, and lets go of what they don't need.
    func show(_ moments: [Moment]) throws(JSException) {
        guard let file else { return }
        let samples = file.picture.samples
        needed = moments.map { file.picture.index(at: $0) }
        if let index = needed.first(where: { !frames.contains($0) }) {
            let key = file.picture.syncIndex(for: index)
            let letGo = decodedThrough.map { samples[index].time <= $0 } ?? false
            // Decoding goes on from where it is unless the frame is behind it, was let go, or is past samples
            // nothing needs.
            if decoder == nil || index < start || key > next || letGo { try begin(at: key) }
        }
        for index in needed where file.picture.syncIndex(for: index) <= next { try feed(through: index + Self.ahead) }
        try keepNeeded()
    }

    /// Lends the frame showing at a moment of the clip, and whether it's that moment's own or, while that one
    /// decodes, the nearest there is. None before there's any.
    func withFrame<Result>(
        at moment: Moment, _ body: (VideoFrame, _ isExact: Bool) throws(JSException) -> Result
    ) throws(JSException) -> Result? {
        guard let file else { return nil }
        let samples = file.picture.samples
        let index = file.picture.index(at: moment)
        if frames.contains(index) {
            return try frames.read(index) { own throws(JSException) in try body(own.frame, true) }
        }
        // The last decoded before it, as a player holds a frame; failing that, the first after.
        let before = frames.keys.filter { samples[$0].time <= samples[index].time }.max {
            samples[$0].time < samples[$1].time
        }
        let nearest = before ?? frames.keys.min { samples[$0].time < samples[$1].time }
        guard let nearest else { return nil }
        return try frames.read(nearest) { own throws(JSException) in try body(own.frame, false) }
    }

    /// Lets go of every frame, as it isn't shown: asked for one again, it decodes from there.
    func rest() throws(JSException) {
        guard !needed.isEmpty else { return }
        frames = Owned()
        try decoder?.reset()
        // Past every sample: whatever is needed next is behind it.
        let count = file?.picture.samples.count ?? 0
        (start, next, needed) = (count, count, [])
    }

    /// Ends for good, with all it holds.
    func close() throws(JSException) {
        frames = Owned()
        try decoder?.close()
        (decoder, file, bytes, callbacks) = (nil, nil, nil, [])
        for output in outputs { output.release() }
        for error in errors { error.release() }
        (outputs, errors) = ([], [])
    }

    private func unpack(_ bytes: [UInt8]) {
        self.bytes = bytes
        guard let picture = VideoAsset.Samples(bytes) else {
            return fail("isn't a video Blink unpacks: H.264 in an MP4 or QuickTime file without fragments")
        }
        file = (bytes, picture)
    }

    /// Starts decoding again from a sample that decodes on its own.
    private func begin(at key: Int) throws(JSException) {
        guard let file else { return }
        (start, next, decodedThrough, ended, places) = (key, key, nil, false, [:])
        let decoder: VideoDecoder
        if let made = self.decoder { decoder = made } else { decoder = try made() }
        try decoder.reset()
        let codec = file.picture.codec
        try decoder.configure(
            VideoDecoderConfiguration(
                codec: codec.name, description: JSTypedArray<UInt8>(codec.configuration), optimizeForLatency: true))
        self.decoder = decoder
    }

    private func made() throws(JSException) -> VideoDecoder {
        let output = JSTypedClosure<(VideoFrame) -> Void> { [self] frame in
            do {
                try took(frame)
            } catch {
                fail("couldn't be decoded")
            }
        }
        let error = JSTypedClosure<(JSObject) -> Void> { [self] _ in fail("couldn't be decoded") }
        let functions = JSObject()
        _ = try ObjectProperties.setFrames(functions, "output", output)
        _ = try ObjectProperties.setErrors(functions, "error", error)
        callbacks.append(functions)
        outputs.append(output)
        errors.append(error)
        return try VideoDecoder(functions)
    }

    /// Gives the decoder every sample it hasn't had, up to one; past the last, tells it they've ended, so it gives
    /// the frames it was holding for what might have followed.
    private func feed(through last: Int) throws(JSException) {
        guard let file, let decoder, !ended else { return }
        let samples = file.picture.samples
        while next < samples.count, next <= last {
            let sample = samples[next]
            let data = file.bytes.withUnsafeBufferPointer { bytes in
                JSTypedArray<UInt8>(buffer: UnsafeBufferPointer(rebasing: bytes[sample.bytes]))
            }
            let microseconds = (sample.time.seconds * 1_000_000).rounded()
            places[Int(microseconds)] = next
            try decoder.decode(
                EncodedVideoChunk(
                    EncodedVideoChunkSample(
                        type: sample.isSync ? "key" : "delta", timestamp: microseconds, data: data)))
            next += 1
        }
        if next == samples.count {
            try decoder.flush()
            ended = true
        }
    }

    /// A frame from the decoder: kept by its sample's place.
    private func took(_ frame: VideoFrame) throws(JSException) {
        // Owned from here: one that has no place is closed as this returns.
        let own = Frame(frame: frame)
        guard let file, let index = places[Int(try frame.timestamp)] else { return }
        let moment = file.picture.samples[index].time
        frames.insert(own, for: index)
        decodedThrough = max(decodedThrough ?? moment, moment)
        try keepNeeded()
    }

    /// Lets go of the frames that aren't needed: each one that is needs those from the last sample before it that
    /// decodes on its own to where the samples given ahead of it end, as playing on from it, either way, does. Of
    /// those, the furthest in time from the one showing go until what's kept fits the budget.
    private func keepNeeded() throws(JSException) {
        guard let file, let showing = needed.first else { return }
        let (picture, coded) = (file.picture, file.picture.coded)
        let samples = picture.samples
        let kept = needed.map { index in
            let ahead = min(samples.count, index + Self.ahead + 1)
            return picture.syncIndex(for: index)..<(samples[ahead...].firstIndex { $0.isSync } ?? samples.count)
        }
        frames.keep { index in kept.contains { $0.contains(index) } }
        let most = min(240, max(16, Self.budget / max(1, coded.width * coded.height * 3 / 2)))
        let time = samples[showing].time.seconds
        while frames.count > most {
            guard
                let furthest = frames.keys.max(by: {
                    abs(samples[$0].time.seconds - time) < abs(samples[$1].time.seconds - time)
                })
            else { return }
            _ = frames.remove(furthest)
        }
    }

    private func fail(_ what: String) {
        do {
            try pageConsole.error("Blink: the video \(name) \(what)")
        } catch {
            // Nothing more to tell it with.
        }
    }
}

/// A decoded frame. It holds its pixels until it's closed: dropped, it closes, and there's never a second one of it.
private struct Frame: ~Copyable {
    let frame: VideoFrame

    deinit {
        let frame = frame
        logged { () throws(JSException) in try frame.close() }
    }
}
