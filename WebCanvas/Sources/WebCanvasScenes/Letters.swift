public import Blink

/// Text painted as any shape is, as every output has to draw it alike: letters a photo shows through, letters drawn on
/// over their own colour, a gradient across a word that comes in letter by letter, a letter that becomes a circle, and a
/// line of text that goes along a curve in a gradient that stays where it is.
public struct Letters {
    public let typeface: Typeface
    public let horizon: ImageAsset

    public init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

    public var scene: Scene {
        let big = Font.custom(typeface, size: 170).weight(.bold)
        let across = LinearGradient.linearGradient([Shapes.blue, Shapes.pink], from: .leading, to: .trailing)
        let progress = Track(0).slowInOut(to: 1, over: .milliseconds(1500))
        return Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Text("Blink").font(big).fill(horizon).at(Point(x: 330, y: 150))
            Text("Draw").font(big).color(Color(sRGB: 0x112530)).stroke(.white, width: 4).trim(to: progress)
                .at(Point(x: 930, y: 150))
            Text("Reveal").font(big).reveal(by: .characters, progress).fill(across).at(Point(x: 330, y: 370))
            Morph(from: Text("B").font(big), to: .circle, progress: progress).fill(Shapes.down)
                .frame(width: 170, height: 170).at(Point(x: 930, y: 370))
            Text("Letters along a curve").font(.custom(typeface, size: 56).weight(.bold))
                .on(
                    Path("M0 120C300 -60 700 260 1100 60", in: Size(width: 1100, height: 180)),
                    from: Track(0).slowInOut(to: 0.4, over: .milliseconds(1500))
                )
                .fill(across).at(Point(x: 640, y: 590))
        }
    }
}
