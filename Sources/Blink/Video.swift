/// A video file, MP4 or QuickTime, to play in scenes: the name outputs know it by, how many pixels it shows, how long
/// it lasts and whether it has sound, and where the file is, which each output decodes. Like an `ImageAsset`, it's
/// made once, outside any scene, and fails there when it isn't a video.
public struct VideoAsset: Hashable {
    public enum Container: Hashable {
        case mp4, quickTime
    }

    /// Letters, digits, `-` and `_`: what a page can name it by.
    public let name: String
    public let container: Container
    /// How many pixels across and down it shows, turned as it's meant to be seen.
    public let pixels: (width: Int, height: Int)
    public let length: Length
    public let hasSound: Bool
    public let source: FileSource

    /// A video from its file, if the bytes are an MP4 or QuickTime file with a picture whose size and length its
    /// header gives, and the name is letters, digits, `-` and `_`.
    public init?(name: String, bytes: [UInt8]) {
        guard namesAFile(name), let header = Self.read(bytes), header.pixels.width > 0, header.pixels.height > 0
        else { return nil }
        (self.name, container, pixels, length, hasSound, source) = (
            name, header.container, header.pixels, header.length, header.hasSound, .file(bytes: bytes)
        )
    }

    /// A video a page loads from an address, with what its file's header says written down: layout doesn't wait
    /// for the file. The size, length and sound are the file's own, read from it where the page is built.
    public init?(
        name: String, url: URL, container: Container, pixels: (width: Int, height: Int), length: Length,
        hasSound: Bool
    ) {
        guard namesAFile(name), pixels.width > 0, pixels.height > 0 else { return nil }
        (self.name, self.container, self.pixels, self.length, self.hasSound, source) = (
            name, container, pixels, length, hasSound, .url(url)
        )
    }

    public static func == (a: VideoAsset, b: VideoAsset) -> Bool { a.name == b.name && a.source == b.source }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }

    /// What an MP4's or QuickTime's boxes say: its movie's length, and of its tracks, the picture's size, turned by
    /// its matrix, and whether one is sound. Still pictures in the same boxes, AVIF and HEIF, aren't videos.
    private static func read(_ bytes: [UInt8])
        -> (container: Container, pixels: (width: Int, height: Int), length: Length, hasSound: Bool)?
    {
        let top = Bytes.boxes(bytes, in: 0..<bytes.count)
        let brand = top.first(where: { $0.type == "ftyp" }).flatMap { Bytes.text(bytes, at: $0.content.lowerBound) }
        if let brand, ["avif", "avis", "heic", "heix", "mif1", "msf1"].contains(brand) { return nil }
        guard let moov = top.first(where: { $0.type == "moov" }) else { return nil }
        let inMovie = Bytes.boxes(bytes, in: moov.content)
        // The movie's length: its duration in its timescale's units.
        guard let mvhd = inMovie.first(where: { $0.type == "mvhd" }) else { return nil }
        let start = mvhd.content.lowerBound
        let wide = bytes[start] == 1
        guard let timescale = Bytes.bigEndian(bytes, at: start + (wide ? 20 : 12), count: 4), timescale > 0,
            let duration = Bytes.bigEndian(bytes, at: start + (wide ? 24 : 16), count: wide ? 8 : 4),
            let length = Length(seconds: Double(duration) / Double(timescale))
        else { return nil }
        var (pixels, hasSound): ((width: Int, height: Int)?, Bool) = (nil, false)
        for trak in inMovie where trak.type == "trak" {
            let inTrack = Bytes.boxes(bytes, in: trak.content)
            guard let mdia = inTrack.first(where: { $0.type == "mdia" }),
                let hdlr = Bytes.boxes(bytes, in: mdia.content).first(where: { $0.type == "hdlr" }),
                let handler = Bytes.text(bytes, at: hdlr.content.lowerBound + 8)
            else { continue }
            if handler == "soun" { hasSound = true }
            guard handler == "vide", pixels == nil, let tkhd = inTrack.first(where: { $0.type == "tkhd" }) else {
                continue
            }
            // The track's size, 16.16 fixed point, after its matrix; a quarter turn in the matrix swaps it.
            let start = tkhd.content.lowerBound
            let wide = bytes[start] == 1
            let (matrix, size) = (start + (wide ? 52 : 40), start + (wide ? 88 : 76))
            guard let width = Bytes.bigEndian(bytes, at: size, count: 4),
                let height = Bytes.bigEndian(bytes, at: size + 4, count: 4),
                let a = Bytes.bigEndian(bytes, at: matrix, count: 4)
            else { continue }
            let (w, h) = (width >> 16, height >> 16)
            pixels = a == 0 ? (h, w) : (w, h)
        }
        guard let pixels else { return nil }
        return (brand == "qt  " ? .quickTime : .mp4, pixels, length, hasSound)
    }
}

/// How loud something is: from silent, 0, to as recorded, 1.
public struct Volume: Hashable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    public let value: Double

    /// A volume, with anything outside 0...1 brought to its nearest end.
    public init(clamping value: Double) { self.value = value.isFinite ? min(1, max(0, value)) : 0 }
    public init(floatLiteral value: Double) {
        precondition((0...1).contains(value), "a volume is between 0 and 1")
        self.value = value
    }
    public init(integerLiteral value: Int) { self.init(floatLiteral: Double(value)) }

    public static var silent: Self { 0 }
    public static var full: Self { 1 }
}

/// A video playing, as Motion Canvas' and Remotion's `Video` play one: drawn as an `Image` is, at a point a pixel or
/// fitted into a size of its own, and played from its start, at its own speed, from when its layer's time starts, so a
/// `Run` places it in the scene. Which moment of the clip shows is a value like any other, as AVFoundation's and HTML's
/// `currentTime`: a track over the layer's time can freeze it, ramp it or play it backwards, as After Effects' time
/// remapping does. Past its end, it holds its last frame. Its sound, if it has one, plays with it, at its volume.
public struct Video: Element {
    /// A moment of a clip, from its start: the clip's own time, which a scene's moments aren't.
    public struct Moment: Hashable, Comparable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
        public let seconds: Double

        /// A moment of a clip, with a time before its start brought to its start.
        public init(clamping seconds: Double) { self.seconds = seconds.isFinite ? max(0, seconds) : 0 }
        public init(floatLiteral seconds: Double) {
            precondition(seconds.isFinite && seconds >= 0, "a moment of a clip is at or after its start")
            self.seconds = seconds
        }
        public init(integerLiteral seconds: Int) { self.init(floatLiteral: Double(seconds)) }

        public static var start: Self { 0 }
        public static func < (a: Moment, b: Moment) -> Bool { a.seconds < b.seconds }

        /// The moment to the nearest six-thousandth of a second, as AVFoundation takes a time it's asked for: a
        /// moment a track's arithmetic leaves a hair short of a frame is that frame's, in every output.
        public var nearestTick: Moment { Moment(clamping: (seconds * 6000).rounded() / 6000) }
    }

    /// Which moment of the clip shows as the layer's time runs.
    public enum Playback {
        /// From its start, so fast, round and round or holding its last frame.
        case playing(rate: Double, loops: Bool)
        /// Wherever a course over the layer's time says.
        case currentTime(Animated<Moment>)
    }

    public let asset: VideoAsset
    /// The size it takes in layout.
    public private(set) var size: Size
    public private(set) var contentMode: ContentMode = .fit
    public private(set) var playback: Playback = .playing(rate: 1, loops: false)
    public private(set) var volume: Animated<Volume> = .constant(.full)
    public private(set) var isMuted = false

    public init(_ asset: VideoAsset) {
        self.asset = asset
        size = Size(
            width: Distance(clamping: Double(asset.pixels.width)),
            height: Distance(clamping: Double(asset.pixels.height)))
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.video(self))] }

    /// Drawn in a size of its own, its picture fitted into it or filling it.
    public func size(_ size: Size, contentMode: ContentMode = .fit) -> Video {
        changed { ($0.size, $0.contentMode) = (size, contentMode) }
    }
    /// The moment of the clip that shows, over the layer's time: a track holds, ramps or reverses it.
    public func currentTime(_ time: Animated<Moment>) -> Video { changed { $0.playback = .currentTime(time) } }
    public func currentTime(_ time: some AnimatedConvertible<Moment>) -> Video { currentTime(time.animated) }
    /// Played this many times as fast: 2 is twice as fast, 0.5 half.
    public func playbackRate(_ rate: Double) -> Video {
        changed {
            let loops = if case .playing(_, let loops) = $0.playback { loops } else { false }
            $0.playback = .playing(rate: rate.isFinite ? max(0, rate) : 1, loops: loops)
        }
    }
    /// Round and round, from its start again after its end.
    public func loop() -> Video {
        changed {
            let rate: Double = if case .playing(let rate, _) = $0.playback { rate } else { 1 }
            $0.playback = .playing(rate: rate, loops: true)
        }
    }
    public func volume(_ volume: Animated<Volume>) -> Video { changed { $0.volume = volume } }
    public func volume(_ volume: some AnimatedConvertible<Volume>) -> Video { self.volume(volume.animated) }
    /// Without its sound.
    public func muted() -> Video { changed { $0.isMuted = true } }

    /// Where its picture is drawn in its frame: the size it takes, fitted or filled, in the middle.
    public var drawn: (origin: Point, size: Size) { contentMode.place(asset.pixels, in: size) }

    /// The moment of the clip showing at a moment of its layer's: never before its start or past its end.
    public func moment(at moment: Blink.Moment, _ inputs: Inputs = .none) -> Moment {
        let length = asset.length.seconds
        switch playback {
        case .playing(let rate, let loops):
            let played = rate * moment.seconds
            return Moment(
                clamping: loops && length > 0 ? played.truncatingRemainder(dividingBy: length) : min(played, length))
        case .currentTime(let time):
            return Moment(clamping: min(time.value(at: moment, inputs).seconds, length))
        }
    }

    private func changed(_ change: (inout Video) -> Void) -> Video {
        var video = self
        change(&video)
        return video
    }
}

extension Volume: Interpolatable {
    public static func interpolate(_ from: Volume, _ to: Volume, _ progress: Double) -> Volume {
        Volume(clamping: .interpolate(from.value, to.value, progress))
    }
}

extension Video.Moment: Interpolatable {
    public static func interpolate(_ from: Video.Moment, _ to: Video.Moment, _ progress: Double) -> Video.Moment {
        Video.Moment(clamping: .interpolate(from.seconds, to.seconds, progress))
    }
}

extension Volume: AnimatedConvertible { public var animated: Animated<Volume> { .constant(self) } }
extension Video.Moment: AnimatedConvertible { public var animated: Animated<Video.Moment> { .constant(self) } }
