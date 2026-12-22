/// What colour each point of a shape is: one colour, a gradient, or a picture. Whether it's the shape's inside or its
/// edge that's painted is its coat's `stroke`.
public enum Paint {
    case color(Animated<Color>)
    /// A gradient whose ends are points of the frame the shape is in.
    case gradient(LinearGradient)
    case picture(PicturePaint)

    /// The one colour it is; a gradient and a picture have none.
    public var color: Animated<Color>? {
        switch self {
        case .color(let color): color
        case .gradient, .picture: nil
        }
    }
    /// The same paint in another colour; a gradient or a picture as it is.
    public func colored(_ color: Animated<Color>) -> Paint {
        switch self {
        case .color: .color(color)
        case .gradient, .picture: self
        }
    }
}

/// A picture to paint with, in the middle of the frame it's given: covering it, or fitted into it with nothing painted
/// past its edges. An image is one picture; a video is another at each moment of the time of what it paints.
public struct PicturePaint {
    public enum Source: Hashable {
        case image(ImageAsset)
        case video(VideoAsset)
    }

    public let source: Source
    public let contentMode: ContentMode

    /// How many pixels across and down it is.
    public var pixels: (width: Int, height: Int) {
        switch source {
        case .image(let asset): asset.pixels
        case .video(let asset): asset.pixels
        }
    }

    /// Where it is in a frame this big, and how big.
    public func place(in frame: Size) -> (origin: Point, size: Size) { contentMode.place(pixels, in: frame) }
}

/// A file with a picture in it, to draw with `Image` or `Video` or paint any shape with: an `ImageAsset` or a
/// `VideoAsset`.
public protocol PictureAsset {
    /// Written by Blink.
    var _picture: PicturePaint.Source { get }
}

extension ImageAsset: PictureAsset { public var _picture: PicturePaint.Source { .image(self) } }
extension VideoAsset: PictureAsset { public var _picture: PicturePaint.Source { .video(self) } }

extension Paint {
    static func picture(_ asset: some PictureAsset, _ contentMode: ContentMode) -> Paint {
        .picture(PicturePaint(source: asset._picture, contentMode: contentMode))
    }
}
