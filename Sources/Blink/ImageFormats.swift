/// Picture files' headers, read only as far as their format and size: core decodes no pictures, each output does.
extension ImageAsset.Format {
    /// The format of a picture file and how many pixels it is, when its header says.
    static func read(_ bytes: [UInt8]) -> (format: Self, pixels: (width: Int, height: Int))? {
        if let size = png(bytes) { return (.png, size) }
        if let size = jpeg(bytes) { return (.jpeg, size) }
        if let size = webP(bytes) { return (.webP, size) }
        if let size = avif(bytes) { return (.avif, size) }
        return nil
    }

    private static func bigEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int? {
        guard index >= 0, index + count <= bytes.count else { return nil }
        return bytes[index..<(index + count)].reduce(0) { $0 << 8 | Int($1) }
    }

    private static func littleEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int? {
        guard index >= 0, index + count <= bytes.count else { return nil }
        return bytes[index..<(index + count)].reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    private static func text(_ bytes: [UInt8], at index: Int) -> String? {
        guard index >= 0, index + 4 <= bytes.count else { return nil }
        return String(decoding: bytes[index..<(index + 4)], as: UTF8.self)
    }

    /// A PNG's size: its signature, then its header chunk's width and height.
    private static func png(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        guard bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), text(bytes, at: 12) == "IHDR",
            let width = bigEndian(bytes, at: 16, count: 4), let height = bigEndian(bytes, at: 20, count: 4)
        else { return nil }
        return (width, height)
    }

    /// A JPEG's size: from its first start-of-frame marker, found by walking its segments.
    private static func jpeg(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        guard bytes.starts(with: [0xFF, 0xD8]) else { return nil }
        var index = 2
        while index + 1 < bytes.count {
            guard bytes[index] == 0xFF else { return nil }
            let marker = bytes[index + 1]
            // Fill bytes, and markers that stand alone, with no length.
            if marker == 0xFF {
                index += 1
                continue
            }
            if marker == 0x01 || (0xD0...0xD7).contains(marker) {
                index += 2
                continue
            }
            guard let length = bigEndian(bytes, at: index + 2, count: 2), length >= 2 else { return nil }
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                guard let height = bigEndian(bytes, at: index + 5, count: 2),
                    let width = bigEndian(bytes, at: index + 7, count: 2)
                else { return nil }
                return (width, height)
            }
            index += 2 + length
        }
        return nil
    }

    /// A WebP's size, from its first chunk: lossy (`VP8 `), lossless (`VP8L`), or extended (`VP8X`), each of which
    /// keeps it in its own way.
    private static func webP(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        guard text(bytes, at: 0) == "RIFF", text(bytes, at: 8) == "WEBP" else { return nil }
        switch text(bytes, at: 12) {
        case "VP8 ":
            // A key frame's start code, then 14 bits of width and of height.
            guard bytes.count >= 30, bytes[23] == 0x9D, bytes[24] == 0x01, bytes[25] == 0x2A,
                let width = littleEndian(bytes, at: 26, count: 2), let height = littleEndian(bytes, at: 28, count: 2)
            else { return nil }
            return (width & 0x3FFF, height & 0x3FFF)
        case "VP8L":
            // A signature byte, then 14 bits of width less one and 14 of height less one.
            guard bytes.count >= 25, bytes[20] == 0x2F, let packed = littleEndian(bytes, at: 21, count: 4) else {
                return nil
            }
            return ((packed & 0x3FFF) + 1, ((packed >> 14) & 0x3FFF) + 1)
        case "VP8X":
            // The canvas: 24 bits of width less one, then of height less one.
            guard let width = littleEndian(bytes, at: 24, count: 3), let height = littleEndian(bytes, at: 27, count: 3)
            else { return nil }
            return (width + 1, height + 1)
        default: return nil
        }
    }

    /// An AVIF's size, as its boxes give it: the primary item's spatial extent (`ispe`), found through the properties
    /// associated with it, turned a quarter or three quarters when the item is rotated so (`irot`).
    private static func avif(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        let top = boxes(bytes, in: 0..<bytes.count)
        guard let ftyp = top.first(where: { $0.type == "ftyp" }),
            stride(from: ftyp.content.lowerBound, to: ftyp.content.upperBound, by: 4).contains(where: {
                ["avif", "avis"].contains(text(bytes, at: $0))
            }),
            let meta = top.first(where: { $0.type == "meta" })
        else { return nil }
        // meta is a full box: its version and flags come before its boxes.
        let inMeta = boxes(bytes, in: (meta.content.lowerBound + 4)..<meta.content.upperBound)
        guard let pitm = inMeta.first(where: { $0.type == "pitm" }),
            let iprp = inMeta.first(where: { $0.type == "iprp" })
        else { return nil }
        let pitmVersion = bytes[pitm.content.lowerBound]
        guard let primary = bigEndian(bytes, at: pitm.content.lowerBound + 4, count: pitmVersion == 0 ? 2 : 4) else {
            return nil
        }
        let inIprp = boxes(bytes, in: iprp.content)
        guard let ipco = inIprp.first(where: { $0.type == "ipco" }) else { return nil }
        let properties = boxes(bytes, in: ipco.content)
        // Which properties, by their place in ipco from 1, each item has.
        var associated: [Int] = []
        for ipma in inIprp where ipma.type == "ipma" {
            let start = ipma.content.lowerBound
            let (version, wide) = (bytes[start], bytes[start + 3] & 1 == 1)
            guard var count = bigEndian(bytes, at: start + 4, count: 4) else { return nil }
            var index = start + 8
            while count > 0 {
                guard let item = bigEndian(bytes, at: index, count: version < 1 ? 2 : 4) else { return nil }
                index += version < 1 ? 2 : 4
                guard let associations = bigEndian(bytes, at: index, count: 1) else { return nil }
                index += 1
                for _ in 0..<associations {
                    guard let entry = bigEndian(bytes, at: index, count: wide ? 2 : 1) else { return nil }
                    index += wide ? 2 : 1
                    if item == primary { associated.append(entry & (wide ? 0x7FFF : 0x7F)) }
                }
                count -= 1
            }
        }
        let own = associated.compactMap { $0 >= 1 && $0 <= properties.count ? properties[$0 - 1] : nil }
        guard let ispe = own.first(where: { $0.type == "ispe" }),
            let width = bigEndian(bytes, at: ispe.content.lowerBound + 4, count: 4),
            let height = bigEndian(bytes, at: ispe.content.lowerBound + 8, count: 4)
        else { return nil }
        let quarterTurns = own.first(where: { $0.type == "irot" }).map { Int(bytes[$0.content.lowerBound] & 3) } ?? 0
        return quarterTurns % 2 == 1 ? (height, width) : (width, height)
    }

    /// The boxes one after another in a stretch of an ISO media file, as AVIF, HEIF and MP4 keep everything: each its
    /// size, its type, then what it holds.
    private static func boxes(_ bytes: [UInt8], in range: Range<Int>) -> [(type: String, content: Range<Int>)] {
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
