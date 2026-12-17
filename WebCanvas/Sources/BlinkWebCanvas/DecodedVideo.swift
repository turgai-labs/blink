import Blink
internal import JavaScriptEventLoop
import JavaScriptKit

/// A video's frames as the browser decodes them, for whichever moment of the clip is asked for next: forwards,
/// backwards, held or jumped to. A frame decodes from the last sample before it that decodes on its own, so asking
/// for one feeds the decoder from there, a little past it, and keeps the frames nearest the moment asked for, as
/// many as fit a budget of memory. One asked for before it's decoded shows the nearest there is, and is there a few
/// frames later.
final class DecodedVideo {
    private let name: String
    /// The file's bytes and the samples in it, once it's here.
    private var file: (bytes: [UInt8], picture: VideoAsset.Samples)?
    private var decoder: VideoDecoder?
    /// Decoded frames, by their sample's place.
    private var frames: [Int: VideoFrame] = [:]
    /// The sample decoding last started from, and the next to give the decoder.
    private var (start, next) = (0, 0)
    /// The latest moment the decoder has given a frame for since it started: frames come in the order they show,
    /// so one before it that isn't kept was let go.
    private var decodedThrough: Video.Moment?
    /// Whether the decoder was told the samples have ended, after which it starts again from a sample that decodes
    /// on its own.
    private var ended = false
    /// Which sample each frame is of, by the time in microseconds its sample was given to the decoder with: frames
    /// come back carrying it.
    private var places: [Int: Int] = [:]
    /// The sample last asked for: the frames nearest it are the ones kept.
    private var asked = 0
    private var failed = false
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
    func load() async {
        switch source {
        case .file(let bytes): unpack(bytes)
        case .url(let url):
            do {
                guard let response = try await JSPromise(try fetchFile(url.absoluteString))?.value.object,
                    response.ok.boolean == true,
                    let read = try await JSPromise(from: response.bytes!())?.value,
                    let bytes = JSTypedArray<UInt8>.construct(from: read)
                else { return fail("isn't at its URL") }
                unpack(bytes.withUnsafeBytes { Array($0) })
            } catch {
                fail("couldn't be fetched from its URL")
            }
        }
    }

    /// Whether the file is here and unpacked, or never will be.
    var isLoaded: Bool { file != nil || failed }

    /// The frame showing at a moment of the clip, and whether it's that moment's own or, while that one decodes,
    /// the nearest there is. None before the file is here.
    func frame(at moment: Video.Moment) throws(JSException) -> (frame: VideoFrame, isExact: Bool)? {
        guard let file else { return nil }
        let samples = file.picture.samples
        let index = file.picture.index(at: moment)
        asked = index
        if frames[index] == nil {
            let key = file.picture.syncIndex(for: index)
            let letGo = decodedThrough.map { samples[index].time <= $0 } ?? false
            // Decoding goes on from where it is unless the frame is behind it, was let go, or is past samples
            // nothing needs.
            if decoder == nil || ended || index < start || key > next || letGo { try begin(at: key) }
        }
        try feed(through: index + Self.ahead)
        try keepNearest()
        if let frame = frames[index] { return (frame, true) }
        // The last decoded before it, as a player holds a frame; failing that, the first after.
        let before = frames.keys.filter { samples[$0].time <= samples[index].time }.max {
            samples[$0].time < samples[$1].time
        }
        let nearest = before ?? frames.keys.min { samples[$0].time < samples[$1].time }
        return nearest.flatMap { frames[$0] }.map { ($0, false) }
    }

    private func unpack(_ bytes: [UInt8]) {
        guard let picture = VideoAsset.Samples(bytes) else {
            return fail("isn't a video Blink unpacks: H.264 in an MP4 or QuickTime file without fragments")
        }
        file = (bytes, picture)
    }

    /// Starts decoding again from a sample that decodes on its own, letting go of every frame.
    private func begin(at key: Int) throws(JSException) {
        guard let file else { return }
        for frame in frames.values { try frame.close() }
        frames = [:]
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
        guard let file, let index = places[Int(try frame.timestamp)] else { return try frame.close() }
        let moment = file.picture.samples[index].time
        if let old = frames[index] { try old.close() }
        frames[index] = frame
        decodedThrough = max(decodedThrough ?? moment, moment)
        try keepNearest()
    }

    /// Lets go of the frames furthest in time from the one asked for, until what's kept fits the budget.
    private func keepNearest() throws(JSException) {
        guard let file else { return }
        let (samples, coded) = (file.picture.samples, file.picture.coded)
        let most = min(240, max(16, Self.budget / max(1, coded.width * coded.height * 3 / 2)))
        while frames.count > most {
            let time = samples[asked].time.seconds
            guard
                let furthest = frames.keys.max(by: {
                    abs(samples[$0].time.seconds - time) < abs(samples[$1].time.seconds - time)
                }),
                let frame = frames.removeValue(forKey: furthest)
            else { return }
            try frame.close()
        }
    }

    private func fail(_ what: String) {
        failed = true
        do {
            try pageConsole.error("Blink: the video \(name) \(what)")
        } catch {
            // Nothing more to tell it with.
        }
    }
}
