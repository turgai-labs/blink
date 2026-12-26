/// Reading files' headers: numbers stored big- or little-endian, four-letter codes, and ISO media boxes, which MP4,
/// MOV, AVIF and HEIF are all made of. Never past the bytes there are.
enum Bytes {
    static func bigEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int? {
        guard index >= 0, index <= bytes.count - count else { return nil }
        return bytes[index..<(index + count)].reduce(0) { $0 << 8 | Int($1) }
    }

    static func littleEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int? {
        guard index >= 0, index <= bytes.count - count else { return nil }
        return bytes[index..<(index + count)].reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    static func text(_ bytes: [UInt8], at index: Int) -> String? {
        guard index >= 0, index <= bytes.count - 4 else { return nil }
        return String(decoding: bytes[index..<(index + 4)], as: UTF8.self)
    }

    static func hexadecimal(_ byte: UInt8) -> String {
        let digits = Array("0123456789abcdef")
        return String([digits[Int(byte >> 4)], digits[Int(byte & 15)]])
    }

    /// The boxes one after another in a stretch of an ISO media file, as AVIF, HEIF and MP4 keep everything: each its
    /// size, its type, then what it holds. Some come after a header of the box they're in; none when it's shorter.
    static func boxes(_ bytes: [UInt8], in range: Range<Int>, after header: Int = 0)
        -> [(type: String, content: Range<Int>)]
    {
        var found: [(type: String, content: Range<Int>)] = []
        var index = range.lowerBound + header
        while index + 8 <= range.upperBound {
            guard let size = bigEndian(bytes, at: index, count: 4), let type = text(bytes, at: index + 4) else { break }
            var header = 8
            var length = size
            if size == 1 {
                // A size too big for 32 bits follows in 64.
                guard let large = bigEndian(bytes, at: index + 8, count: 8) else { break }
                (header, length) = (16, large)
            } else if size == 0 {
                length = range.upperBound - index
            }
            guard length >= header, length <= range.upperBound - index else { break }
            found.append((type, (index + header)..<(index + length)))
            index += length
        }
        return found
    }

    /// What an MP4's or QuickTime's movie box says: how long it lasts, its duration in its timescale's units, and each
    /// track's kind, `vide` or `soun`, with its boxes.
    static func movie(_ bytes: [UInt8])
        -> (length: Length, tracks: [(handler: String, boxes: [(type: String, content: Range<Int>)])])?
    {
        guard let moov = boxes(bytes, in: 0..<bytes.count).first(where: { $0.type == "moov" }) else { return nil }
        let inMovie = boxes(bytes, in: moov.content)
        guard let mvhd = inMovie.first(where: { $0.type == "mvhd" }) else { return nil }
        let start = mvhd.content.lowerBound
        guard start < bytes.count else { return nil }
        let wide = bytes[start] == 1
        guard let timescale = bigEndian(bytes, at: start + (wide ? 20 : 12), count: 4), timescale > 0,
            let duration = bigEndian(bytes, at: start + (wide ? 24 : 16), count: wide ? 8 : 4),
            let length = Length(Duration.seconds(duration) / timescale)
        else { return nil }
        let tracks = inMovie.filter { $0.type == "trak" }.compactMap {
            trak -> (handler: String, boxes: [(type: String, content: Range<Int>)])? in
            let inTrack = boxes(bytes, in: trak.content)
            guard let mdia = inTrack.first(where: { $0.type == "mdia" }),
                let hdlr = boxes(bytes, in: mdia.content).first(where: { $0.type == "hdlr" }),
                let handler = text(bytes, at: hdlr.content.lowerBound + 8)
            else { return nil }
            return (handler, inTrack)
        }
        return (length, tracks)
    }
}
