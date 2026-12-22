public import Blink

/// Lines painted as every output has to paint them alike: a thick one shaded from top to bottom, one a photo is drawn on
/// along, and an arrow in a gradient that bends after a box as it moves.
public struct Lines {
    public let horizon: ImageAsset

    public init(horizon: ImageAsset) { self.horizon = horizon }

    public var scene: Scene {
        let across = LinearGradient.linearGradient(
            [Shapes.blue, Shapes.pink], from: .leading, to: .trailing)
        return Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Line(from: .point(x: 120, y: 120), to: .point(x: 560, y: 120)).stroke(Shapes.down, width: 60)
            Line(points: [
                .point(x: 740, y: 180), .point(x: 900, y: 100), .point(x: 1020, y: 200), .point(x: 1160, y: 110),
            ])
            .radius(60).stroke(horizon, width: 70)
            .trim(to: Track(0.1).slowInOut(to: 1, over: .milliseconds(1500)))
            Circle().size(Size(width: 90, height: 90)).fill(Shapes.blue).at(Point(x: 160, y: 560)).named("from")
            RoundedRectangle(cornerRadius: 24).size(Size(width: 180, height: 110)).fill(Shapes.pink)
                .at(
                    Track(Point(x: 700, y: 560)).hold(for: .milliseconds(500)).slowInOut(
                        to: Point(x: 1080, y: 400), over: .seconds(1))
                )
                .named("to")
            Line(
                from: .place(of: "from", at: .trailing), through: .point(x: 480, y: 300),
                to: .place(of: "to", at: .leading)
            )
            .stroke(across, width: 14).inset(12).arrow(size: 44)
        }
    }
}
