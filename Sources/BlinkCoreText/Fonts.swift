#if canImport(CoreText)
    @_exported public import BlinkLayout
    public import CoreText
    internal import Foundation
    internal import OSLog
    internal import Synchronization

    extension Measure {
        /// Text as Core Text lays it out to draw it: broken at each `\n`, and wrapped where Core Text's typesetter
        /// breaks a line that would be wider than the width given. Each line is as wide as Core Text draws it, kerning
        /// and ligatures included, without the spaces it broke at, and as high as a line of the font: ascent, descent
        /// and leading.
        public static var coreText: Measure {
            Measure { string, font, width in
                let font = font.coreText
                let height = Distance(
                    clamping: CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font))
                // Core Text sets a line's letters its ascent down from its top.
                let baseline = Distance(clamping: CTFontGetAscent(font))
                return string.split(separator: "\n", omittingEmptySubsequences: false).flatMap { paragraph in
                    lines(of: String(paragraph), in: font, width: width).map {
                        Line(
                            $0.string, size: Size(width: Distance(clamping: $0.width), height: height),
                            baseline: baseline, offsets: $0.offsets)
                    }
                }
            }
        }

        /// A paragraph's lines, as Core Text's typesetter breaks them to fit a width; one line when there's none.
        private static func lines(of paragraph: String, in font: CTFont, width: Distance?) -> [(
            string: String, width: Double, offsets: [Double]
        )] {
            let units = Array(paragraph.utf16)
            guard !units.isEmpty,
                let attributed = CFAttributedStringCreate(
                    nil, paragraph as CFString, [kCTFontAttributeName: font] as CFDictionary)
            else { return [("", 0, [0])] }
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            var lines: [(string: String, width: Double, offsets: [Double])] = []
            var start = 0
            while start < units.count {
                let suggested = width.map { CTTypesetterSuggestLineBreak(typesetter, start, $0.points) } ?? units.count
                // A word wider than the width still takes a line of its own.
                let count = min(max(1, suggested), units.count - start)
                let line = CTTypesetterCreateLine(typesetter, CFRange(location: start, length: count))
                var string = String(decoding: units[start..<start + count], as: UTF16.self)
                while string.last?.isWhitespace == true { string.removeLast() }
                let width = CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
                // Where Core Text sets each character, by where it starts among the line's UTF-16 units.
                var offsets = string.indices.map { index in
                    Double(
                        CTLineGetOffsetForStringIndex(
                            line, start + string.utf16.distance(from: string.startIndex, to: index), nil))
                }
                offsets.append(width)
                lines.append((string, width, offsets))
                start += count
            }
            return lines
        }
    }

    extension Font {
        /// The font as Core Text draws it: what video and SwiftUI draw with, and what measures text.
        public var coreText: CTFont {
            switch face {
            case .system:
                let base =
                    CTFontCreateUIFontForLanguage(.system, size.points, nil)
                    ?? CTFontCreateWithName("Helvetica" as CFString, size.points, nil)
                let traits = [kCTFontWeightTrait: Self.weightTrait(weight)] as CFDictionary
                let descriptor = CTFontDescriptorCreateCopyWithAttributes(
                    CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
                return CTFontCreateWithFontDescriptor(descriptor, size.points, nil)
            case .typeface(let typeface):
                // A file Core Text can't read draws in the system typeface rather than not at all.
                guard let graphics = Typefaces.graphicsFont(typeface) else {
                    return Font.system(size: size, weight: weight).coreText
                }
                let base = CTFontCreateWithGraphicsFont(graphics, size.points, nil, nil)
                // A variable typeface draws the weight asked for; one that isn't keeps its own.
                guard CTFontCopyVariationAxes(base) != nil else { return base }
                let weightAxis = 0x7767_6874  // 'wght'
                let variation = [kCTFontVariationAttribute: [weightAxis: weight.value]] as CFDictionary
                return CTFontCreateCopyWithAttributes(
                    base, size.points, nil, CTFontDescriptorCreateWithAttributes(variation))
            }
        }

        /// The system typeface's weight trait for a weight, which Core Text scales from -1 to 1.
        private static func weightTrait(_ weight: Weight) -> Double {
            let marks: [(weight: Double, trait: Double)] = [
                (1, -1), (100, -0.8), (200, -0.6), (300, -0.4), (400, 0), (500, 0.23), (600, 0.3), (700, 0.4),
                (800, 0.56), (900, 0.62), (1000, 0.7),
            ]
            let value = weight.value
            guard let upper = marks.firstIndex(where: { $0.weight >= value }), upper > 0 else { return marks[0].trait }
            let (a, b) = (marks[upper - 1], marks[upper])
            return a.trait + (b.trait - a.trait) * (value - a.weight) / (b.weight - a.weight)
        }
    }

    /// Core Text's own reading of each typeface's file, made once for the whole process: SwiftUI asks for its font every
    /// frame, and every renderer and layout draws with the same ones. Blink's one piece of shared state, behind a mutex.
    enum Typefaces {
        /// What identifies a typeface, as the cache keeps it: only values that are safe to share.
        private struct Key: Hashable {
            let name: String
            let bytes: [UInt8]
        }

        private static let loaded = Mutex<[Key: CGFont]>([:])

        /// The typeface as Core Text reads it, from its file or the file at its URL; none when that can't be read
        /// or begins like a font but isn't one Core Text can read, which is logged.
        static func graphicsFont(_ typeface: Typeface) -> CGFont? {
            let bytes: [UInt8]
            switch typeface.source {
            case .file(_, let file): bytes = file
            case .url(let url):
                do {
                    bytes = try Files.bytes(at: url)
                } catch {
                    Logger(subsystem: "Blink", category: "typefaces").error(
                        "\(typeface.name) couldn't be read from \(url.absoluteString): \(error)")
                    return nil
                }
            }
            let key = Key(name: typeface.name, bytes: bytes)
            return loaded.withLock { fonts in
                if let font = fonts[key] { return font }
                guard let font = CGDataProvider(data: Data(key.bytes) as CFData).flatMap(CGFont.init) else {
                    return nil
                }
                fonts[key] = font
                return font
            }
        }
    }
#endif
