// For Foundation's URL, which a typeface or a picture may be given by.
#if canImport(Foundation)
    import struct Foundation.URL
#endif

/// How values are written in SVG and CSS: plain numbers, sRGB hex colours, escaped text. Standard library only, so it
/// works the same on every platform.
enum Format {
    /// A number with at most `decimals` decimals, and none it doesn't need.
    static func number(_ value: Double, decimals: Int = 2) -> String {
        var text: [UInt8] = []
        write(value, decimals: decimals, to: &text)
        return String(decoding: text, as: UTF8.self)
    }

    /// The same, written after the text already there: a path has thousands, and a string for each would cost more
    /// than working them out.
    private static func write(_ value: Double, decimals: Int = 2, to text: inout [UInt8]) {
        var unit = 1
        for _ in 0..<decimals { unit *= 10 }
        let scaled = (value * Double(unit)).rounded()
        guard scaled.isFinite, Swift.abs(scaled) < 9e15, scaled != 0 else { return text.append(UInt8(ascii: "0")) }
        if scaled < 0 { text.append(UInt8(ascii: "-")) }
        var (left, places) = (Int(Swift.abs(scaled)), decimals)
        while places > 0, left % 10 == 0 { (left, places) = (left / 10, places - 1) }
        // Its digits, the last first: at least one before the point.
        var (digits, count) = (InlineArray<20, UInt8>(repeating: 0), 0)
        while left > 0 || count <= places {
            digits[count] = UInt8(ascii: "0") + UInt8(left % 10)
            (left, count) = (left / 10, count + 1)
        }
        for index in (0..<count).reversed() {
            text.append(digits[index])
            if index == places, places > 0 { text.append(UInt8(ascii: ".")) }
        }
    }

    static func point(_ point: Point) -> String { Self.point(point, decimals: 2) }
    static func point(_ point: Point, decimals: Int) -> String {
        number(point.x, decimals: decimals) + "," + number(point.y, decimals: decimals)
    }

    /// A path as SVG's path data, every point absolute.
    static func path(_ path: Layer.Path) -> String {
        var text: [UInt8] = []
        text.reserveCapacity((path.segments.count + 1) * 40)
        func add(_ command: Unicode.Scalar, _ points: Point...) {
            if !text.isEmpty { text.append(UInt8(ascii: " ")) }
            text.append(UInt8(ascii: command))
            for point in points {
                text.append(UInt8(ascii: " "))
                write(point.x, to: &text)
                text.append(UInt8(ascii: ","))
                write(point.y, to: &text)
            }
        }
        add("M", path.start)
        for segment in path.segments {
            switch segment {
            case .move(let to): add("M", to)
            case .line(let to): add("L", to)
            case .quadratic(let control, let to): add("Q", control, to)
            case .cubic(let control1, let control2, let to): add("C", control1, control2, to)
            case .close: add("Z")
            }
        }
        return String(decoding: text, as: UTF8.self)
    }

    static func spline(_ curve: Bezier) -> String {
        [curve.x1, curve.y1, curve.x2, curve.y2].map { number($0, decimals: 3) }.joined(separator: " ")
    }

    /// What stands in ids for the drawing's own name until it's all written: its name is made from what's in it, so
    /// drawings on one page never take each other's definitions, and the same drawing is always written the same.
    /// A character XML has no way to hold, so nothing else is taken for it.
    static let drawingName = "\u{1}"
    static func hash(_ text: String) -> String {
        String(
            text.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 36)
    }

    /// An id for an element's definition, from its identity: every character not a letter or digit spelled out, so
    /// two identities never share one.
    static func id(_ kind: String, _ identity: Identity) -> String {
        kind + "-" + drawingName + "-"
            + identity.description.unicodeScalars.map {
                ($0.properties.isAlphabetic && $0.isASCII) || ("0"..."9").contains($0)
                    ? String($0) : "_\(String($0.value, radix: 16))_"
            }.joined()
    }

    /// A colour in Display P3, as CSS writes it: browsers that show P3 show it exactly. Chromium draws a colour
    /// that animates in sRGB; one that doesn't change stays P3.
    static func color(_ color: Blink.Color) -> String {
        let channels = [color.red, color.green, color.blue].map { number($0, decimals: 4) }.joined(separator: " ")
        return "color(display-p3 \(channels)"
            + (color.alpha.value < 1 ? " / \(number(color.alpha.value, decimals: 4)))" : ")")
    }

    /// A typeface for the drawing, every weight a variable file has: its file embedded, or its address for the
    /// page to load it from. An embedded file has only the glyphs the drawing's text is set with, where that's known.
    static func fontFace(_ face: Typeface, used: Composition.Glyphs) -> String {
        let source =
            switch face.source {
            case .file(.trueType, let whole):
                "url(data:font/ttf;base64,\(base64(Self.cut(whole, to: used)))) format(\"truetype\")"
            case .file(.openType, let bytes): "url(data:font/otf;base64,\(base64(bytes))) format(\"opentype\")"
            case .url(let url): "url(\"\(escaped(url.absoluteString))\")"
            }
        return "@font-face{font-family:\"\(face.name)\";font-weight:1 1000;src:\(source)}"
    }

    /// A TrueType file with only the glyphs used; all of it when which they are isn't known, or it can't be read.
    private static func cut(_ whole: [UInt8], to used: Composition.Glyphs) -> [UInt8] {
        guard used.isKnown, let file = TypefaceCut(whole) else { return whole }
        // Each character's own glyph, and whichever layout chose: what a browser draws them with.
        let own = Set(used.characters.compactMap { file.glyph(for: $0) })
        // Set a character at a time, each by its own glyph, the drawing needs nothing that joins or kerns them.
        return file.keeping(own.union(used.chosen), plain: used.isApart && used.chosen.isSubset(of: own))
    }

    /// What a drawing refers to a picture by: its file as a data URL, or its address.
    static func reference(_ asset: ImageAsset) -> String {
        let kind =
            switch asset.format {
            case .png: "image/png"
            case .jpeg: "image/jpeg"
            case .webP: "image/webp"
            case .avif: "image/avif"
            }
        return reference(asset.source, kind: kind)
    }
    static func reference(_ asset: VideoAsset) -> String {
        reference(asset.source, kind: kind(of: asset.container))
    }
    static func kind(of container: VideoAsset.Container) -> String {
        switch container {
        case .mp4: "video/mp4"
        case .quickTime: "video/quicktime"
        }
    }
    static func reference(_ source: FileSource, kind: String) -> String {
        switch source {
        case .file(let bytes): "data:\(kind);base64,\(base64(bytes))"
        case .url(let url): escaped(url.absoluteString)
        }
    }

    /// Bytes as base64, as a data URL holds them.
    static func base64(_ bytes: [UInt8]) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
        var text: [UInt8] = []
        text.reserveCapacity((bytes.count + 2) / 3 * 4)
        for index in stride(from: 0, to: bytes.count, by: 3) {
            let held = min(3, bytes.count - index)
            var value = 0
            for offset in 0..<held { value |= Int(bytes[index + offset]) << (16 - 8 * offset) }
            for position in 0..<4 {
                text.append(position <= held ? alphabet[value >> (18 - 6 * position) & 63] : UInt8(ascii: "="))
            }
        }
        return String(decoding: text, as: UTF8.self)
    }

    static func escaped(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
    }
}
