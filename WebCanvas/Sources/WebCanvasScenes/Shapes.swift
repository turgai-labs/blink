public import Blink

/// Outlines that change and gradients in them, as every output has to draw them alike: a circle that becomes a card and a
/// star a heart, a ring filled across its frame, a star drawn on in a gradient as it becomes a
/// circle, and, under them, one icon that
/// becomes a card somewhere else, both turned and filled with a gradient.
public struct Shapes {
    public init() {}

    static var blue: Color { Color(sRGB: 0x2864e8) }
    static var light: Color { Color(sRGB: 0x9fd0ff) }
    static var pink: Color { Color(sRGB: 0xf2708f) }
    static var across: LinearGradient { .linearGradient([blue, pink], from: .topLeading, to: .bottomTrailing) }
    static var down: LinearGradient { .linearGradient([light, blue], from: .top, to: .bottom) }

    static func icon(_ data: String) -> Path { Path(data, in: Size(width: 100, height: 100)) }
    static var star: Path { icon("M50 5L61 39L97 39L68 60L79 95L50 74L21 95L32 60L3 39L39 39Z") }
    static var heart: Path { icon("M50 90C10 60 0 40 10 20C20 5 45 10 50 30C55 10 80 5 90 20C100 40 90 60 50 90Z") }
    static var ring: Path {
        icon("M50 5A45 45 0 1 1 50 95A45 45 0 1 1 50 5ZM50 30A20 20 0 1 0 50 70A20 20 0 1 0 50 30Z")
    }

    public var scene: Scene {
        let progress = Track(0).hold(for: .milliseconds(500)).slowInOut(to: 1, over: .seconds(1))
            .hold(for: .milliseconds(500)).slowInOut(to: 0, over: .seconds(1))
        let hero = Namespace("hero")
        let change = Cue("change", at: .milliseconds(500))
        return Scene(size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)) {
            Morph(from: .circle, to: .rect(cornerRadius: 24), progress: progress).fill(Self.across)
                .frame(width: 240, height: 180).at(Point(x: 190, y: 200))
            Morph(from: Self.star, to: Self.heart, progress: progress).fill(Self.across)
                .frame(width: 200, height: 200).at(Point(x: 490, y: 200))
            Self.ring.fill(Self.down).frame(width: 200, height: 200).at(Point(x: 790, y: 200))
            Morph(from: Self.star, to: .circle, progress: progress).stroke(Self.across, width: 8)
                .trim(to: Track(0).slowInOut(to: 1, over: .milliseconds(1500)))
                .frame(width: 200, height: 200).at(Point(x: 1090, y: 200))
            Run(from: Cue("start", at: .start), until: change) {
                Self.heart.fill(Self.down).frame(width: 120, height: 120).at(Placement.scene(x: 190, y: 530))
                    .matchedGeometryEffect(id: "card", in: hero)
            }
            .animation(.slowInOut, over: .seconds(1))
            Run(from: change) {
                RoundedRectangle(cornerRadius: 32).size(Size(width: 420, height: 200)).fill(Self.down)
                    .matchedGeometryEffect(id: "card", in: hero).rotation(.degrees(-6))
                    .at(Placement.scene(x: 900, y: 530))
            }
            .animation(.slowInOut, over: .seconds(1))
        }
    }
}
