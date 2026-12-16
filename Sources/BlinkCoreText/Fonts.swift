#if canImport(CoreText)
    @_exported public import BlinkLayout
    public import CoreText
    internal import Foundation
    internal import Synchronization

    extension Measure {
        /// Text as Core Text lays it out to draw it: the width of its line, kerning and ligatures included, and the
        /// height of a line, ascent, descent and leading.
        public static let coreText = Measure { text in
            let font = text.font.coreText
            let attributed = CFAttributedStringCreate(
                nil, text.string as CFString, [kCTFontAttributeName: font] as CFDictionary)
            let width =
                attributed.map {
                    CTLineGetTypographicBounds(CTLineCreateWithAttributedString($0), nil, nil, nil)
                } ?? 0
            return Size(
                Distance(clamping: width),
                Distance(clamping: CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)))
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
                    return Font(size: size, weight: weight).coreText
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

    /// Core Text's own reading of each typeface's file, made once: SwiftUI asks for its font every frame. A shared box,
    /// because the platform's font objects are what it holds.
    enum Typefaces {
        private static let loaded = Mutex<[Typeface: CGFont]>([:])

        /// The typeface as Core Text reads it; none when the file begins like a font but isn't one it can read.
        static func graphicsFont(_ typeface: Typeface) -> CGFont? {
            loaded.withLock { fonts in
                if let font = fonts[typeface] { return font }
                guard let font = CGDataProvider(data: Data(typeface.bytes) as CFData).flatMap(CGFont.init) else {
                    return nil
                }
                fonts[typeface] = font
                return font
            }
        }
    }
#endif
