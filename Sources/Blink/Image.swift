/// A picture file, PNG or JPEG, to draw in scenes: its bytes, which every output embeds or decodes, and the name
/// outputs know it by, as Rive's runtime and Lottie keep images as assets. Like a `Typeface`, it's made once, outside
/// any scene, and fails there when its bytes aren't a picture.
public struct ImageAsset: Hashable {
    public enum Format: Hashable {
        case png, jpeg
    }

    /// Letters, digits, `-` and `_`: what a page can name it by.
    public let name: String
    public let format: Format
    public let bytes: [UInt8]
    /// How many pixels across and down it is, from its header.
    public let pixels: (width: Int, height: Int)

    /// An image, if the bytes are a PNG or JPEG whose size its header gives, and the name is letters, digits, `-` and
    /// `_`.
    public init?(name: String, bytes: [UInt8]) {
        guard !name.isEmpty,
            name.unicodeScalars.allSatisfy({
                $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0) || $0 == "-" || $0 == "_")
            })
        else { return nil }
        if let size = Self.pngSize(bytes) {
            (format, pixels) = (.png, size)
        } else if let size = Self.jpegSize(bytes) {
            (format, pixels) = (.jpeg, size)
        } else {
            return nil
        }
        guard pixels.width > 0, pixels.height > 0 else { return nil }
        (self.name, self.bytes) = (name, bytes)
    }

    public static func == (a: ImageAsset, b: ImageAsset) -> Bool { a.name == b.name && a.bytes == b.bytes }
    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(bytes.count)
    }

    private static func bigEndian(_ bytes: [UInt8], at index: Int, count: Int) -> Int {
        bytes[index..<(index + count)].reduce(0) { $0 << 8 | Int($1) }
    }

    /// A PNG's size: its signature, then its header chunk's width and height.
    private static func pngSize(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        guard bytes.count >= 24, Array(bytes[0..<8]) == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
            Array(bytes[12..<16]) == Array("IHDR".utf8)
        else { return nil }
        return (bigEndian(bytes, at: 16, count: 4), bigEndian(bytes, at: 20, count: 4))
    }

    /// A JPEG's size: from its first start-of-frame marker, found by walking its segments.
    private static func jpegSize(_ bytes: [UInt8]) -> (width: Int, height: Int)? {
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
        var index = 2
        while index + 9 < bytes.count {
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
            let length = bigEndian(bytes, at: index + 2, count: 2)
            let startsFrame = (0xC0...0xCF).contains(marker) && ![0xC4, 0xC8, 0xCC].contains(marker)
            if startsFrame {
                return (bigEndian(bytes, at: index + 7, count: 2), bigEndian(bytes, at: index + 5, count: 2))
            }
            guard length >= 2 else { return nil }
            index += 2 + length
        }
        return nil
    }
}

/// How a picture is fitted into a size of another shape, as SwiftUI's `ContentMode`.
public enum ContentMode: Hashable {
    /// Whole, as big as fits inside: what's left over is empty.
    case fit
    /// Filling all of it, as small as covers it: what's past it shows unless it's clipped.
    case fill
}

/// A picture, drawn as SwiftUI's `Image` draws one: at a point per pixel, or fitted into a size of its own, in the
/// middle.
public struct Image: Element {
    public let asset: ImageAsset
    /// The size it takes in layout.
    public private(set) var size: Size
    public private(set) var contentMode: ContentMode = .fit

    public init(_ asset: ImageAsset) {
        self.asset = asset
        size = Size(
            width: Distance(clamping: Double(asset.pixels.width)),
            height: Distance(clamping: Double(asset.pixels.height)))
    }

    public var body: Elements { Elements(_nodes) }
    public var _nodes: [Node] { [Node(.image(self))] }

    /// Drawn in a size of its own, its picture fitted into it or filling it.
    public func size(_ size: Size, contentMode: ContentMode = .fit) -> Image {
        var image = self
        (image.size, image.contentMode) = (size, contentMode)
        return image
    }

    /// Where its picture is drawn in its frame: the size it takes, fitted or filled, in the middle.
    public var drawn: (origin: Point, size: Size) {
        let (width, height) = (Double(asset.pixels.width), Double(asset.pixels.height))
        let ratios = (size.width.points / width, size.height.points / height)
        let scale =
            switch contentMode {
            case .fit: min(ratios.0, ratios.1)
            case .fill: max(ratios.0, ratios.1)
            }
        let drawn = Size(width: Distance(clamping: width * scale), height: Distance(clamping: height * scale))
        return (
            Point(x: (size.width.points - drawn.width.points) / 2, y: (size.height.points - drawn.height.points) / 2),
            drawn
        )
    }
}
