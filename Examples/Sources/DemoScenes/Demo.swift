#if os(macOS)
    public import Blink
    public import Foundation

    /// The check scene: words of a question pop up in a row, fly into an object, which becomes a card; then the next
    /// scene pushes in. Text, rows, padding, backgrounds, parts, tracks, springs, bent moves, cues, a glow, a typeface of
    /// our own and a transition: what every output has to draw the same. Labelled for the output drawing it, with a
    /// glow of a given size.
    package struct Demo {
        package let label: String
        package let typeface: Typeface
        package var glow: Distance = 22

        package init(label: String, typeface: Typeface, glow: Distance = 22) {
            (self.label, self.typeface, self.glow) = (label, typeface, glow)
        }

        static var ground: Color { Color(sRGB: 0x09151e) }
        static var surface: Color { Color(sRGB: 0x112530) }
        static var ink: Color { Color(sRGB: 0xeef4f3) }
        static var muted: Color { Color(sRGB: 0xa0b7bf) }
        static var blue: Color { Color(sRGB: 0x2864e8) }
        static var light: Color { Color(sRGB: 0x79a7ff) }
        static var yellow: Color { Color(sRGB: 0xf7d66b) }

        static let words = ["Is", "it", "on", "time?"]

        /// Geist, from the font file in the package, found from this file wherever it's run from: the command line or
        /// Xcode's previews.
        package static func geist() throws -> Typeface {
            // Examples/Sources/DemoScenes/Demo.swift, four folders down from Blink's package.
            let blink = (0..<4).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            let file = blink.appending(path: "Fonts/Geist/Geist[wght].ttf")
            guard let typeface = Typeface(name: "Geist", bytes: [UInt8](try Data(contentsOf: file))) else {
                throw Failure.notAFont(file)
            }
            return typeface
        }

        enum Failure: Error { case notAFont(URL) }

        /// A word in a chip: it shows, then flies off as its chip shrinks to a dot.
        struct Chip: Element {
            let word: String
            let shows: Cue
            let flies: Cue

            var body: some Element {
                Text(word)
                    .color(ink)
                    .opacity(
                        Track<Opacity>(0).hold(until: shows).linear(to: 1, over: .milliseconds(250)).hold(until: flies)
                            .linear(
                                to: 0, over: .milliseconds(240))
                    )
                    .padding(Insets(horizontal: 30, vertical: 14))
                    .background(
                        RoundedRectangle(
                            cornerRadius: Track<Distance>(22).hold(until: flies).slowInOut(
                                to: 8, over: .milliseconds(400))
                        )
                        .size(
                            Track(Extent.natural).hold(until: flies).slowInOut(
                                to: Extent(Size(width: 16, height: 16)), over: .milliseconds(400))
                        )
                        .fill(Track(surface).hold(until: flies).slowInOut(to: ink, over: .milliseconds(400))))
            }
        }

        /// Both scenes, the second pushing in from the right.
        package var scene: Blink.Scene {
            SceneGroup(background: Self.ground) {
                question
                outputs.transition(.push(from: .trailing), over: .milliseconds(600), .slowInOut)
            }
            .scene
        }

        /// The question becoming a card.
        var question: Blink.Scene {
            let tidy = Cue("tidy up", at: .milliseconds(3200))
            let card = Cue("card", at: .milliseconds(3300))
            let object = Placement.place(of: "object")

            return Blink.Scene(length: .seconds(6), background: Self.ground) {
                RoundedRectangle(
                    cornerRadius: Track<Distance>(0).hold(for: .milliseconds(600)).spring(
                        to: 120, over: .milliseconds(700), bounce: 0.35
                    ).hold(until: card)
                        .slowInOut(to: 36, over: .milliseconds(800))
                )
                .size(
                    Track(Size.zero).hold(for: .milliseconds(600)).spring(
                        to: Size(width: 240, height: 240), over: .milliseconds(700), bounce: 0.35
                    )
                    .hold(until: card).slowInOut(to: Size(width: 560, height: 200), over: .milliseconds(800))
                )
                .fill(Self.blue)
                .shadow(color: Self.light.with(alpha: 0.8), radius: glow)
                .at(Point(x: 960, y: 680))
                .named("object")

                Stack(.horizontal, spacing: 16) {
                    for (index, word) in Self.words.enumerated() {
                        let pops = Cue("\(word) pops", at: .milliseconds(100 + 120 * index))
                        let flies = Cue("\(word) flies", at: .milliseconds(1600 + 250 * index))
                        Chip(
                            word: word, shows: Cue("\(word) shows", after: pops, by: .milliseconds(150)), flies: flies
                        )
                        // From its place in the stack to the object, side by side, along an arc: the curve bends
                        // towards a point halfway there and 240 up, so it lifts 120.
                        .at(
                            Track(Placement.inLayout).hold(until: flies).move(
                                to: object + .offset(x: (Double(index) - 1.5) * 36),
                                through: .between(.inLayout, object) + .offset(y: -240), over: .milliseconds(800),
                                .slowInOut)
                        )
                        .scale(Track<Scale>(0).hold(until: pops).spring(to: 1, over: .milliseconds(500), bounce: 0.4))
                        .opacity(Track<Opacity>(1).hold(until: tidy).linear(to: 0, over: .milliseconds(400)))
                    }
                }
                .font(.custom(typeface, size: 40).weight(.semibold))
                .at(Point(x: 960, y: 300))

                Text("Train 17:02").font(.custom(typeface, size: 44).weight(.semibold))
                    .color(Self.ink)
                    .opacity(
                        Track<Opacity>(0).hold(for: .milliseconds(3800)).slowInOut(to: 1, over: .milliseconds(600))
                    )
                    .at(Point(x: 960, y: 652))
                Text("12 min late").font(.custom(typeface, size: 34).weight(.medium))
                    .color(Self.yellow)
                    .opacity(
                        Track<Opacity>(0).hold(for: .milliseconds(3900)).slowInOut(to: 1, over: .milliseconds(600))
                    )
                    .at(Point(x: 960, y: 716))
                Text("Tokens go in. An object comes out.").font(.custom(typeface, size: 42).weight(.medium))
                    .color(Self.ink)
                    .opacity(Track<Opacity>(0).hold(for: .milliseconds(200)).slowInOut(to: 1, over: .milliseconds(400)))
                    .at(Point(x: 960, y: 960))
                Text("Demo · \(label)").font(.custom(typeface, size: 28).weight(.semibold))
                    .color(Self.muted)
                    .at(Point(x: 80, y: 80), anchor: .leading)
            }
        }

        /// The same scene, every output.
        var outputs: Blink.Scene {
            Blink.Scene(length: .seconds(3), background: Self.ground) {
                Text("One scene, every output.").font(.custom(typeface, size: 56).weight(.semibold))
                    .color(Self.ink)
                    .at(Point(x: 960, y: 420))
                    .named("title")
                // Drawn on under the title: points that hold still and no arrowheads, so exact on the web too.
                Line(
                    from: .place(of: "title", at: .bottomLeading) + .offset(y: 10),
                    to: .place(of: "title", at: .bottomTrailing) + .offset(y: 10)
                )
                .stroke(Self.blue, width: 4)
                .trim(to: Track(0).hold(for: .milliseconds(500)).slowInOut(to: 1, over: .milliseconds(700)))
                Stack(.horizontal, spacing: 24) {
                    for name in ["Video", "Web", "SwiftUI"] {
                        Text(name)
                            .color(Self.ink)
                            .padding(Insets(horizontal: 30, vertical: 14))
                            .background(RoundedRectangle(cornerRadius: 22).fill(Self.blue))
                            .named(name)
                    }
                }
                .font(.custom(typeface, size: 40).weight(.semibold))
                .at(Point(x: 960, y: 640))
                // An arrow from the title to each output, drawn on one after another.
                for (index, name) in ["Video", "Web", "SwiftUI"].enumerated() {
                    Line(from: .place(of: "title", at: .bottom), to: .place(of: name, at: .top))
                        .stroke(Self.light, width: 3)
                        .inset(start: 24, end: 8)
                        .trim(
                            to: Track(0).hold(for: .milliseconds(900 + 200 * index)).slowInOut(
                                to: 1, over: .milliseconds(500))
                        )
                        .arrow(at: .end, size: 14)
                }
                Text(
                    "Written once in Swift and laid out once, then drawn the same as a video, on the web and in SwiftUI."
                ).font(.custom(typeface, size: 34).weight(.medium))
                    .color(Self.muted)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .frame(width: 760)
                    .at(Point(x: 960, y: 830))
                Text("Demo · \(label)").font(.custom(typeface, size: 28).weight(.semibold))
                    .color(Self.muted)
                    .at(Point(x: 80, y: 80), anchor: .leading)
            }
        }
    }
#endif
