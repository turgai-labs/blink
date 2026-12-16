#if canImport(CoreText)
    public import CoreText
    internal import Foundation

    extension Font {
        /// The system typeface at this size and weight, as Core Text draws it on Apple platforms.
        public var coreText: CTFont {
            let base =
                CTFontCreateUIFontForLanguage(.system, size.points, nil)
                ?? CTFontCreateWithName("Helvetica" as CFString, size.points, nil)
            let traits = [kCTFontWeightTrait: weightTrait] as CFDictionary
            let descriptor = CTFontDescriptorCreateCopyWithAttributes(
                CTFontCopyFontDescriptor(base), [kCTFontTraitsAttribute: traits] as CFDictionary)
            return CTFontCreateWithFontDescriptor(descriptor, size.points, nil)
        }

        /// How wide a line of text is in this font, kerning included.
        public func width(of string: String) -> Distance {
            let attributed = CFAttributedStringCreate(
                nil, string as CFString, [kCTFontAttributeName: coreText] as CFDictionary)
            guard let attributed else { return .zero }
            return Distance(
                clamping: CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attributed), nil, nil, nil))
        }

        /// The height of a line: ascent, descent and leading.
        public var lineHeight: Distance {
            Distance(clamping: CTFontGetAscent(coreText) + CTFontGetDescent(coreText) + CTFontGetLeading(coreText))
        }

        private var weightTrait: Double {
            switch weight {
            case .regular: 0
            case .medium: 0.23
            case .semibold: 0.3
            case .bold: 0.4
            case .heavy: 0.56
            }
        }
    }
#endif
