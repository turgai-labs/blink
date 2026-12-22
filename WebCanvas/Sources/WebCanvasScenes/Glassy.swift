public import Blink

/// Glass over a picture: a clear circle bending stripes at its rim, a regular capsule over words, and a big regular
/// panel over the sky, as Apple's Liquid Glass is drawn; the circle moves across the stripes.
public struct Glassy {
    public let typeface: Typeface
    public let horizon: ImageAsset

    public init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

    static var red: Color { Color(sRGB: 0xff3b30) }
    static var blue: Color { Color(sRGB: 0x0a84ff) }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Image(horizon).size(Size(width: 1280, height: 720), contentMode: .fill).at(Point(x: 640, y: 360))
            Stack(.horizontal, spacing: 0) {
                for index in 0..<16 {
                    Rectangle().size(Size(width: 40, height: 260)).fill(index % 2 == 0 ? Self.red : Self.blue)
                }
            }
            .at(Point(x: 960, y: 520))
            Text("behind the glass").font(.custom(typeface, size: 44).weight(.bold)).color(.white)
                .at(Point(x: 330, y: 560))
            Circle().size(Size(width: 200, height: 200)).glass(.clear)
                .at(Track(Point(x: 820, y: 520)).slowInOut(to: Point(x: 1100, y: 520), over: .seconds(3)))
            RoundedRectangle(cornerRadius: 37).size(Size(width: 150, height: 74)).glass(.regular).at(
                Point(x: 330, y: 560))
            RoundedRectangle(cornerRadius: 32).size(Size(width: 320, height: 160)).glass(
                .regular.tint(Color(sRGB: 0xffffff).with(alpha: 0.1))
            )
            .at(Point(x: 300, y: 250))
        }
    }
}
