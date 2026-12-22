public import Blink

/// Glass that changes as it goes: a regular capsule growing wider over the sky, and a clear rounded box moving across
/// stripes and words while it turns, to check each output draws moving, turning and growing glass alike.
public struct GlassMotion {
    public let typeface: Typeface
    public let horizon: ImageAsset

    public init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Image(horizon).size(Size(width: 1280, height: 720), contentMode: .fill).at(Point(x: 640, y: 360))
            Stack(.horizontal, spacing: 0) {
                for index in 0..<24 {
                    Rectangle().size(Size(width: 40, height: 220)).fill(index % 2 == 0 ? Glassy.red : Glassy.blue)
                }
            }
            .at(Point(x: 640, y: 540))
            Text("glass that moves").font(.custom(typeface, size: 56).weight(.bold)).color(.white)
                .at(Point(x: 640, y: 540))
            RoundedRectangle(cornerRadius: 37).size(
                Track(Size(width: 150, height: 74)).slowInOut(to: Size(width: 520, height: 74), over: .seconds(3))
            ).glass(.regular).at(Point(x: 640, y: 220))
            RoundedRectangle(cornerRadius: 28).size(Size(width: 220, height: 140)).glass(.clear)
                .rotation(Track(Angle.zero).slowInOut(to: .degrees(40), over: .seconds(3)))
                .at(Track(Point(x: 420, y: 540)).slowInOut(to: Point(x: 880, y: 540), over: .seconds(3)))
        }
    }
}
