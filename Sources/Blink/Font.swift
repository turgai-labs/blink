/// A typeface at a size and weight. Renderers draw text, and measure it, with their own engines.
public struct Font: Hashable {
    /// Which typeface a font is in.
    public enum Face: Hashable {
        /// The platform's own, whichever platform a renderer draws on.
        case system
        /// A font file of our own, drawn the same by every output.
        case typeface(Typeface)
    }

    /// How heavy the strokes are, from 1 (thinnest) to 1000; 400 is regular, 700 bold. A variable typeface draws any
    /// weight between; one that isn't draws the weight it has.
    public struct Weight: Hashable, Comparable, ExpressibleByIntegerLiteral {
        public let value: Double

        /// A weight, with anything outside 1...1000 brought to its nearest end.
        public init(clamping value: Double) { self.value = value.isFinite ? min(1000, max(1, value)) : 400 }
        public init(integerLiteral value: Int) {
            precondition((1...1000).contains(value), "a weight is between 1 and 1000")
            self.value = Double(value)
        }

        public static var thin: Self { Weight(clamping: 100) }
        public static var light: Self { Weight(clamping: 300) }
        public static var regular: Self { Weight(clamping: 400) }
        public static var medium: Self { Weight(clamping: 500) }
        public static var semibold: Self { Weight(clamping: 600) }
        public static var bold: Self { Weight(clamping: 700) }
        public static var heavy: Self { Weight(clamping: 800) }
        public static var black: Self { Weight(clamping: 900) }

        public static func < (a: Weight, b: Weight) -> Bool { a.value < b.value }
    }

    public let face: Face
    public let size: Distance
    public let weight: Weight

    private init(face: Face, size: Distance, weight: Weight) {
        (self.face, self.size, self.weight) = (face, size, weight)
    }

    /// The platform's own typeface, as SwiftUI's `Font.system(size:weight:)`.
    public static func system(size: Distance, weight: Weight = .regular) -> Font {
        Font(face: .system, size: size, weight: weight)
    }
    /// A typeface of our own, regular unless a weight is given, as SwiftUI's `Font.custom(_:size:)`.
    public static func custom(_ typeface: Typeface, size: Distance) -> Font {
        Font(face: .typeface(typeface), size: size, weight: .regular)
    }
    /// The same font at another weight, as SwiftUI's `Font.weight(_:)`.
    public func weight(_ weight: Weight) -> Font { Font(face: face, size: size, weight: weight) }

    public func scaled(_ scale: Scale) -> Font { Font(face: face, size: size.scaled(scale), weight: weight) }
}

/// A font of our own, under a name we give it, and where its file is: the file's bytes, which every output can draw
/// with and carry, or the address of the file, for a page that loads it. Nothing else reads inside the file.
public struct Typeface: Hashable {
    /// How a file's outlines are stored.
    public enum Format: Hashable {
        /// TrueType outlines: a `.ttf`.
        case trueType
        /// PostScript (CFF) outlines: an `.otf`.
        case openType
    }

    /// Where a typeface's file is.
    public enum Source: Hashable {
        /// The file itself.
        case file(Format, bytes: [UInt8])
        /// The file's address, as a page would write it: only outputs shown in a browser can draw with it.
        case url(String)
    }

    /// The name renderers know it by, such as `Geist`.
    public let name: String
    public let source: Source

    /// A typeface from its file, if the bytes begin as a TrueType or OpenType font does and the name can name a font
    /// family.
    public init?(name: String, bytes: [UInt8]) {
        guard Self.names(name), bytes.count > 4 else { return nil }
        let format: Format
        switch Array(bytes.prefix(4)) {
        case [0x00, 0x01, 0x00, 0x00], [0x74, 0x72, 0x75, 0x65]: format = .trueType  // 1.0, or Apple's "true"
        case [0x4F, 0x54, 0x54, 0x4F]: format = .openType  // "OTTO"
        default: return nil
        }
        (self.name, source) = (name, .file(format, bytes: bytes))
    }

    /// A typeface a page loads from an address, if the name can name a font family and the address can be written
    /// in a page: no spaces, quotes, backslashes or angle brackets.
    public init?(name: String, url: String) {
        guard Self.names(name), !url.isEmpty, !url.contains(where: { $0.isWhitespace || "\"'\\<>".contains($0) })
        else { return nil }
        (self.name, source) = (name, .url(url))
    }

    private static func names(_ name: String) -> Bool {
        !name.isEmpty && !name.contains(where: { "\"'\\;{}<>&".contains($0) })
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}
