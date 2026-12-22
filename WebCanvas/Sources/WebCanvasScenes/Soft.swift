public import Blink

/// Blink's effects, each a cell: a glow, a shadow under a group, a picture blurred, and text blurred more and more.
public struct Soft {
    public let typeface: Typeface
    public let horizon: ImageAsset

    public init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

    static var surface: Color { Color(sRGB: 0x112530) }
    static var ink: Color { Color(sRGB: 0xeef4f3) }
    static var blue: Color { Color(sRGB: 0x2864e8) }
    static var light: Color { Color(sRGB: 0x79a7ff) }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Stack(.horizontal, spacing: 40) {
                // A glow: a shadow with no offset, in a light colour.
                Circle().size(Size(width: 160, height: 160)).fill(Self.blue)
                    .shadow(color: Self.light.with(alpha: 0.8), radius: 22)
                // A shadow of a group, as one picture: the box and its text.
                Stack(.layered) {
                    RoundedRectangle(cornerRadius: 24).size(Size(width: 220, height: 120)).fill(Self.surface)
                    Text("Chip").font(.custom(typeface, size: 44).weight(.semibold)).color(Self.ink)
                }
                .shadow(color: Color.black.with(alpha: 0.7), radius: 12, x: 0, y: 14)
                Image(horizon).size(Size(width: 240, height: 160)).blur(radius: 6)
                Text("Soft").font(.custom(typeface, size: 72).weight(.bold)).color(Self.ink)
                    .blur(radius: Track<Distance>(0).hold(for: .milliseconds(500)).slowInOut(to: 8, over: .seconds(2)))
            }
            .at(Point(x: 640, y: 360))
        }
    }
}
