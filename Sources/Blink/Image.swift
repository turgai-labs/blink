/// A picture file, PNG, JPEG, WebP or AVIF, to draw in scenes: the name outputs know it by, its format and size, and
/// where the file is, as Rive's runtime and Lottie keep images as assets. Like a `Typeface`, it's made once, outside
/// any scene, and fails there when it isn't a picture.
public struct ImageAsset: Hashable {
    public enum Format: Hashable {
        case png, jpeg, webP, avif
    }

    /// Letters, digits, `-` and `_`: what a page can name it by.
    public let name: String
    public let format: Format
    /// How many pixels across and down it is.
    public let pixels: (width: Int, height: Int)
    public let source: FileSource

    /// An image from its file, if the bytes are a picture in one of the formats whose size its header gives, and
    /// the name is letters, digits, `-` and `_`.
    public init?(name: String, bytes: [UInt8]) {
        guard namesAFile(name), let (format, pixels) = Format.read(bytes), pixels.width > 0, pixels.height > 0 else {
            return nil
        }
        (self.name, self.format, self.pixels, source) = (name, format, pixels, .file(bytes: bytes))
    }

    /// An image a page loads from an address, with what its file's header says written down, as Lottie's assets
    /// carry their width and height: layout doesn't wait for the file. The format and size are the file's own,
    /// read from it where the page is built.
    public init?(name: String, url: URL, format: Format, pixels: (width: Int, height: Int)) {
        guard namesAFile(name), pixels.width > 0, pixels.height > 0 else { return nil }
        (self.name, self.format, self.pixels, source) = (name, format, pixels, .url(url))
    }

    public static func == (a: ImageAsset, b: ImageAsset) -> Bool { a.name == b.name && a.source == b.source }
    public func hash(into hasher: inout Hasher) { hasher.combine(name) }
}

/// How a picture is fitted into a size of another shape, as SwiftUI's `ContentMode`.
public enum ContentMode: Hashable {
    /// Whole, as big as fits inside: what's left over is empty.
    case fit
    /// Filling all of it, as small as covers it: what's past it shows unless it's clipped.
    case fill
}

extension ContentMode {
    /// Where a picture of so many pixels is drawn in a size: fitted or filled, in the middle.
    func place(_ pixels: (width: Int, height: Int), in size: Size) -> (origin: Point, size: Size) {
        let (width, height) = (Double(pixels.width), Double(pixels.height))
        let ratios = (size.width.points / width, size.height.points / height)
        let scale =
            switch self {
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
    public var drawn: (origin: Point, size: Size) { contentMode.place(asset.pixels, in: size) }
}
