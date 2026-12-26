/// A sound file to play in scenes: the name outputs know it by, how long it lasts, and where the file is, which each
/// output decodes. Like a `VideoAsset`, it's made once, outside any scene, and fails there when it isn't a sound.
public struct AudioAsset: Hashable, Sendable {
    public enum Format: Hashable, Sendable {
        /// AAC in an MPEG-4 file: what a video's sound usually is, on its own.
        case m4a
        /// Samples as they are, in a RIFF file.
        case wav
        case mp3
    }

    /// Letters, digits, `-` and `_`: what a page can name it by.
    public let name: String
    public let format: Format
    public let length: Length
    public let source: FileSource

    /// A sound from its file, if the bytes are an M4A or a WAV file whose header gives its length, and the name is
    /// letters, digits, `-` and `_`. An MP3's length isn't in a header: it's given by its URL.
    public init(name: String, bytes: [UInt8]) throws(AssetFailure) {
        self.name = try fileName(name)
        guard let header = Self.m4a(bytes) ?? Self.wav(bytes) else { throw .file(name, isNot: "an M4A or a WAV sound") }
        (format, length, source) = (header.format, header.length, .file(bytes: bytes))
    }

    /// A sound read from an address, with its length written down: layout doesn't wait for the file. The length is
    /// the file's own, read from it where the page is built.
    public init(name: String, url: URL, format: Format, length: Length) throws(AssetFailure) {
        self.name = try fileName(name)
        (self.format, self.length, source) = (format, length, .url(url))
    }

    /// A sound whose file was read and checked where it was built: what `BlinkResources` writes, and nothing else
    /// may, as nothing here checks again.
    @_spi(Resources) public init(checked name: String, _ format: Format, length: Duration, bytes: [UInt8]) {
        (self.name, self.format, self.length, source) = (name, format, Length(clamping: length), .file(bytes: bytes))
    }

    /// An MPEG-4 file with sound and no picture: its movie's length.
    private static func m4a(_ bytes: [UInt8]) -> (format: Format, length: Length)? {
        guard let movie = Bytes.movie(bytes), movie.tracks.contains(where: { $0.handler == "soun" }),
            !movie.tracks.contains(where: { $0.handler == "vide" })
        else { return nil }
        return (.m4a, movie.length)
    }

    /// A RIFF file of samples: how many its data chunk holds, at the rate its format chunk gives.
    private static func wav(_ bytes: [UInt8]) -> (format: Format, length: Length)? {
        guard Bytes.text(bytes, at: 0) == "RIFF", Bytes.text(bytes, at: 8) == "WAVE" else { return nil }
        var (index, rate, frame, data): (Int, Int?, Int?, Int?) = (12, nil, nil, nil)
        // Its chunks, one after another: a name, a size, then that many bytes, padded to an even count.
        while let kind = Bytes.text(bytes, at: index), let size = Bytes.littleEndian(bytes, at: index + 4, count: 4) {
            if kind == "fmt " {
                rate = Bytes.littleEndian(bytes, at: index + 12, count: 4)
                frame = Bytes.littleEndian(bytes, at: index + 20, count: 2)
            }
            if kind == "data" { data = min(size, bytes.count - index - 8) }
            index += 8 + size + size % 2
        }
        guard let rate, rate > 0, let frame, frame > 0, let data, let length = Length(.seconds(data / frame) / rate)
        else { return nil }
        return (.wav, length)
    }
}

/// A sound playing in a scene. It has no picture and takes no room, and no playback of its own: it plays its file at
/// its own moment, the time every element has. When it starts, how fast it runs and whether it starts again are what
/// `Run`, `playbackRate`, `currentTime` and `loop` say, as for anything. Before its file's start and past its end,
/// it's silent. It's media: it has a volume and can be muted.
public struct Audio: Media {
    public let asset: AudioAsset

    public init(_ asset: AudioAsset) { self.asset = asset }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.audio(self))] }

    /// The moment of its file that sounds at a moment of its own; none outside its file.
    public func sounding(at moment: Moment) -> Moment? {
        moment >= .start && moment < .start + asset.length ? moment : nil
    }
}
