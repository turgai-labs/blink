public import Blink

/// Pictures as paint, as every output has to draw them alike: a photo in a circle that becomes a card, in a star, with a
/// border drawn on, as a ring's own edge, and, under them, a round one that becomes a turned card somewhere else.
public struct Pictures {
    public let horizon: ImageAsset

    public init(horizon: ImageAsset) { self.horizon = horizon }

    public var scene: Scene {
        let progress = Track(0).hold(for: .milliseconds(500)).slowInOut(to: 1, over: .seconds(1))
            .hold(for: .milliseconds(500)).slowInOut(to: 0, over: .seconds(1))
        let hero = Namespace("hero")
        let change = Cue("change", at: .milliseconds(500))
        return Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Morph(from: .circle, to: .rect(cornerRadius: 24), progress: progress).fill(horizon)
                .frame(width: 240, height: 180).at(Point(x: 190, y: 200))
            Shapes.star.fill(horizon).frame(width: 220, height: 220).at(Point(x: 490, y: 200))
            Image(horizon).size(Size(width: 240, height: 135), contentMode: .fill).stroke(.white, width: 6)
                .trim(to: Track(0).slowInOut(to: 1, over: .milliseconds(1500)))
                .at(Point(x: 790, y: 200))
            Circle().stroke(horizon, width: 40).size(Size(width: 160, height: 160)).at(Point(x: 1090, y: 200))
            Run(from: Cue("start", at: .start), until: change) {
                Circle().fill(horizon).frame(width: 120, height: 120).at(Placement.scene(x: 190, y: 530))
                    .matchedGeometryEffect(id: "photo", in: hero)
            }
            .animation(.slowInOut, over: .seconds(1))
            Run(from: change) {
                RoundedRectangle(cornerRadius: 32).size(Size(width: 420, height: 200)).fill(horizon)
                    .matchedGeometryEffect(id: "photo", in: hero).rotation(.degrees(-6))
                    .at(Placement.scene(x: 900, y: 530))
            }
            .animation(.slowInOut, over: .seconds(1))
        }
    }
}
