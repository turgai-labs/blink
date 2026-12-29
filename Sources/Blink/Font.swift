/// A typeface at a size and weight. Renderers draw text, and measure it, with their own engines.
public struct Font: Hashable, Sendable {
    /// Which typeface a font is in.
    public enum Face: Hashable, Sendable {
        /// The platform's own, whichever platform a renderer draws on.
        case system
        /// A font file of our own, drawn the same by every output.
        case typeface(Typeface)
    }

    /// How heavy the strokes are, from 1 (thinnest) to 1000; 400 is regular, 700 bold. A variable typeface draws any
    /// weight between; one that isn't draws the weight it has.
    public struct Weight: Hashable, Comparable, ExpressibleByIntegerLiteral, Sendable {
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
    /// The room added between its characters, or taken from between them, as a fraction of its size: 0 is as the
    /// typeface has it. Measured in the size, as CSS's `em` is, it holds for the font at any size.
    public let tracking: Double

    private init(face: Face, size: Distance, weight: Weight, tracking: Double = 0) {
        (self.face, self.size, self.weight, self.tracking) = (face, size, weight, tracking)
    }

    /// The platform's own typeface, as SwiftUI's `Font.system(size:weight:)`.
    public static func system(size: Distance, weight: Weight = .regular) -> Font {
        Font(face: .system, size: size, weight: weight)
    }
    /// A typeface of our own, regular unless a weight is given, as SwiftUI's `Font.custom(_:size:)`.
    public static func custom(_ typeface: Typeface, size: Distance) -> Font {
        Font(face: .typeface(typeface), size: size, weight: .regular)
    }
    /// The same font so many times as big: its weight and the room between its characters with it.
    public func scaled(by factor: Double) -> Font {
        Font(
            face: face, size: Distance(clamping: size.points * (factor.isFinite ? max(0, factor) : 1)), weight: weight,
            tracking: tracking)
    }
    /// The same font at another weight, as SwiftUI's `Font.weight(_:)`.
    public func weight(_ weight: Weight) -> Font { Font(face: face, size: size, weight: weight, tracking: tracking) }
    /// The same font set tighter, below 0, or looser, above it, by a fraction of its size, as CSS's `letter-spacing` in
    /// `em`: big letters want less room between them, small capitals more. One that isn't a number adds none.
    public func tracking(_ tracking: Double) -> Font {
        Font(face: face, size: size, weight: weight, tracking: tracking.isFinite ? tracking : 0)
    }
}

/// A font of our own, under a name we give it, and where its file is: the file's bytes, which every output can draw
/// with and carry, or the address of the file, for a page that loads it. Nothing else reads inside the file.
public struct Typeface: Hashable, Sendable {
    /// How a file's outlines are stored.
    public enum Format: Hashable, Sendable {
        /// TrueType outlines: a `.ttf`.
        case trueType
        /// PostScript (CFF) outlines: an `.otf`.
        case openType
    }

    /// Where a typeface's file is.
    public enum Source: Hashable, Sendable {
        /// The file itself.
        case file(Format, bytes: [UInt8])
        /// The file's address: only outputs shown in a browser can draw with it.
        indirect case url(URL)
    }

    /// The name renderers know it by, such as `Geist`.
    public let name: String
    public let source: Source

    /// A typeface from its file, if the bytes begin as a TrueType or OpenType font does and the name can name a font
    /// family.
    public init(name: String, bytes: [UInt8]) throws(AssetFailure) {
        self.name = try Self.family(name)
        let notAFont = AssetFailure.file(name, isNot: "a TrueType or OpenType font")
        guard bytes.count > 4 else { throw notAFont }
        let format: Format
        switch Array(bytes.prefix(4)) {
        case [0x00, 0x01, 0x00, 0x00], [0x74, 0x72, 0x75, 0x65]: format = .trueType  // 1.0, or Apple's "true"
        case [0x4F, 0x54, 0x54, 0x4F]: format = .openType  // "OTTO"
        default: throw notAFont
        }
        source = .file(format, bytes: bytes)
    }

    /// A typeface whose file was read and checked where it was built: what `BlinkResources` writes, and nothing else
    /// may, as nothing here checks again.
    @_spi(Resources) public init(checked name: String, _ format: Format, bytes: [UInt8]) {
        (self.name, source) = (name, .file(format, bytes: bytes))
    }

    /// A typeface a page loads from an address, if the name can name a font family.
    public init(name: String, url: URL) throws(AssetFailure) {
        self.name = try Self.family(name)
        source = .url(url)
    }

    /// A name that can name a font family.
    private static func family(_ name: String) throws(AssetFailure) -> String {
        guard !name.isEmpty, !name.contains(where: { "\"'\\;{}<>&".contains($0) }) else {
            throw .name(name, allowed: "anything but quotes, \\, ;, {, }, <, > and &")
        }
        return name
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}
