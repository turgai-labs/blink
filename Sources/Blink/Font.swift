/// A typeface at a size and weight. Renderers draw text, and measure it, with their own engines.
public struct Font: Sendable, Hashable {
    /// Which typeface a font is in.
    public enum Face: Sendable, Hashable {
        /// The platform's own, whichever platform a renderer draws on.
        case system
        /// A font file of our own, drawn the same by every output.
        case typeface(Typeface)
    }

    /// How heavy the strokes are, from 1 (thinnest) to 1000; 400 is regular, 700 bold. A variable typeface draws any
    /// weight between; one that isn't draws the weight it has.
    public struct Weight: Sendable, Hashable, Comparable, ExpressibleByIntegerLiteral {
        public let value: Double

        /// A weight, with anything outside 1...1000 brought to its nearest end.
        public init(clamping value: Double) { self.value = value.isFinite ? min(1000, max(1, value)) : 400 }
        public init(integerLiteral value: Int) {
            precondition((1...1000).contains(value), "a weight is between 1 and 1000")
            self.value = Double(value)
        }

        public static let thin = Weight(clamping: 100)
        public static let light = Weight(clamping: 300)
        public static let regular = Weight(clamping: 400)
        public static let medium = Weight(clamping: 500)
        public static let semibold = Weight(clamping: 600)
        public static let bold = Weight(clamping: 700)
        public static let heavy = Weight(clamping: 800)
        public static let black = Weight(clamping: 900)

        public static func < (a: Weight, b: Weight) -> Bool { a.value < b.value }
    }

    public let face: Face
    public let size: Distance
    public let weight: Weight

    /// The platform's own typeface.
    public init(size: Distance, weight: Weight = .regular) { (face, self.size, self.weight) = (.system, size, weight) }
    /// A typeface of our own.
    public init(_ typeface: Typeface, size: Distance, weight: Weight = .regular) {
        (face, self.size, self.weight) = (.typeface(typeface), size, weight)
    }
    private init(face: Face, size: Distance, weight: Weight) {
        (self.face, self.size, self.weight) = (face, size, weight)
    }

    public func scaled(_ scale: Scale) -> Font { Font(face: face, size: size.scaled(scale), weight: weight) }
}

/// A font file of our own, under a name we give it. Renderers draw with the file itself; nothing else reads inside it.
public struct Typeface: Sendable, Hashable {
    /// How the file's outlines are stored.
    public enum Format: Sendable, Hashable {
        /// TrueType outlines: a `.ttf`.
        case trueType
        /// PostScript (CFF) outlines: an `.otf`.
        case openType
    }

    /// The name renderers know it by, such as `Geist`.
    public let name: String
    public let format: Format
    public let bytes: [UInt8]

    /// A typeface, if the bytes begin as a TrueType or OpenType font does and the name can name a font family.
    public init?(name: String, bytes: [UInt8]) {
        guard !name.isEmpty, !name.contains(where: { "\"'\\;{}<>&".contains($0) }), bytes.count > 4 else { return nil }
        switch Array(bytes.prefix(4)) {
        case [0x00, 0x01, 0x00, 0x00], [0x74, 0x72, 0x75, 0x65]: format = .trueType  // 1.0, or Apple's "true"
        case [0x4F, 0x54, 0x54, 0x4F]: format = .openType  // "OTTO"
        default: return nil
        }
        (self.name, self.bytes) = (name, bytes)
    }

    public static func == (a: Typeface, b: Typeface) -> Bool { a.name == b.name && a.bytes == b.bytes }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(bytes.count)
    }
}
