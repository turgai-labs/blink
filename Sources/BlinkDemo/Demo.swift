#if canImport(SwiftUI)
    import Blink
    import Foundation

    /// The check scene: words of a question fly into an object, which becomes a card. Text, groups, tracks, springs, cues,
    /// a function of time and a glow: what every output has to draw the same.
    enum Demo {
        static let ground = Color(sRGB: 0x09151e)
        static let surface = Color(sRGB: 0x112530)
        static let ink = Color(sRGB: 0xeef4f3)
        static let muted = Color(sRGB: 0xa0b7bf)
        static let blue = Color(sRGB: 0x2864e8)
        static let light = Color(sRGB: 0x79a7ff)
        static let yellow = Color(sRGB: 0xf7d66b)

        static let words = ["Is", "it", "on", "time?"]
        static let chipFont = Font(size: 40, weight: .semibold)

        /// The scene, labelled for the output drawing it, with a glow of the given size.
        static func scene(label: String, glow: Distance = 22) -> Blink.Scene {
            let widths = words.map { chipFont.width(of: $0).points + 60 }
            let total = widths.reduce(0, +) + 16 * Double(words.count - 1)
            let centres = widths.indices.map {
                960 - total / 2 + widths[..<$0].reduce(0, +) + 16 * Double($0) + widths[$0] / 2
            }
            let tidy = Cue("tidy up", at: 3.2)
            let card = Cue("card", at: 3.3)

            return Blink.Scene(length: 6, background: ground) {
                Box(
                    "object",
                    size: Track(Size.zero).hold(for: 0.6).spring(to: Size(240, 240), over: 0.7, bounce: 0.35)
                        .hold(until: card).slowInOut(to: Size(560, 200), over: 0.8)
                )
                .at(Point(960, 680))
                .radius(
                    Track<Distance>(0).hold(for: 0.6).spring(to: 120, over: 0.7, bounce: 0.35).hold(until: card)
                        .slowInOut(to: 36, over: 0.8)
                )
                .fill(blue)
                .glow(light, radius: glow, opacity: 0.8)

                for (index, word) in words.enumerated() {
                    let pops = Cue("\(word) pops", at: Moment(seconds: 0.1 + 0.12 * Double(index)) ?? .start)
                    let flies = Cue("\(word) flies", at: Moment(seconds: 1.6 + 0.25 * Double(index)) ?? .start)
                    let from = Point(centres[index], 300)
                    let to = Point(960 + (Double(index) - 1.5) * 36, 680)
                    Group(MarkID("chip \(index)") ?? "chip") {
                        Box(
                            "box",
                            size: Track(Size(Distance(clamping: widths[index]), 76)).hold(until: flies).slowInOut(
                                to: Size(16, 16), over: 0.4)
                        )
                        .radius(Track<Distance>(22).hold(until: flies).slowInOut(to: 8, over: 0.4))
                        .fill(Track(surface).hold(until: flies).slowInOut(to: ink, over: 0.4))
                        .opacity(Track<Opacity>(1).hold(until: tidy).linear(to: 0, over: 0.4))
                        Text("word", word, font: chipFont)
                            .color(ink)
                            .opacity(
                                Track<Opacity>(0).hold(until: Cue("\(word) shows", after: pops, by: 0.15)).linear(
                                    to: 1, over: 0.25
                                )
                                .hold(until: flies).linear(to: 0, over: 0.24))
                    }
                    .offset(
                        Animated<Point>.function { moment in
                            flight(from: from, to: to, leaving: flies.moment, at: moment)
                        }
                    )
                    .scale(Track<Scale>(0).hold(until: pops).spring(to: 1, over: 0.5, bounce: 0.4))
                }

                Text("title", "Train 17:02", font: Font(size: 44, weight: .semibold))
                    .at(Point(960, 652)).color(ink).opacity(
                        Track<Opacity>(0).hold(for: 3.8).slowInOut(to: 1, over: 0.6))
                Text("status", "12 min late", font: Font(size: 34, weight: .medium))
                    .at(Point(960, 716)).color(yellow).opacity(
                        Track<Opacity>(0).hold(for: 3.9).slowInOut(to: 1, over: 0.6))
                Text("caption", "Tokens go in. An object comes out.", font: Font(size: 42, weight: .medium))
                    .at(Point(960, 960)).color(ink).opacity(
                        Track<Opacity>(0).hold(for: 0.2).slowInOut(to: 1, over: 0.4))
                Text("label", "Demo · \(label)", font: Font(size: 28, weight: .semibold))
                    .at(Point(80, 80), anchor: .leading).color(muted)
            }
        }

        /// A word's flight: along an arc into the object, starting at `leaving` and lasting 0.8 s.
        static func flight(from: Point, to: Point, leaving: Moment, at moment: Moment) -> Point {
            let u = Curve.slowInOut.progress(((moment.since(leaving) ?? .zero).seconds) / 0.8)
            return Point(from.x + (to.x - from.x) * u, from.y + (to.y - from.y) * u - 120 * sin(.pi * u))
        }
    }
#endif
