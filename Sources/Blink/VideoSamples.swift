extension VideoAsset {
    /// A video file's picture, unpacked: where each compressed frame is in the file, when it shows and whether it
    /// can be decoded on its own, with what its decoder is set up with. What an output that decodes frames itself
    /// reads, as a browser's `VideoDecoder` does; AVFoundation reads files by itself. In ISO's and AVFoundation's
    /// word, each frame as stored is a sample.
    public struct Samples {
        /// How the picture is compressed.
        public enum Codec: Hashable {
            /// H.264, with its decoder configuration record, the file's `avcC`.
            case h264(configuration: [UInt8])

            /// Its name as pages and streams write codecs (RFC 6381), such as `avc1.640020`: the record's profile,
            /// its constraints and its level, in hexadecimal.
            public var name: String {
                switch self {
                case .h264(let configuration):
                    "avc1." + configuration[1...3].map(Self.hexadecimal).joined()
                }
            }

            /// What a decoder is set up with before the first sample.
            public var configuration: [UInt8] {
                switch self {
                case .h264(let configuration): configuration
                }
            }

            private static func hexadecimal(_ byte: UInt8) -> String {
                let digits = Array("0123456789abcdef")
                return String([digits[Int(byte >> 4)], digits[Int(byte & 15)]])
            }
        }

        /// A compressed frame.
        public struct Sample: Hashable {
            /// Where it is in the file.
            public let bytes: Range<Int>
            /// When it shows, in the clip's own time.
            public let time: Moment
            /// When it shows, in the clip's units: what it's found by.
            let units: Int
            /// Whether it decodes on its own: any other needs every sample from the one before it that does.
            public let isSync: Bool
        }

        public let codec: Codec
        /// How many units to a second the clip counts its time in.
        public let timescale: Int
        /// How many pixels the frames are stored with, before the track turns or scales them.
        public let coded: (width: Int, height: Int)
        /// Every sample in the order a decoder takes them, which isn't always the order they show in. Never empty,
        /// and the first decodes on its own.
        public let samples: [Sample]
        /// The samples' places in `samples`, in the order they show.
        private let shown: [Int]

        /// The picture of a video file, if it keeps every sample's place in one table, as MP4 and QuickTime files
        /// do unless they're made of fragments, and its codec is one Blink unpacks.
        public init?(_ bytes: [UInt8]) {
            guard let read = Self.read(bytes), let first = read.samples.first, first.isSync else { return nil }
            (codec, timescale, coded, samples) = (read.codec, read.timescale, read.coded, read.samples)
            let samples = read.samples
            shown = samples.indices.sorted { (samples[$0].units, $0) < (samples[$1].units, $1) }
        }

        /// The place in `samples` of the one showing at a moment of the clip, to the nearest of the clip's units: the
        /// last to start at or before it. Before the first, the first; past the last, the last.
        public func index(at moment: Moment) -> Int {
            let units = moment.units(perSecond: timescale)
            var (low, high) = (0, shown.count - 1)
            while low < high {
                let middle = (low + high + 1) / 2
                if samples[shown[middle]].units <= units { low = middle } else { high = middle - 1 }
            }
            return shown[low]
        }

        /// The place of the sample decoding starts from to reach another: the last at or before it that decodes on
        /// its own.
        public func syncIndex(for index: Int) -> Int {
            samples[...index].lastIndex { $0.isSync } ?? 0
        }

        private static func read(_ bytes: [UInt8])
            -> (codec: Codec, timescale: Int, coded: (width: Int, height: Int), samples: [Sample])?
        {
            let top = Bytes.boxes(bytes, in: 0..<bytes.count)
            guard let moov = top.first(where: { $0.type == "moov" }) else { return nil }
            for trak in Bytes.boxes(bytes, in: moov.content) where trak.type == "trak" {
                let inTrack = Bytes.boxes(bytes, in: trak.content)
                guard let mdia = inTrack.first(where: { $0.type == "mdia" }) else { continue }
                let inMedia = Bytes.boxes(bytes, in: mdia.content)
                guard let hdlr = inMedia.first(where: { $0.type == "hdlr" }),
                    Bytes.text(bytes, at: hdlr.content.lowerBound + 8) == "vide"
                else { continue }
                // The first picture track is the video's, as for its size.
                guard let mdhd = inMedia.first(where: { $0.type == "mdhd" }),
                    let timescale = Bytes.bigEndian(
                        bytes, at: mdhd.content.lowerBound + (bytes[mdhd.content.lowerBound] == 1 ? 20 : 12), count: 4),
                    timescale > 0,
                    let minf = inMedia.first(where: { $0.type == "minf" }),
                    let stbl = Bytes.boxes(bytes, in: minf.content).first(where: { $0.type == "stbl" })
                else { return nil }
                let table = Bytes.boxes(bytes, in: stbl.content)
                func box(_ type: String) -> Range<Int>? { table.first { $0.type == type }?.content }
                guard let stsd = box("stsd"), let description = Self.description(bytes, stsd),
                    let ranges = Self.ranges(
                        bytes, sizes: box("stsz"), inChunks: box("stsc"), at: box("stco"), box("co64")),
                    !ranges.isEmpty,
                    let decoded = Self.runs(bytes, box("stts"), count: ranges.count, signed: false)
                else { return nil }
                // When each shows: when it's decoded, later by its own offset, from where the track's edit starts.
                var offsets = [Int](repeating: 0, count: ranges.count)
                if let ctts = box("ctts") {
                    guard let read = Self.runs(bytes, ctts, count: ranges.count, signed: true) else { return nil }
                    offsets = read
                }
                // Without a list of those that decode on their own, every one does.
                var sync: Set<Int>? = nil
                if let stss = box("stss") {
                    guard let numbers = Self.numbers(bytes, stss) else { return nil }
                    sync = Set(numbers)
                }
                let start = Self.editStart(bytes, inTrack)
                var (samples, clock): ([Sample], Int) = ([], 0)
                for (index, range) in ranges.enumerated() {
                    let ticks = clock + offsets[index] - start
                    samples.append(
                        Sample(
                            bytes: range, time: Moment(sinceStart: .seconds(max(0, ticks)) / timescale),
                            units: max(0, ticks),
                            isSync: sync?.contains(index + 1) ?? true))
                    clock += decoded[index]
                }
                return (description.codec, timescale, description.coded, samples)
            }
            return nil
        }

        /// The first sample description's codec and stored size: a picture's description is 78 bytes of its own,
        /// then boxes, one of them the decoder's configuration.
        private static func description(_ bytes: [UInt8], _ stsd: Range<Int>)
            -> (codec: Codec, coded: (width: Int, height: Int))?
        {
            guard let entry = Bytes.boxes(bytes, in: (stsd.lowerBound + 8)..<stsd.upperBound).first,
                entry.type == "avc1", entry.content.count > 78,
                let width = Bytes.bigEndian(bytes, at: entry.content.lowerBound + 24, count: 2),
                let height = Bytes.bigEndian(bytes, at: entry.content.lowerBound + 26, count: 2),
                let avcC = Bytes.boxes(bytes, in: (entry.content.lowerBound + 78)..<entry.content.upperBound).first(
                    where: { $0.type == "avcC" }), avcC.content.count >= 7
            else { return nil }
            return (.h264(configuration: Array(bytes[avcC.content])), (width, height))
        }

        /// Where each sample is: samples lie one after another in chunks, a table says how many each chunk holds
        /// from some chunk on, another where each chunk starts, a third each sample's size.
        private static func ranges(
            _ bytes: [UInt8], sizes stsz: Range<Int>?, inChunks stsc: Range<Int>?, at stco: Range<Int>?,
            _ co64: Range<Int>?
        ) -> [Range<Int>]? {
            guard let stsz, let stsc, let same = Bytes.bigEndian(bytes, at: stsz.lowerBound + 4, count: 4),
                let count = Bytes.bigEndian(bytes, at: stsz.lowerBound + 8, count: 4),
                same > 0 || stsz.count >= 12 + count * 4,
                let perChunk = table(bytes, stsc, fields: 3),
                let chunks = stco.flatMap({ table(bytes, $0, fields: 1) })
                    ?? co64.flatMap({ table(bytes, $0, fields: 1, width: 8) })
            else { return nil }
            var ranges: [Range<Int>] = []
            ranges.reserveCapacity(count)
            var run = 0
            for (chunk, start) in chunks.enumerated() {
                // The run a chunk is in is the last to start at or before it; chunks count from one.
                while run + 1 < perChunk.count, perChunk[run + 1][0] <= chunk + 1 { run += 1 }
                guard run < perChunk.count else { return nil }
                var offset = start[0]
                for _ in 0..<perChunk[run][1] where ranges.count < count {
                    guard
                        let size = same > 0
                            ? same : Bytes.bigEndian(bytes, at: stsz.lowerBound + 12 + ranges.count * 4, count: 4),
                        offset + size <= bytes.count
                    else { return nil }
                    ranges.append(offset..<(offset + size))
                    offset += size
                }
            }
            return ranges.count == count ? ranges : nil
        }

        /// A value for each sample from a table of runs, each so many samples with one value: how long each lasts,
        /// or how much later than decoded each shows, which newer files may write below zero.
        private static func runs(_ bytes: [UInt8], _ box: Range<Int>?, count: Int, signed: Bool) -> [Int]? {
            guard let box, let runs = table(bytes, box, fields: 2) else { return nil }
            var values: [Int] = []
            values.reserveCapacity(count)
            for run in runs {
                let value = signed ? Int(Int32(truncatingIfNeeded: run[1])) : run[1]
                values.append(contentsOf: repeatElement(value, count: min(run[0], count - values.count)))
            }
            return values.count == count ? values : nil
        }

        private static func numbers(_ bytes: [UInt8], _ box: Range<Int>) -> [Int]? {
            table(bytes, box, fields: 1)?.map { $0[0] }
        }

        /// A full box's rows: after its version and flags, how many rows, then each row's fields.
        private static func table(_ bytes: [UInt8], _ box: Range<Int>, fields: Int, width: Int = 4) -> [[Int]]? {
            guard let count = Bytes.bigEndian(bytes, at: box.lowerBound + 4, count: 4),
                box.count >= 8 + count * fields * width
            else { return nil }
            return (0..<count).map { row in
                (0..<fields).map { field in
                    // In range, as the box's length was checked.
                    Bytes.bigEndian(bytes, at: box.lowerBound + 8 + (row * fields + field) * width, count: width) ?? 0
                }
            }
        }

        /// Where in the track's own time its showing starts: the media time of its first edit that shows anything,
        /// which files with frames out of order use to start at zero. None, it starts at the track's start.
        private static func editStart(_ bytes: [UInt8], _ inTrack: [(type: String, content: Range<Int>)]) -> Int {
            guard let edts = inTrack.first(where: { $0.type == "edts" }),
                let elst = Bytes.boxes(bytes, in: edts.content).first(where: { $0.type == "elst" })?.content,
                let count = Bytes.bigEndian(bytes, at: elst.lowerBound + 4, count: 4)
            else { return 0 }
            let wide = bytes[elst.lowerBound] == 1
            for edit in 0..<count {
                let at = elst.lowerBound + 8 + edit * (wide ? 20 : 12) + (wide ? 8 : 4)
                guard let raw = Bytes.bigEndian(bytes, at: at, count: wide ? 8 : 4) else { return 0 }
                // An edit that shows nothing is written as minus one.
                let time = wide ? raw : Int(Int32(truncatingIfNeeded: raw))
                if time >= 0 { return time }
            }
            return 0
        }
    }
}
