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

    /// A PNG's size: its signature, then its header chunk's width and height.
    private static func png(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        guard bytes.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), Bytes.text(bytes, at: 12) == "IHDR",
            let width = Bytes.bigEndian(bytes, at: 16, count: 4), let height = Bytes.bigEndian(bytes, at: 20, count: 4)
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
            guard let length = Bytes.bigEndian(bytes, at: index + 2, count: 2), length >= 2 else { return nil }
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                guard let height = Bytes.bigEndian(bytes, at: index + 5, count: 2),
                    let width = Bytes.bigEndian(bytes, at: index + 7, count: 2)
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
        guard Bytes.text(bytes, at: 0) == "RIFF", Bytes.text(bytes, at: 8) == "WEBP" else { return nil }
        switch Bytes.text(bytes, at: 12) {
        case "VP8 ":
            // A key frame's start code, then 14 bits of width and of height.
            guard bytes.count >= 30, bytes[23] == 0x9D, bytes[24] == 0x01, bytes[25] == 0x2A,
                let width = Bytes.littleEndian(bytes, at: 26, count: 2),
                let height = Bytes.littleEndian(bytes, at: 28, count: 2)
            else { return nil }
            return (width & 0x3FFF, height & 0x3FFF)
        case "VP8L":
            // A signature byte, then 14 bits of width less one and 14 of height less one.
            guard bytes.count >= 25, bytes[20] == 0x2F, let packed = Bytes.littleEndian(bytes, at: 21, count: 4) else {
                return nil
            }
            return ((packed & 0x3FFF) + 1, ((packed >> 14) & 0x3FFF) + 1)
        case "VP8X":
            // The canvas: 24 bits of width less one, then of height less one.
            guard let width = Bytes.littleEndian(bytes, at: 24, count: 3),
                let height = Bytes.littleEndian(bytes, at: 27, count: 3)
            else { return nil }
            return (width + 1, height + 1)
        default: return nil
        }
    }

    /// An AVIF's size, as its boxes give it: the primary item's spatial extent (`ispe`), found through the properties
    /// associated with it, turned a quarter or three quarters when the item is rotated so (`irot`).
    private static func avif(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        let top = Bytes.boxes(bytes, in: 0..<bytes.count)
        guard let ftyp = top.first(where: { $0.type == "ftyp" }),
            stride(from: ftyp.content.lowerBound, to: ftyp.content.upperBound, by: 4).contains(where: {
                ["avif", "avis"].contains(Bytes.text(bytes, at: $0))
            }),
            let meta = top.first(where: { $0.type == "meta" })
        else { return nil }
        // meta is a full box: its version and flags come before its boxes.
        let inMeta = Bytes.boxes(bytes, in: meta.content, after: 4)
        guard let pitm = inMeta.first(where: { $0.type == "pitm" }),
            let iprp = inMeta.first(where: { $0.type == "iprp" })
        else { return nil }
        guard let pitmVersion = Bytes.bigEndian(bytes, at: pitm.content.lowerBound, count: 1),
            let primary = Bytes.bigEndian(bytes, at: pitm.content.lowerBound + 4, count: pitmVersion == 0 ? 2 : 4)
        else {
            return nil
        }
        let inIprp = Bytes.boxes(bytes, in: iprp.content)
        guard let ipco = inIprp.first(where: { $0.type == "ipco" }) else { return nil }
        let properties = Bytes.boxes(bytes, in: ipco.content)
        // Which properties, by their place in ipco from 1, each item has.
        var associated: [Int] = []
        for ipma in inIprp where ipma.type == "ipma" {
            let start = ipma.content.lowerBound
            guard let version = Bytes.bigEndian(bytes, at: start, count: 1),
                let flags = Bytes.bigEndian(bytes, at: start + 1, count: 3),
                var count = Bytes.bigEndian(bytes, at: start + 4, count: 4)
            else { return nil }
            let wide = flags & 1 == 1
            var index = start + 8
            while count > 0 {
                guard let item = Bytes.bigEndian(bytes, at: index, count: version < 1 ? 2 : 4) else { return nil }
                index += version < 1 ? 2 : 4
                guard let associations = Bytes.bigEndian(bytes, at: index, count: 1) else { return nil }
                index += 1
                for _ in 0..<associations {
                    guard let entry = Bytes.bigEndian(bytes, at: index, count: wide ? 2 : 1) else { return nil }
                    index += wide ? 2 : 1
                    if item == primary { associated.append(entry & (wide ? 0x7FFF : 0x7F)) }
                }
                count -= 1
            }
        }
        let own = associated.compactMap { $0 >= 1 && $0 <= properties.count ? properties[$0 - 1] : nil }
        guard let ispe = own.first(where: { $0.type == "ispe" }),
            let width = Bytes.bigEndian(bytes, at: ispe.content.lowerBound + 4, count: 4),
            let height = Bytes.bigEndian(bytes, at: ispe.content.lowerBound + 8, count: 4)
        else { return nil }
        let turns = own.first { $0.type == "irot" }.flatMap {
            Bytes.bigEndian(bytes, at: $0.content.lowerBound, count: 1)
        }
        return (turns ?? 0) % 2 == 1 ? (height, width) : (width, height)
    }
}
