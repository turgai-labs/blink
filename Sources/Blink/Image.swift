/// A picture file, PNG, JPEG, WebP or AVIF, to draw in scenes: the name outputs know it by, its format and size, and
/// where the file is, as Rive's runtime and Lottie keep images as assets. Like a `Typeface`, it's made once, outside
/// any scene, and fails there when it isn't a picture.
public struct ImageAsset: Hashable, Sendable {
    public enum Format: Hashable, Sendable {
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
    public init(name: String, bytes: [UInt8]) throws(AssetFailure) {
        self.name = try fileName(name)
        guard let (format, pixels) = Format.read(bytes), pixels.width > 0, pixels.height > 0 else {
            throw .file(name, isNot: "a PNG, JPEG, WebP or AVIF picture")
        }
        (self.format, self.pixels, source) = (format, pixels, .file(bytes: bytes))
    }

    /// An image a page loads from an address, with what its file's header says written down, as Lottie's assets
    /// carry their width and height: layout doesn't wait for the file. The format and size are the file's own,
    /// read from it where the page is built.
    public init(name: String, url: URL, format: Format, pixels: (width: Int, height: Int)) throws(AssetFailure) {
        self.name = try fileName(name)
        guard pixels.width > 0, pixels.height > 0 else { throw .noPixels(name) }
        (self.format, self.pixels, source) = (format, pixels, .url(url))
    }

    /// An image whose file was read and checked where it was built: what `BlinkResources` writes, and nothing else
    /// may, as nothing here checks again.
    @_spi(Resources) public init(
        checked name: String, _ format: Format, pixels: (width: Int, height: Int), bytes: [UInt8]
    ) { (self.name, self.format, self.pixels, source) = (name, format, pixels, .file(bytes: bytes)) }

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

/// A picture: a rectangle painted with one, at a point per pixel, or filling the frame it's in, or in a size of its own,
/// fitted into it unless it's to fill it.
public struct Image: Drawable {
    public let asset: ImageAsset
    let size: Size?
    let contentMode: ContentMode

    public init(_ asset: ImageAsset) { self.init(asset, size: nil, .fit) }
    private init(_ asset: ImageAsset, size: Size?, _ contentMode: ContentMode) {
        (self.asset, self.size, self.contentMode) = (asset, size, contentMode)
    }

    public var _drawn: Drawn { .picture(asset, pixels: asset.pixels, size: size, contentMode) }

    /// Drawn in a size of its own, its picture fitted into it or filling it, cut at its edges.
    public func size(_ size: Size, contentMode: ContentMode = .fit) -> Image { Image(asset, size: size, contentMode) }
}

extension Drawn {
    /// A rectangle painted with a picture, a point per pixel unless it has a size of its own.
    static func picture(
        _ asset: some PictureAsset, pixels: (width: Int, height: Int), size: Size?, _ contentMode: ContentMode
    ) -> Drawn {
        let natural = Size(
            width: Distance(clamping: Double(pixels.width)), height: Distance(clamping: Double(pixels.height)))
        return Drawn(
            outline: Rectangle()._outline, coats: [.init(.picture(asset, contentMode))],
            size: size.map { .extent(.constant(Extent($0))) } ?? .ideal(natural))
    }
}
