#if os(macOS)
    package import Blink
    import Foundation

    /// What Blink draws, a cell for each: what every output has to draw the same, one thing at a time.
    package struct Gallery {
        package let typeface: Typeface
        package let horizon: ImageAsset

        package init(typeface: Typeface, horizon: ImageAsset) { (self.typeface, self.horizon) = (typeface, horizon) }

        /// The examples' own picture of a horizon, found from this file wherever it's run from.
        package static func horizon() throws -> ImageAsset {
            // Examples/Sources/DemoScenes/Gallery.swift, three folders down from the examples' package.
            let examples = (0..<3).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            let file = examples.appending(path: "Assets/horizon.png")
            guard let asset = ImageAsset(name: "horizon", bytes: [UInt8](try Data(contentsOf: file))) else {
                throw Failure.notAPicture(file)
            }
            return asset
        }

        enum Failure: Error { case notAPicture(URL) }

        /// A clock face, drawn here: a circle in two arcs, and its hands.
        static var clock: String { "M12 3a9 9 0 1 1 0 18a9 9 0 1 1 0-18zM12 7v5l3 2" }
        /// A five-pointed star, drawn here.
        static var star: String { "M12 2l2.9 6.2 6.8.7-5.1 4.6 1.5 6.7L12 16.8l-6.1 3.4 1.5-6.7-5.1-4.6 6.8-.7z" }

        static var ground: Color { Color(sRGB: 0x09151e) }
        static var surface: Color { Color(sRGB: 0x112530) }
        static var ink: Color { Color(sRGB: 0xeef4f3) }
        static var blue: Color { Color(sRGB: 0x2864e8) }
        static var light: Color { Color(sRGB: 0x79a7ff) }
        static var yellow: Color { Color(sRGB: 0xf7d66b) }

        package var scene: Blink.Scene {
            Blink.Scene(size: Size(width: 1920, height: 1080), length: .seconds(4), background: Self.ground) {
                Stack(.vertical(alignment: .center), spacing: 40) {
                    Stack(.horizontal, spacing: 40) { motion }
                    Stack(.horizontal, spacing: 40) { pictures }
                }
                .font(.custom(typeface, size: 30).weight(.semibold))
                .at(Point(x: 960, y: 540))
            }
        }

        /// Turns, lines and paints.
        @ElementBuilder var motion: Elements {
            Cell(title: "Rotation") {
                Stack(.layered) {
                    RoundedRectangle(cornerRadius: 32).size(Size(width: 180, height: 180))
                        .fill(.linearGradient([Self.blue, Self.light], from: .topLeading, to: .bottomTrailing))
                    Text("turn").color(Self.ink)
                }
                .rotation(
                    Track(Angle.zero).hold(for: .milliseconds(500)).slowInOut(
                        to: .degrees(360), over: .milliseconds(2500)))
            }
            Cell(title: "Elbows") {
                RoundedRectangle(cornerRadius: 14).size(Size(width: 110, height: 64)).fill(Self.blue).at(
                    Point(x: 90, y: 80)
                )
                .named("from")
                RoundedRectangle(cornerRadius: 14).size(Size(width: 110, height: 64)).fill(Self.light)
                    .at(
                        Track(Point(x: 300, y: 300)).hold(for: .milliseconds(1500)).slowInOut(
                            to: Point(x: 220, y: 320), over: .seconds(1))
                    )
                    .named("to")
                Line(
                    from: .place(of: "from", at: .trailing), to: .place(of: "to", at: .top),
                    elbow: .horizontalFirst
                )
                .stroke(Self.ink, width: 4).radius(20).inset(6).arrow(size: 16)
                .trim(to: Track(0).hold(for: .milliseconds(300)).slowInOut(to: 1, over: .milliseconds(800)))
                Line(
                    from: .place(of: "from", at: .bottom), to: .place(of: "to", at: .leading),
                    elbow: .verticalFirst
                )
                .stroke(Self.yellow, width: 4).radius(20).inset(6).arrow(size: 16)
            }
            Cell(title: "Gradients") {
                RoundedRectangle(cornerRadius: 24).size(Size(width: 300, height: 150))
                    .fill(
                        .linearGradient(
                            stops: [
                                .init(
                                    Track(Self.blue).hold(for: .seconds(1)).slowInOut(
                                        to: Self.yellow, over: .milliseconds(1500)), at: 0),
                                .init(Self.light, at: 0.6),
                                .init(Self.surface, at: 1),
                            ], from: .leading, to: .trailing)
                    )
                    .at(Point(x: 180, y: 110))
                RoundedRectangle(cornerRadius: 20).size(Size(width: 120, height: 120))
                    .fill(.linearGradient([Self.yellow, Self.blue], from: .top, to: .bottom))
                    .rotation(.degrees(30))
                    .at(Point(x: 180, y: 280))
            }
            Cell(title: "Reveal") {
                Stack(.vertical(alignment: .leading), spacing: 28) {
                    Text("Tokens arrive one word at a time, and settle into lines.")
                        .font(.custom(typeface, size: 28).weight(.medium)).color(Self.ink)
                        .reveal(
                            by: .words, Track(0).hold(for: .milliseconds(300)).linear(to: 1, over: .milliseconds(2400))
                        )
                        .frame(width: 300)
                    Text("typing…").font(.custom(typeface, size: 28).weight(.medium)).color(Self.yellow)
                        .reveal(
                            by: .characters, Track(0).hold(for: .seconds(1)).linear(to: 1, over: .milliseconds(1400)))
                }
            }
        }

        /// Shapes, pictures and what shows through.
        @ElementBuilder var pictures: Elements {
            Cell(title: "Paths") {
                Path(Self.clock, in: Size(width: 24, height: 24)).size(Size(width: 140, height: 140))
                    .stroke(Self.ink, width: 6)
                    .trim(to: Track(0).hold(for: .milliseconds(300)).slowInOut(to: 1, over: .seconds(2)))
                    .at(Point(x: 100, y: 180))
                Path(Self.star, in: Size(width: 24, height: 24)).size(Size(width: 140, height: 140))
                    .fill(Track(Self.blue).hold(for: .seconds(1)).slowInOut(to: Self.yellow, over: .milliseconds(1500)))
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

        /// A titled square of its own, what it shows placed in its space.
        struct Cell: Element {
            let title: String
            let content: Elements

            init(title: String, @ElementBuilder content: () -> Elements) {
                (self.title, self.content) = (title, content())
            }

            var body: some Element {
                Stack(.vertical(alignment: .center), spacing: 24) {
                    Stack(.layered) {
                        RoundedRectangle(cornerRadius: 28).size(Size(width: 360, height: 360)).fill(Gallery.surface)
                        content
                    }
                    Text(title).color(Gallery.ink)
                }
            }
        }
    }
#endif
