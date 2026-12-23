// For Foundation's URL, which is what a file's address is where Foundation exists.
#if canImport(Foundation)
    public import struct Foundation.URL
#endif

extension VideoAsset {
    /// One of a video's files, compressed one way: what a `<source>` is to a page's `<video>`.
    public struct Source: Hashable {
        public let file: FileSource
        public let container: Container
        /// How its picture is compressed, as pages write codecs (RFC 6381), such as `av01.0.05M.08`: what a browser
        /// knows by, before loading it, whether it can play it. None for one Blink doesn't know the name of, which a
        /// browser finds out about by loading it.
        public let codec: String?
        let width, height: Int
        let length: Length
        let hasSound: Bool

        /// A file that's in what's drawn.
        public init(bytes: [UInt8]) throws(Failure) { try self.init(bytes, at: nil) }
        /// A file a page loads from an address, read where the page is built: the page only links to it.
        public init(bytes: [UInt8], url: URL) throws(Failure) { try self.init(bytes, at: url) }

        private init(_ bytes: [UInt8], at url: URL?) throws(Failure) {
            guard let header = VideoAsset.read(bytes), header.pixels.width > 0, header.pixels.height > 0 else {
                throw .notAVideo(Self.name(url))
            }
            file = url.map { .url($0) } ?? .file(bytes: bytes)
            (container, length, hasSound) = (header.container, header.length, header.hasSound)
            (width, height) = header.pixels
            codec = Self.codec(bytes)
        }

        /// What it's called when something is wrong with it.
        var name: String { if case .url(let url) = file { Self.name(url) } else { Self.name(nil) } }
        private static func name(_ url: URL?) -> String { url.map { $0.absoluteString } ?? "a file given as bytes" }

        /// The codec of the first picture track, by its decoder's configuration.
        private static func codec(_ bytes: [UInt8]) -> String? {
            func box(_ type: String, in range: Range<Int>) -> Range<Int>? {
                Bytes.boxes(bytes, in: range).first { $0.type == type }?.content
            }
            guard let track = Bytes.movie(bytes)?.tracks.first(where: { $0.handler == "vide" }),
                let mdia = track.boxes.first(where: { $0.type == "mdia" })?.content,
                let stsd = box("minf", in: mdia).flatMap({ box("stbl", in: $0) }).flatMap({ box("stsd", in: $0) }),
                stsd.count > 8, let entry = Bytes.boxes(bytes, in: (stsd.lowerBound + 8)..<stsd.upperBound).first,
                entry.content.count > 78
            else { return nil }
            func configuration(_ type: String, atLeast count: Int) -> [UInt8]? {
                box(type, in: (entry.content.lowerBound + 78)..<entry.content.upperBound)
                    .flatMap { $0.count >= count ? Array(bytes[$0]) : nil }
            }
            switch entry.type {
            case "avc1":
                return configuration("avcC", atLeast: 7).map { Samples.Codec.h264(configuration: $0).name }
            case "hvc1", "hev1":
                return configuration("hvcC", atLeast: 13).map { entry.type + "." + hevc($0) }
            case "av01":
                return configuration("av1C", atLeast: 4).map { "av01." + av1($0) }
            default: return nil
            }
        }

        /// Its profile, what else can decode it, with its bits the other way round, its tier and level, and its
        /// constraints up to the last there is.
        private static func hevc(_ record: [UInt8]) -> String {
            let space = ["", "A", "B", "C"][Int(record[1] >> 6)]
            let compatible = record[2...5].reversed().map { byte in
                (0..<8).reduce(0 as UInt8) { $0 | (byte >> $1 & 1) << (7 - $1) }
            }
            let digits = compatible.map(Bytes.hexadecimal).joined().drop { $0 == "0" }
            let constraints = record[6...11].reversed().drop { $0 == 0 }.reversed()
            return "\(space)\(record[1] & 31).\(digits.isEmpty ? "0" : String(digits))."
                + "\(record[1] >> 5 & 1 == 1 ? "H" : "L")\(record[12])"
                + constraints.map { "." + Bytes.hexadecimal($0).uppercased() }.joined()
        }

        /// Its profile, its level and tier, and how many bits a colour has.
        private static func av1(_ record: [UInt8]) -> String {
            let level = record[1] & 31
            let bits = record[2] >> 6 & 1 == 0 ? "08" : record[2] >> 5 & 1 == 0 ? "10" : "12"
            return "\(record[1] >> 5).\(level < 10 ? "0" : "")\(level)\(record[2] >> 7 == 1 ? "H" : "M").\(bits)"
        }
    }

    /// Why files don't make a video, each file by its address.
    public enum Failure: Error, Hashable, CustomStringConvertible {
        /// It isn't an MP4 or QuickTime file with a picture.
        case notAVideo(String)
        case noSources
        /// A name with anything but letters, digits, `-` and `_`.
        case name(String)
        /// A file whose picture isn't the size of the last one's.
        case size(String, last: String)
        /// A file longer or shorter than the last one, by more than a tenth of a second.
        case length(String, last: String)

        public var description: String {
            switch self {
            case .notAVideo(let file): "\(file) isn't an MP4 or QuickTime video"
            case .noSources: "a video has at least one source"
            case .name(let name): "a video's name is letters, digits, - and _, not \"\(name)\""
            case .size(let file, let last): "\(file) and \(last) aren't one video: their pictures aren't the same size"
            case .length(let file, let last): "\(file) and \(last) aren't one video: one is longer"
            }
        }
    }

    /// A video from its files, all of the same picture, the one a page should rather load first: a browser plays the
    /// first it can. The last is the one everything plays: what a browser that can't play the others falls back on, and
    /// what every other output draws.
    public init(name: String, sources: [Source]) throws(Failure) {
        guard namesAFile(name) else { throw .name(name) }
        guard let last = sources.last else { throw .noSources }
        for other in sources.dropLast() {
            guard other.width == last.width, other.height == last.height else {
                throw .size(other.name, last: last.name)
            }
            guard abs(other.length.seconds - last.length.seconds) <= 0.1 else {
                throw .length(other.name, last: last.name)
            }
        }
        (self.name, container, pixels, length, hasSound, source) = (
            name, last.container, (last.width, last.height), last.length, last.hasSound, last.file
        )
        preferred = Array(sources.dropLast())
    }
}
