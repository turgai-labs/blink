/// Reading files' headers: numbers stored big- or little-endian, four-letter codes, and ISO media boxes, which MP4,
/// MOV, AVIF and HEIF are all made of. Never past the bytes there are.
enum Bytes {
    static func bigEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int? {
        guard index >= 0, index + count <= bytes.count else { return nil }
        return bytes[index..<(index + count)].reduce(0) { $0 << 8 | Int($1) }
    }

    static func littleEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int? {
        guard index >= 0, index + count <= bytes.count else { return nil }
        return bytes[index..<(index + count)].reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    static func text(_ bytes: [UInt8], at index: Int) -> String? {
        guard index >= 0, index + 4 <= bytes.count else { return nil }
        return String(decoding: bytes[index..<(index + 4)], as: UTF8.self)
    }

    /// The boxes one after another in a stretch of an ISO media file, as AVIF, HEIF and MP4 keep everything: each its
    /// size, its type, then what it holds.
    static func boxes(_ bytes: [UInt8], in range: Range<Int>) -> [(type: String, content: Range<Int>)] {
        var found: [(type: String, content: Range<Int>)] = []
        var index = range.lowerBound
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
            guard length >= header, index + length <= range.upperBound else { break }
            found.append((type, (index + header)..<(index + length)))
            index += length
        }
        return found
    }
}
