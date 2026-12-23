extension VideoAsset {
    /// The same video in another file, compressed another way, for a page to load instead when the browser can play it:
    /// what one of several `<source>`s is to a `<video>`.
    public struct Alternative: Hashable {
        public let url: URL
        public let container: Container
        /// How its picture is compressed, as pages write codecs (RFC 6381), such as `av01.0.05M.08`: what a browser
        /// knows by, before loading it, whether it can play it.
        public let codec: String
        let pixels: Pixels
        let length: Length

        struct Pixels: Hashable { let width, height: Int }

        /// An alternative a page loads from an address, from its file, read where the page is built: the page only links
        /// to it. None if it isn't an MP4 or QuickTime file with a picture in H.264, HEVC or AV1.
        public init?(bytes: [UInt8], url: URL) {
            guard let header = VideoAsset.read(bytes), let codec = Self.codec(bytes) else { return nil }
            (self.url, self.codec, container, length) = (url, codec, header.container, header.length)
            pixels = Pixels(width: header.pixels.width, height: header.pixels.height)
        }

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

    /// The same video with other files a page can load instead, the one it should rather load first: a browser plays the
    /// first it can, and this video's own file when it can't play any. Every other output plays this video's own. None
    /// if one isn't the same size or, to a tenth of a second, as long.
    public func alternatives(_ alternatives: [Alternative]) -> VideoAsset? {
        let same = alternatives.allSatisfy {
            $0.pixels.width == pixels.width && $0.pixels.height == pixels.height
                && abs($0.length.seconds - length.seconds) <= 0.1
        }
        guard same else { return nil }
        var video = self
        video.alternatives = alternatives
        return video
    }
}
