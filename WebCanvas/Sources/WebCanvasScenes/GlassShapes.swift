public import Blink

/// Glass in shapes other than boxes: big bold words of clear glass over stripes, a regular star over the sky, and two
/// circles under one glass, to check each output bends glass at any edge alike, and glass over a group as one.
public struct GlassShapes {
    public let typeface: Typeface
    public let horizon: ImageAsset

    public init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

    static var star: String { "M12 2l2.9 6.2 6.8.7-5.1 4.6 1.5 6.7L12 16.8l-6.1 3.4 1.5-6.7-5.1-4.6 6.8-.7z" }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: .seconds(2), background: Color(sRGB: 0x09151e)) {
            Image(horizon).size(Size(width: 1280, height: 720), contentMode: .fill).at(Point(x: 640, y: 360))
            Stack(.horizontal, spacing: 0) {
                for index in 0..<32 {
                    Rectangle().size(Size(width: 40, height: 260)).fill(index % 2 == 0 ? Glassy.red : Glassy.blue)
                }
            }
            .at(Point(x: 640, y: 520))
            Text("GLASS").font(.custom(typeface, size: 200).weight(.black)).color(.white).glass(.clear)
                .at(Point(x: 640, y: 520))
            Path(Self.star, in: Size(width: 24, height: 24)).size(Size(width: 260, height: 260)).fill(.white)
                .glass(.regular).at(Point(x: 1040, y: 180))
            // Two circles under one glass: it covers what both do, as one.
            Stack(.layered) {
                Rectangle().size(Size(width: 290, height: 180)).fill(Color(sRGB: 0xffffff).with(alpha: 0))
                Circle().size(Size(width: 180, height: 180)).fill(.white).at(Point(x: 90, y: 90))
                Circle().size(Size(width: 180, height: 180)).fill(.white).at(Point(x: 200, y: 90))
            }
            .glass(.clear).at(Point(x: 300, y: 190))
        }
    }
}
