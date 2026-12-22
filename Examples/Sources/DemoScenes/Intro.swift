#if os(macOS)
    package import Blink
    import Foundation

    /// Turgai's name, filled with the steppe: pictures cutting fast, seen through the letters of the name, from so close
    /// to the g that the screen is all pictures, pulling back until the whole name shows and its letters go solid.
    package struct Intro {
        package let typeface: Typeface
        package let pictures: [ImageAsset]

        package init(typeface: Typeface, pictures: [ImageAsset]) {
            (self.typeface, self.pictures) = (typeface, pictures)
        }

        /// The examples' steppe pictures, in order, found from this file wherever it's run from.
        package static func steppe() throws -> [ImageAsset] {
            // Examples/Sources/DemoScenes/Intro.swift, three folders down from the examples' package.
            let examples = (0..<3).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            let folder = examples.appending(path: "Assets/Steppe")
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == "avif" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { file in
                    let name = "steppe-" + file.deletingPathExtension().lastPathComponent
                    guard let asset = ImageAsset(name: name, bytes: [UInt8](try Data(contentsOf: file))) else {
                        throw Failure.notAPicture(file)
                    }
                    return asset
                }
        }

        enum Failure: Error { case notAPicture(URL) }

        static var ground: Color { Color(sRGB: 0x09151e) }
        static var ink: Color { Color(sRGB: 0xeef4f3) }

        /// How long each picture shows, and how many cuts there are before the letters go solid.
        static var cut: Length { .milliseconds(300) }
        /// The pictures in the order they show, by their files' numbers: sky first, then the steppe, its larks and skies
        /// mixed, and the night sky last, under the letters as they go solid.
        static var order: [Int] { [13, 3, 5, 12, 1, 9, 8, 7, 2, 11, 6, 14, 4, 10, 15, 16] }
        static var cuts: Int { order.count }
        /// How long each picture fades in over the one before.
        static var overlap: Length { .milliseconds(120) }

        package var scene: Blink.Scene {
            let size = Size(width: 1920, height: 1080)
            // Where each cut starts, one after another, and the moment after the last: when the letters settle.
            let starts = Array(sequence(first: Moment.start) { $0 + Self.cut }.prefix(Self.cuts + 1))
            let settles = Cue("settles", at: starts[Self.cuts])
            let shown = Self.order.map { number in
                let name = "steppe-" + (number < 10 ? "0" : "") + String(number)
                guard let picture = pictures.first(where: { $0.name == name }) else {
                    preconditionFailure("the intro has no picture \(name)")
                }
                return picture
            }
            // The camera holds a moment, then pulls back until the last picture, as the name settles; the name holds
            // for two seconds after.
            let holds: Length = .milliseconds(300)
            let pullsBack = Length(settles.moment.since(.start + holds)) ?? .zero
            let length = (Length(settles.moment.sinceStart) ?? .zero) + .seconds(2)
            return Blink.Scene(size: size, length: length, background: Self.ground) {
                Stack(.layered) {
                    for place in 0..<Self.cuts {
                        // Each picture fades in over the one before, settling as it shows.
                        Run(
                            from: starts[place],
                            end: place == Self.cuts - 1 ? .withHolder : .after(Self.cut + Self.overlap)
                        ) {
                            Image(shown[place]).size(size, contentMode: .fill)
                                .scale(Track<Scale>(1.12).slowOut(to: 1, over: Self.cut + Self.overlap))
                                .opacity(Track<Opacity>(place == 0 ? 1 : 0).linear(to: 1, over: Self.overlap))
                        }
                    }
                    // The letters going solid.
                    Rectangle().size(size).fill(Self.ink)
                        .opacity(Track<Opacity>(0).hold(until: settles).slowInOut(to: 1, over: .milliseconds(500)))
                }
                // The camera films only the word: it starts so close on the left of the g that the word is all the
                // screen, and pulls back to its own middle as the letters close in around the pictures.
                .mask {
                    Camera(
                        zoom: Track<Scale>(40).hold(for: holds).slowInOut(to: 1, over: pullsBack),
                        on: Track(Placement.place(of: "word", character: 3, at: Anchor(x: 0.2, y: 0.62))).hold(
                            for: holds
                        )
                        .slowInOut(to: .inLayout, over: pullsBack)
                    ) {
                        Text("Turgai").font(.custom(typeface, size: 330).weight(.black)).named("word")
                    }
                }
            }
        }
    }
#endif
