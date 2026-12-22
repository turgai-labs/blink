public import Blink

/// What the canvas has to draw the same as every other output, a cell each, in a typeface of our own: a gradient that
/// turns, paths drawn on and filled, a picture shown through a shape, and a wipe.
public struct Showcase {
    public let typeface: Typeface
    public let horizon: ImageAsset

    public init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

    static var surface: Color { Color(sRGB: 0x112530) }
    static var ink: Color { Color(sRGB: 0xeef4f3) }
    static var blue: Color { Color(sRGB: 0x2864e8) }
    static var light: Color { Color(sRGB: 0x79a7ff) }
    static var yellow: Color { Color(sRGB: 0xf7d66b) }

    /// A clock face: a circle in two arcs, and its hands.
    static var clock: String { "M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18zM12 7v5l3 2" }
    /// A five-pointed star.
    static var star: String { "M12 2l2.9 6.2 6.8.7-5.1 4.6 1.5 6.7L12 16.8l-6.1 3.4 1.5-6.7-5.1-4.6 6.8-.7z" }

    public var scene: Scene {
        Scene(size: Size(width: 1920, height: 1080), length: .seconds(4), background: Color(sRGB: 0x09151e)) {
            Stack(.horizontal, spacing: 40) {
                Cell(title: "Gradients") {
                    Stack(.layered) {
                        RoundedRectangle(cornerRadius: 32).size(Size(width: 180, height: 180))
                            .fill(.linearGradient([Self.blue, Self.light], from: .topLeading, to: .bottomTrailing))
                        Text("turn").color(Self.ink)
                    }
                    .rotation(
                        Track(Angle.zero).hold(for: .milliseconds(500)).slowInOut(
                            to: .degrees(360), over: .milliseconds(2500)))
                }
                Cell(title: "Paths") {
                    Path(Self.clock, in: Size(width: 24, height: 24)).size(Size(width: 140, height: 140))
                        .stroke(Self.ink, width: 6)
                        .trim(to: Track(0).hold(for: .milliseconds(300)).slowInOut(to: 1, over: .seconds(2)))
                        .at(Point(x: 100, y: 180))
                    Path(Self.star, in: Size(width: 24, height: 24)).size(Size(width: 140, height: 140))
                        .fill(
                            Track(Self.blue).hold(for: .seconds(1)).slowInOut(
                                to: Self.yellow, over: .milliseconds(1500))
                        )
                        .at(Point(x: 260, y: 180))
                }
                Cell(title: "Images") {
                    Image(horizon).size(Size(width: 300, height: 300), contentMode: .fill)
                        .mask {
                            RoundedRectangle(
                                cornerRadius: Track<Distance>(24).hold(for: .seconds(1)).slowInOut(
                                    to: 150, over: .milliseconds(1500)))
                        }
                }
                Cell(title: "Masks") {
                    Stack(.layered) {
                        RoundedRectangle(cornerRadius: 24).size(Size(width: 300, height: 220))
                            .fill(.linearGradient([Self.blue, Self.yellow], from: .leading, to: .trailing))
                        Text("Wipe").font(.custom(typeface, size: 72).weight(.bold)).color(Self.ink)
                    }
                    .mask {
                        Rectangle()
                            .size(
                                Track(Size(width: 0, height: 220)).hold(for: .milliseconds(500)).slowInOut(
                                    to: Size(width: 300, height: 220), over: .milliseconds(1500))
                            )
                            .at(Point(x: 0, y: 110), anchor: .leading)
                    }
                }
            }
            .font(.custom(typeface, size: 30).weight(.semibold))
            .at(Point(x: 960, y: 540))
        }
    }

    /// A titled square of its own, what it shows placed in its space.
    struct Cell: Element {
        let title: String
        let content: Elements

        init(title: String, @ElementBuilder content: () -> Elements) { (self.title, self.content) = (title, content()) }

        var body: some Element {
            Stack(.vertical(alignment: .center), spacing: 24) {
                Stack(.layered) {
                    RoundedRectangle(cornerRadius: 28).size(Size(width: 360, height: 360)).fill(Showcase.surface)
                    content
                }
                Text(title).color(Showcase.ink)
            }
        }
    }
}
