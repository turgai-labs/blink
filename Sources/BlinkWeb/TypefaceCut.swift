/// A TrueType file with only the glyphs a drawing uses: every glyph keeps its number, so nothing that refers to one
/// changes, and each one that isn't used is left with no outline, and none of how it changes with the typeface's
/// weight. Those two are most of a file. What says how wide a glyph is stays whole, so text is set the same.
///
/// A drawing whose text is set a character at a time, each drawn by its own glyph, needs none of the rules that join
/// and kern glyphs either, as the drawing says where each character is: for one that's `plain`, those go too.
struct TypefaceCut {
    private let bytes: [UInt8]
    private let tables: [(tag: [UInt8], range: Range<Int>)]
    private let glyphCount: Int
    private let glyf: Range<Int>
    /// Where each glyph's outline starts in `glyf`, and where the last one ends: one more than there are glyphs.
    private let starts: [Int]

    /// None for a file that isn't TrueType outlines, or isn't whole.
    init?(_ bytes: [UInt8]) {
        self.bytes = bytes
        guard bytes.count >= 12, [0x0001_0000, 0x7472_7565].contains(Self.long(bytes, 0)) else { return nil }
        let count = Self.short(bytes, 4)
        guard bytes.count >= 12 + 16 * count else { return nil }
        var tables: [(tag: [UInt8], range: Range<Int>)] = []
        for index in 0..<count {
            let record = 12 + 16 * index
            let (start, length) = (Self.long(bytes, record + 8), Self.long(bytes, record + 12))
            guard start + length <= bytes.count else { return nil }
            tables.append((Array(bytes[record..<(record + 4)]), start..<(start + length)))
        }
        self.tables = tables
        func table(_ tag: String) -> Range<Int>? { tables.first { $0.tag == Array(tag.utf8) }?.range }
        guard let head = table("head"), head.count >= 54, let maxp = table("maxp"), maxp.count >= 6,
            let loca = table("loca"), let glyf = table("glyf"), table("cmap") != nil
        else { return nil }
        (glyphCount, self.glyf) = (Self.short(bytes, maxp.lowerBound + 4), glyf)
        let isLong = Self.short(bytes, head.lowerBound + 50) == 1
        guard loca.count >= (glyphCount + 1) * (isLong ? 4 : 2) else { return nil }
        starts = (0...glyphCount).map {
            isLong ? Self.long(bytes, loca.lowerBound + 4 * $0) : 2 * Self.short(bytes, loca.lowerBound + 2 * $0)
        }
        guard starts.last! <= glyf.count, zip(starts, starts.dropFirst()).allSatisfy({ $0 <= $1 }) else { return nil }
    }

    private static func short(_ bytes: [UInt8], _ at: Int) -> Int { Int(bytes[at]) << 8 | Int(bytes[at + 1]) }
    private static func long(_ bytes: [UInt8], _ at: Int) -> Int { short(bytes, at) << 16 | short(bytes, at + 2) }
    private func short(_ at: Int) -> Int { Self.short(bytes, at) }
    private func long(_ at: Int) -> Int { Self.long(bytes, at) }
    private func table(_ tag: String) -> Range<Int>? { tables.first { $0.tag == Array(tag.utf8) }?.range }

    /// The glyph the file draws a character with on its own; none when it has none for it.
    func glyph(for character: Unicode.Scalar) -> Int? {
        guard let cmap = table("cmap") else { return nil }
        let code = Int(character.value)
        // Every map it has is asked, the widest first: one for all of Unicode, then one for its first 65,536.
        var maps: [(format: Int, at: Int)] = []
        for index in 0..<short(cmap.lowerBound + 2) {
            let at = cmap.lowerBound + long(cmap.lowerBound + 4 + 8 * index + 4)
            guard at + 4 <= cmap.upperBound else { continue }
            maps.append((short(at), at))
        }
        for map in maps.sorted(by: { $0.format > $1.format }) {
            let found: Int?
            switch map.format {
            case 12:
                found =
                    (0..<long(map.at + 12)).lazy.compactMap { group -> Int? in
                        let at = map.at + 16 + 12 * group
                        let (first, last) = (long(at), long(at + 4))
                        return first <= code && code <= last ? long(at + 8) + code - first : nil
                    }.first
            case 4 where code <= 0xFFFF:
                let segments = short(map.at + 6) / 2
                let (ends, firsts) = (map.at + 14, map.at + 16 + 2 * segments)
                let (deltas, offsets) = (firsts + 2 * segments, firsts + 4 * segments)
                found =
                    (0..<segments).lazy.compactMap { segment -> Int? in
                        guard code <= short(ends + 2 * segment), short(firsts + 2 * segment) <= code else { return nil }
                        let (delta, offset) = (short(deltas + 2 * segment), short(offsets + 2 * segment))
                        guard offset != 0 else { return (code + delta) & 0xFFFF }
                        let glyph = short(offsets + 2 * segment + offset + 2 * (code - short(firsts + 2 * segment)))
                        return glyph == 0 ? nil : (glyph + delta) & 0xFFFF
                    }.first
            default: found = nil
            }
            if let found, found != 0, found < glyphCount { return found }
        }
        return nil
    }

    /// The glyphs one is made of, when it's put together from others: an accented letter's letter and its accent.
    private func parts(of glyph: Int) -> [Int] {
        let (start, end) = (glyf.lowerBound + starts[glyph], glyf.lowerBound + starts[glyph + 1])
        // A glyph with fewer than no contours is made of others.
        guard end - start >= 10, short(start) >= 0x8000 else { return [] }
        var (parts, at): ([Int], Int) = ([], start + 10)
        while at + 4 <= end {
            let flags = short(at)
            parts.append(short(at + 2))
            at += 4 + (flags & 0x1 != 0 ? 4 : 2)
            at += flags & 0x8 != 0 ? 2 : flags & 0x40 != 0 ? 4 : flags & 0x80 != 0 ? 8 : 0
            guard flags & 0x20 != 0 else { break }
        }
        return parts.filter { $0 < glyphCount }
    }

    /// The file with only these glyphs drawn, and what they're made of; the one for a missing character always.
    func keeping(_ wanted: Set<Int>, plain: Bool) -> [UInt8] {
        var kept: Set<Int> = [0]
        var next = wanted.filter { $0 >= 0 && $0 < glyphCount }
        while let glyph = next.popFirst() {
            guard kept.insert(glyph).inserted || glyph == 0 else { continue }
            for part in parts(of: glyph) where !kept.contains(part) { next.insert(part) }
        }
        for part in parts(of: 0) { kept.insert(part) }

        // The outlines: each one kept, at a multiple of four bytes; and where each starts.
        var (outlines, places): ([UInt8], [UInt8]) = ([], [])
        for glyph in 0..<glyphCount {
            Self.add(outlines.count, to: &places)
            guard kept.contains(glyph) else { continue }
            outlines += bytes[(glyf.lowerBound + starts[glyph])..<(glyf.lowerBound + starts[glyph + 1])]
            while outlines.count % 4 != 0 { outlines.append(0) }
        }
        Self.add(outlines.count, to: &places)

        var made: [(tag: [UInt8], bytes: [UInt8])] = []
        // What only places and joins glyphs, which a plain drawing does itself; a signature of the whole file, which
        // this no longer is.
        let dropped = (plain ? ["GPOS", "GSUB", "kern"] : []) + ["DSIG"]
        for table in tables where !dropped.contains(where: { Array($0.utf8) == table.tag }) {
            var own = Array(bytes[table.range])
            switch String(decoding: table.tag, as: UTF8.self) {
            case "glyf": own = outlines
            case "loca": own = places
            case "head":
                // Where outlines start is written in four bytes each; what the whole file adds up to, once it's made.
                (own[50], own[51]) = (0, 1)
                own.replaceSubrange(8..<12, with: [0, 0, 0, 0])
            case "post" where own.count >= 32:
                // Without the glyphs' names, which nothing draws with.
                own = [0, 3, 0, 0] + own[4..<32]
            case "gvar": own = variations(keeping: kept) ?? own
            default: break
            }
            made.append((table.tag, own))
        }
        return Self.file(of: made.sorted { $0.tag.lexicographicallyPrecedes($1.tag) }, as: Array(bytes[0..<4]))
    }

    /// How each glyph changes with the typeface's axes, for the kept ones alone; none for a table that isn't whole.
    private func variations(keeping kept: Set<Int>) -> [UInt8]? {
        guard let gvar = table("gvar"), gvar.count >= 20 else { return nil }
        let at = gvar.lowerBound
        let (axes, shared, count) = (short(at + 4), short(at + 6), short(at + 12))
        let isLong = short(at + 14) & 1 == 1
        let (tuples, data) = (at + long(at + 8), at + long(at + 16))
        guard count == glyphCount, gvar.count >= 20 + (count + 1) * (isLong ? 4 : 2),
            tuples + 2 * axes * shared <= gvar.upperBound
        else { return nil }
        let starts = (0...count).map { isLong ? long(at + 20 + 4 * $0) : 2 * short(at + 20 + 2 * $0) }
        guard data + starts.last! <= gvar.upperBound else { return nil }
        var (changes, places): ([UInt8], [UInt8]) = ([], [])
        for glyph in 0..<count {
            Self.add(changes.count, to: &places)
            guard kept.contains(glyph) else { continue }
            changes += bytes[(data + starts[glyph])..<(data + starts[glyph + 1])]
            while changes.count % 4 != 0 { changes.append(0) }
        }
        Self.add(changes.count, to: &places)
        let sharedTuples = Array(bytes[tuples..<(tuples + 2 * axes * shared)])
        var made = Array(bytes[at..<(at + 8)])
        Self.add(20 + places.count, to: &made)
        made += bytes[(at + 12)..<(at + 14)]
        // Where each glyph's changes start is written in four bytes each.
        made += [bytes[at + 14], bytes[at + 15] | 1]
        Self.add(20 + places.count + sharedTuples.count, to: &made)
        return made + places + sharedTuples + changes
    }

    private static func add(_ value: Int, to bytes: inout [UInt8]) {
        bytes += [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }

    /// What a table's bytes add up to, four at a time, as a font file checks itself.
    private static func sum(_ bytes: [UInt8]) -> UInt32 {
        var (sum, at): (UInt32, Int) = (0, 0)
        while at < bytes.count {
            var word: UInt32 = 0
            for index in 0..<4 { word = word << 8 | (at + index < bytes.count ? UInt32(bytes[at + index]) : 0) }
            sum &+= word
            at += 4
        }
        return sum
    }

    /// A font file of tables, in the order given: its directory, then each table at a multiple of four bytes.
    private static func file(of tables: [(tag: [UInt8], bytes: [UInt8])], as kind: [UInt8]) -> [UInt8] {
        var most = 1
        while most * 2 <= tables.count { most *= 2 }
        var selector = 0
        while 1 << (selector + 1) <= tables.count { selector += 1 }
        var file = kind
        for value in [tables.count, most * 16, selector, tables.count * 16 - most * 16] {
            file += [UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
        }
        var (at, body, head): (Int, [UInt8], Int?) = (12 + 16 * tables.count, [], nil)
        for table in tables {
            if table.tag == Array("head".utf8) { head = at }
            file += table.tag
            add(Int(sum(table.bytes)), to: &file)
            add(at, to: &file)
            add(table.bytes.count, to: &file)
            body += table.bytes
            while body.count % 4 != 0 { body.append(0) }
            at = 12 + 16 * tables.count + body.count
        }
        file += body
        if let head {
            let whole = 0xB1B0_AFBA &- sum(file)
            file.replaceSubrange((head + 8)..<(head + 12), with: [24, 16, 8, 0].map { UInt8(whole >> $0 & 0xFF) })
        }
        return file
    }
}

extension Composition {
    /// What a scene sets in a typeface: its characters, the glyphs layout chose to draw them with, and whether each
    /// character is set on its own.
    struct Glyphs {
        var characters: Set<Unicode.Scalar> = []
        var chosen: Set<Int> = []
        var isApart = true
        /// Whether the engine that measured it said which glyphs it drew all of it with: where it didn't, which
        /// glyphs a drawing needs isn't known.
        var isKnown = true

        /// A character of it that's drawn, the same one every time: none when it sets nothing that is.
        var drawn: Unicode.Scalar? {
            characters.filter { !$0.properties.isWhitespace }.min { $0.value < $1.value }
        }
    }

    /// What the scene sets in a typeface of its own.
    func glyphs(of face: Typeface) -> Glyphs {
        var used = Glyphs()
        visitLayers { layer in
            var texts: [Layer.Text] = []
            if case .text(let text) = layer.content { texts.append(text) }
            if let said = layer.says { texts.append(said) }
            for text in texts {
                guard case .typeface(face) = text.font.face else { continue }
                used.characters.formUnion(text.string.unicodeScalars)
                for line in text.lines {
                    if line.glyphs.isEmpty, line.string.contains(where: { !$0.isWhitespace }) { used.isKnown = false }
                    used.chosen.formUnion(line.glyphs.map(\.shape.id))
                    if line.starts.count != line.string.count { used.isApart = false }
                }
            }
        }
        return used
    }
}
