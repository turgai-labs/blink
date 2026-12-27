#if os(macOS)
    package import Blink

    /// A basketball is thrown in through the dark; where it lands it turns to glass, and a world spreads from the touch.
    /// A night shows through the letters of the next words, and we fly through one of them into it. There the foot of
    /// the night is water of glass, a swell and shorter waves in front of it, and the name floats on it, is traced
    /// and blinks on.
    package struct Bounce {
        package let typeface: Typeface

        package init(typeface: Typeface) { self.typeface = typeface }

        package var scene: Blink.Scene {
            let size = Size(width: 1280, height: 720)
            let ground = Point(x: 640, y: 560)
            let drop = bounce(from: Point(x: -60, y: 200), ground: 500, [(640, 0)])
            let touch = Cue("touch", at: .start + drop.length)
            return Blink.Scene(size: size, length: .seconds(10.4), background: .black) {
                Run(from: touch) {
                    Stack(.layered) {
                        // The sky turns to dusk as the sun goes down: deeper at the top, warm in the middle, and
                        // from yellow to orange where the sun is.
                        Rectangle().fill(
                            .linearGradient(
                                stops: [
                                    .init(setting(blue, to: Color(sRGB: 0x2b2f8f)), at: 0),
                                    .init(setting(light, to: pink), at: 0.5),
                                    .init(setting(sun, to: orange), at: 1),
                                ], from: .top, to: .bottom)
                        ).size(size)
                        // The sun goes down behind the land where the moon will come up, and the land is the one
                        // the night has: it's one sky and one horizon, by day and by night.
                        Circle().fill(cream).size(disc.size).at(
                            Track(disc.up).hold(for: .milliseconds(1900))
                                .slowIn(to: disc.down, over: .milliseconds(900)))
                        Path(horizon, in: size).fill(night)
                        Stack(.vertical) {
                            words(["say", "what", "moves"], after: 400)
                            words(["it", "plays"], after: 800)
                        }
                        .scale(Track<Scale>(1).hold(for: .milliseconds(2500)).slowIn(to: 0, over: .milliseconds(300)))
                        .at(Point(x: 640, y: 220))
                    }
                    .mask { Circle().size(spread(to: 1800, over: .milliseconds(1000))).at(ground) }
                    for ring in 1...3 {
                        Circle().stroke(.white, width: 3)
                            .size(spread(to: Double(ring) * 260, over: .milliseconds(1200)))
                            .opacity(Track<Opacity>(0.9).linear(to: 0, over: .milliseconds(1200)))
                            .at(ground)
                    }
                    // What follows is on the world's time too, from two and a half seconds in.
                    lookInside
                    // Where the night's nearest hill was is water of clear glass: a long swell, and in front of it
                    // shorter waves that go slower, as short waves do on deep water. Each is one long shape, sliding.
                    // Their crests are sharp and their troughs wide, as water's are; the far hill, the sky and the foot
                    // of the moon show through, bent where a crest passes.
                    // Only the swell's top is glass: glass bends what's behind it near its edge alone, so a band along
                    // the surface is all of it that would show as glass. Its body under that is a plain colour, and so
                    // are the nearer waves, with a light line along their crests.
                    let comes = Track<Opacity>(0).hold(for: .milliseconds(4100)).linear(to: 1, over: .milliseconds(700))
                    Path(swell.top.outline, in: swell.top.room).size(swell.top.room).glass(.clear)
                        .opacity(comes).at(slides(swell.top.middle, at: swell.speed))
                    Path(swell.body.outline, in: swell.body.room).fill(Color(sRGB: 0x3c7df7)).size(swell.body.room)
                        .opacity(comes).at(slides(swell.body.middle, at: swell.speed))
                    Path(chop.body.outline, in: chop.body.room).fill(Color(sRGB: 0x5b9dfb)).size(chop.body.room)
                        .opacity(comes).at(slides(chop.body.middle, at: chop.speed))
                    Path(chop.line.outline, in: chop.line.room).stroke(Color(sRGB: 0xcfe3ff), width: 1.5)
                        .size(chop.line.room).opacity(comes).at(slides(chop.line.middle, at: chop.speed))
                    // The name floats on the nearer waves, up as a crest passes under its middle and down in the trough
                    // after. It's traced, then blinks on as a light does: twice, and stays.
                    Text("Blink").font(title).stroke(.white, width: 4)
                        .trim(to: Track(0).hold(for: .milliseconds(4900)).slowInOut(to: 1, over: .milliseconds(1800)))
                        .offset(floats)
                    Text("Blink").font(title)
                        .opacity(
                            Track<Opacity>(0).hold(for: .milliseconds(6800)).move(to: 1, over: .zero, .linear)
                                .hold(for: .milliseconds(60)).move(to: 0, over: .zero, .linear)
                                .hold(for: .milliseconds(80)).move(to: 1, over: .zero, .linear)
                                .hold(for: .milliseconds(50)).move(to: 0, over: .zero, .linear)
                                .hold(for: .milliseconds(60)).move(to: 1, over: .zero, .linear)
                        )
                        .offset(floats)
                }
                Stack(.layered) {
                    Run(from: touch) { Circle().size(ball).glass(.clear) }
                    Stack(.layered) {
                        Circle().fill(orange).size(ball)
                        Path("M60 0V120M0 60H120M18 18Q60 60 18 102M102 18Q60 60 102 102", in: ball)
                            .stroke(.black, width: 4)
                    }
                    .rotation(Track(Angle.degrees(-160)).linear(to: .degrees(20), over: drop.length))
                    .opacity(Track<Opacity>(1).hold(until: touch).linear(to: 0, over: .milliseconds(60)))
                }
                .at(bounce(drop, from: 640, ground: 500, [(1020, 290), (1350, 170)]))
            }
        }

        /// The land's edge against the sky, the same by day and by night.
        private var horizon: String { "M0 400C200 330 380 370 600 410S1040 340 1280 380V720H0Z" }
        /// The sun and the moon: as big as each other, up at one place in the sky and down behind the land under it.
        private var disc: (size: Size, up: Point, down: Point) {
            (Size(width: 150, height: 150), Point(x: 1175, y: 215), Point(x: 1175, y: 465))
        }

        /// A colour of the day's sky, turning as the sun sets: held while the sun is up, then changing as it goes down.
        private func setting(_ color: Color, to dusk: Color) -> Track<Color> {
            Track(color).hold(for: .milliseconds(1900)).slowIn(to: dusk, over: .milliseconds(900))
        }
        /// A colour of the night's sky, turning as the moon rises, once the night shows.
        private func rising(_ color: Color, to deep: Color, after rises: Length) -> Track<Color> {
            Track(color).hold(for: rises).slowInOut(to: deep, over: .milliseconds(2800))
        }

        /// A shape of the water: its outline, the room that's in, and where the room's middle is in the picture. A room
        /// is twice as wide as the picture, so a wave can slide a picture's width and still fill it, and only as tall
        /// as its shape: glass is worked out over all its room.
        private typealias Part = (outline: String, room: Size, middle: Double)

        /// Waves whose crests are so far apart and stand so high over their troughs, resting at a height in the
        /// picture, going so fast, in points a second. Each point of the surface goes round a circle as a wave passes,
        /// which is what makes a crest sharper than a trough: Gerstner's wave, with the circles half as wide as would
        /// make the crest a point.
        private struct Waves {
            let (apart, high, rest, speed): (Double, Double, Double, Double)

            /// The surface's points, so far under itself, counted from a height.
            private func surface(under depth: Double, from top: Double) -> [String] {
                let (turn, radius) = (2 * Double.pi / apart, high / 2)
                return stride(from: -apart, through: 2560 + apart, by: apart / 32).map { step in
                    let (x, y) = (
                        step - 0.5 / turn * Angle.radians(turn * step).sine,
                        rest - radius * Angle.radians(turn * step).cosine + depth - top
                    )
                    return "\((x * 10).rounded() / 10) \((y * 10).rounded() / 10)"
                }
            }
            private func part(from top: Double, to foot: Double, _ outline: String) -> Part {
                (outline, Size(width: 2560, height: Distance(clamping: foot - top)), (top + foot) / 2)
            }
            /// Just over the highest crest.
            private var over: Double { (rest - high / 2 - 2).rounded(.down) }

            /// A band along the surface, so deep.
            func top(deep: Double) -> Part {
                part(
                    from: over, to: (rest + high / 2 + deep + 2).rounded(.up),
                    "M" + surface(under: 0, from: over).joined(separator: "L") + "L"
                        + surface(under: deep, from: over).reversed().joined(separator: "L") + "Z")
            }
            /// All the water from so far under the surface down to the picture's foot.
            func body(under depth: Double) -> Part {
                let top = (over + depth).rounded(.down)
                return part(
                    from: top, to: 720,
                    "M" + surface(under: depth, from: top).joined(separator: "L") + "V\(720 - top)H\(-apart)Z")
            }
            /// The surface alone, as a line.
            var line: Part {
                part(
                    from: over, to: (rest + high / 2 + 2).rounded(.up),
                    "M" + surface(under: 0, from: over).joined(separator: "L"))
            }
        }
        /// A long swell behind: a band of glass along its surface, and its body from the band's middle down, so the
        /// band's only edge to see is the water's surface.
        private var swell: (top: Part, body: Part, speed: Double) {
            let waves = Waves(apart: 640, high: 64, rest: 500, speed: 185)
            return (waves.top(deep: 28), waves.body(under: 14), waves.speed)
        }
        /// Shorter waves in front: on deep water a wave goes as fast as the root of how far apart its crests are, so
        /// the short ones fall behind.
        private var chop: (body: Part, line: Part, speed: Double) {
            let waves = Waves(apart: 400, high: 34, rest: 536, speed: 185 * (400.0 / 640).squareRoot())
            return (waves.body(under: 0), waves.line, waves.speed)
        }
        /// A part of the water sliding with its waves, from where they come in.
        private func slides(_ middle: Double, at speed: Double) -> Track<Point> {
            Track(Point(x: 1280, y: middle)).hold(for: .milliseconds(4100))
                .linear(to: Point(x: 1280 - speed * 6.5, y: middle), over: .milliseconds(6500))
        }

        /// How the name rides the nearer waves: up six points as each crest passes under the picture's middle, down
        /// six in each trough, from where the waves are as they come in.
        private var floats: Track<Point> {
            let passes = 400 / chop.speed
            // A crest is under the middle when the wave has slid so far that a crest's place in it is there.
            let first = (800 - 640) / chop.speed
            var track = Track(Point(x: 0, y: 4.6)).hold(for: .milliseconds(4100))
                .slowInOut(to: Point(x: 0, y: -6), over: .milliseconds(Int64(first * 1000)))
            for turn in 0..<4 {
                track = track.slowInOut(
                    to: Point(x: 0, y: turn % 2 == 0 ? 6 : -6), over: .milliseconds(Int64(passes * 500)))
            }
            return track
        }

        /// Words side by side, each springing in after the one before.
        private func words(_ words: [String], after start: Int) -> some Element {
            Stack(.horizontal, spacing: 30) {
                for (place, word) in words.enumerated() {
                    Text(word).font(.custom(typeface, size: 110).weight(.bold)).scale(
                        Track<Scale>(0).hold(for: .milliseconds(start + 130 * place))
                            .spring(to: 1, over: .milliseconds(700), bounce: 0.45))
                }
            }
        }

        /// A night drawn inside the words, its moon rising, seen through their letters until we fly into the i.
        private var lookInside: some Element {
            let size = Size(width: 1280, height: 720)
            let appears: Length = .milliseconds(2800)
            // Once the words are all there the moon starts to rise, and we start towards the letter at that moment: both
            // are held for as long on the night's own time.
            let rises: Length = .milliseconds(3700)
            return Stack(.layered) {
                // The afterglow fades as the moon rises: the pink at the horizon cools to violet, and the violet above
                // it darkens.
                Rectangle().fill(
                    .linearGradient(
                        stops: [
                            .init(night, at: 0),
                            .init(rising(violet, to: Color(sRGB: 0x3b2a78), after: rises), at: 0.5),
                            .init(rising(pink, to: Color(sRGB: 0xa0559c), after: rises), at: 1),
                        ], from: .top, to: Anchor(x: 0.5, y: 0.55))
                ).size(size)
                for star in 0..<90 {
                    Circle().fill(cream).size(Size(width: 5, height: 5))
                        .at(Point(x: Double((star * star * 37 + star * 211) % 1280), y: Double(star * 97 % 400)))
                }
                Circle().fill(cream).size(disc.size).at(
                    Track(disc.down).hold(for: rises).slowOut(to: disc.up, over: .milliseconds(2800)))
                Path(horizon, in: size).fill(blue)
            }
            .mask {
                Camera(
                    zoom: Track<Scale>(1).hold(for: rises).slowIn(to: 40, over: .milliseconds(1300)),
                    on: Track(Placement.inLayout).hold(for: rises)
                        .slowIn(
                            to: .place(of: "look", character: 5, at: Anchor(x: 0.5, y: 0.65)), over: .milliseconds(1300)
                        )
                ) {
                    Text("look inside").font(.custom(typeface, size: 220).weight(.black))
                        .reveal(by: .characters, Track(0).hold(for: appears).linear(to: 1, over: .milliseconds(900)))
                        .named("look")
                }
            }
        }

        /// A ball falling to the ground and bouncing on, all under one gravity: each bounce is where it comes down and how
        /// high it goes, the first the fall itself. Even across, each arc is bent towards twice its height.
        private func bounce(
            _ track: Track<Point>, from start: Double, ground: Double, _ bounces: [(to: Double, height: Double)]
        ) -> Track<Point> {
            var (track, x) = (track, start)
            for bounce in bounces {
                let top = track.end.y
                let falls = top < ground
                let height = falls ? ground - top : bounce.height
                let time = (2 * height / 1400).squareRoot() * (falls ? 1 : 2)
                track = track.move(
                    to: Point(x: bounce.to, y: ground),
                    through: Point(x: (x + bounce.to) / 2, y: falls ? top : ground - 2 * height), over: .seconds(time))
                x = bounce.to
            }
            return track
        }
        private func bounce(from start: Point, ground: Double, _ bounces: [(to: Double, height: Double)]) -> Track<
            Point
        > { bounce(Track(start), from: start.x, ground: ground, bounces) }

        private func spread(to width: Double, over length: Length) -> Track<Size> {
            Track(Size.zero).slowOut(
                to: Size(width: Distance(clamping: width), height: Distance(clamping: width)), over: length)
        }

        private var ball: Size { Size(width: 120, height: 120) }
        private var title: Font { .custom(typeface, size: 280).weight(.bold) }
        private var orange: Color { Color(sRGB: 0xf07a28) }
        private var blue: Color { Color(sRGB: 0x2864e8) }
        private var light: Color { Color(sRGB: 0x79a7ff) }
        private var sun: Color { Color(sRGB: 0xffd75e) }
        private var cream: Color { Color(sRGB: 0xfff3d6) }
        private var violet: Color { Color(sRGB: 0x6b3fa0) }
        private var pink: Color { Color(sRGB: 0xf2708f) }
        private var night: Color { Color(sRGB: 0x112530) }
    }
#endif
