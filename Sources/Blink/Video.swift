/// A video file, MP4 or QuickTime, to play in scenes: the name outputs know it by, how many pixels it shows, how long
/// it lasts and whether it has sound, and where the file is, which each output decodes. Like an `ImageAsset`, it's
/// made once, outside any scene, and fails there when it isn't a video.
public struct VideoAsset: Hashable, Sendable {
    public enum Container: Hashable, Sendable {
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
    /// The files a page should rather load than `source`, the first most of all.
    public let preferred: [Source]

    /// A video from its file, if the bytes are an MP4 or QuickTime file with a picture whose size and length its
    /// header gives, and the name is letters, digits, `-` and `_`.
    public init(name: String, bytes: [UInt8]) throws(AssetFailure) {
        self.name = try fileName(name)
        guard let header = Self.read(bytes) else { throw .file(name, isNot: "an MP4 or QuickTime video") }
        (container, pixels, length, hasSound, source, preferred) = (
            header.container, header.pixels, header.length, header.hasSound, .file(bytes: bytes), []
        )
    }

    /// A video a page loads from an address, with what its file's header says written down: layout doesn't wait
    /// for the file. The size, length and sound are the file's own, read from it where the page is built.
    public init(
        name: String, url: URL, container: Container, pixels: (width: Int, height: Int), length: Length,
        hasSound: Bool
    ) throws(AssetFailure) {
        self.name = try fileName(name)
        guard pixels.width > 0, pixels.height > 0 else { throw .noPixels(name) }
        (self.container, self.pixels, self.length, self.hasSound, source, preferred) = (
            container, pixels, length, hasSound, .url(url), []
        )
    }

    /// A video whose file was read and checked where it was built: what `BlinkResources` writes, and nothing else
    /// may, as nothing here checks again.
    @_spi(Resources) public init(
        checked name: String, _ container: Container, pixels: (width: Int, height: Int), length: Duration,
        hasSound: Bool, bytes: [UInt8]
    ) {
        (self.name, self.container, self.pixels, self.length, self.hasSound, source, preferred) = (
            name, container, pixels, Length(clamping: length), hasSound, .file(bytes: bytes), []
        )
    }

    public static func == (a: VideoAsset, b: VideoAsset) -> Bool {
        a.name == b.name && a.source == b.source && a.preferred == b.preferred
    }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }

    /// What an MP4's or QuickTime's boxes say: its movie's length, and of its tracks, the picture's size, turned by
    /// its matrix, and whether one is sound. Still pictures in the same boxes, AVIF and HEIF, aren't videos.
    static func read(_ bytes: [UInt8])
        -> (container: Container, pixels: (width: Int, height: Int), length: Length, hasSound: Bool)?
    {
        let top = Bytes.boxes(bytes, in: 0..<bytes.count)
        let brand = top.first(where: { $0.type == "ftyp" }).flatMap { Bytes.text(bytes, at: $0.content.lowerBound) }
        if let brand, ["avif", "avis", "heic", "heix", "mif1", "msf1"].contains(brand) { return nil }
        guard let movie = Bytes.movie(bytes) else { return nil }
        var pixels: (width: Int, height: Int)?
        for (handler, inTrack) in movie.tracks {
            guard handler == "vide", pixels == nil, let tkhd = inTrack.first(where: { $0.type == "tkhd" }) else {
                continue
            }
            // The track's size, 16.16 fixed point, after its matrix; a quarter turn in the matrix swaps it.
            let start = tkhd.content.lowerBound
            let wide = Bytes.bigEndian(bytes, at: start, count: 1) == 1
            let (matrix, size) = (start + (wide ? 52 : 40), start + (wide ? 88 : 76))
            guard let width = Bytes.bigEndian(bytes, at: size, count: 4),
                let height = Bytes.bigEndian(bytes, at: size + 4, count: 4),
                let a = Bytes.bigEndian(bytes, at: matrix, count: 4)
            else { continue }
            let (w, h) = (width >> 16, height >> 16)
            pixels = a == 0 ? (h, w) : (w, h)
        }
        guard let pixels, pixels.width > 0, pixels.height > 0 else { return nil }
        let hasSound = movie.tracks.contains { $0.handler == "soun" }
        return (brand == "qt  " ? .quickTime : .mp4, pixels, movie.length, hasSound)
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
/// fitted into a size of its own. Like an `Audio`, it has no playback of its own: the frame of its clip that shows is
/// the one at its own moment, the time every element has. When it starts, how fast it runs, whether it's held, run
/// back or started again are what `Run`, `playbackRate`, `currentTime` and `loop` say, as for anything. Before its
/// clip's start it shows the first frame, and past its end the last. Its sound, if it has one, plays with it, and is
/// silent outside the clip. It's media: it has a volume and can be muted.
public struct Video: Media, Drawable {
    public let asset: VideoAsset
    let size: Size?
    let contentMode: ContentMode

    public init(_ asset: VideoAsset) { self.init(asset, size: nil, .fit) }
    private init(_ asset: VideoAsset, size: Size?, _ contentMode: ContentMode) {
        (self.asset, self.size, self.contentMode) = (asset, size, contentMode)
    }

    public var _drawn: Drawn { .picture(asset, pixels: asset.pixels, size: size, contentMode) }
    public var _sound: VideoAsset? { asset }

    /// Drawn in a size of its own, its picture fitted into it or filling it, cut at its edges.
    public func size(_ size: Size, contentMode: ContentMode = .fit) -> Video { Video(asset, size: size, contentMode) }
}

extension VideoAsset {
    /// The moment of the clip whose frame shows at a moment of its own: never before its start or past its end.
    package func showing(at moment: Moment) -> Moment { min(max(moment, .start), .start + length) }

    /// The moment of its clip that sounds at a moment of its own; none outside the clip.
    package func sounding(at moment: Moment) -> Moment? {
        moment >= .start && moment < .start + length ? moment : nil
    }
}

extension Volume: Interpolatable {
    public static func interpolate(_ from: Volume, _ to: Volume, _ progress: Double) -> Volume {
        Volume(clamping: .interpolate(from.value, to.value, progress))
    }
    public static func preservesInterpolation(_ from: Volume, _ to: Volume, within reach: ClosedRange<Double>?) -> Bool
    {
        (0...1).holds(from.value, to.value, within: reach)
    }
}

extension Volume: AnimatedConvertible { public var animated: Animated<Volume> { .constant(self) } }

extension Moment {
    /// How many of a clip's units it is since the start, to the nearest: so many to a second, as its file counts
    /// time. A clip's frames are found by these, in its own units: a moment worked out at a rate can come an instant
    /// short of a frame, and no fixed grid of a second's parts lands on every clip's frames, a 29.97 clip's among them.
    public func units(perSecond: Int) -> Int {
        let second = Duration.seconds(1).attoseconds
        let scaled = sinceStart.attoseconds * Int128(perSecond)
        return Int((scaled + (scaled >= 0 ? second / 2 : -(second / 2))) / second)
    }
}
