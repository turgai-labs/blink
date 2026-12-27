#if os(macOS)
    package import Blink

    /// A basketball bounces in through the dark; in the middle it turns to glass, and a world spreads from the touch.
    /// A night shows through the letters of the next words, and we fly through one of them into it. There the foot of
    /// the night is water of glass, a swell and shorter waves in front of it, and the name floats on it, is traced
    /// and blinks on.
    package struct Bounce {
        package let typeface: Typeface

        package init(typeface: Typeface) { self.typeface = typeface }

        package var scene: Blink.Scene {
            let size = Size(width: 1280, height: 720)
            let ground = Point(x: 640, y: 560)
            let drop = bounce(from: Point(x: -60, y: 120), ground: 500, [(140, 0), (420, 240), (640, 150)])
            let touch = Cue("touch", at: .start + drop.length)
            return Blink.Scene(size: size, length: .seconds(12.5), background: .black) {
                Run(from: touch) {
                    Stack(.layered) {
                        Rectangle().fill(.linearGradient([blue, light, sun], from: .top, to: .bottom)).size(size)
                        Circle().fill(cream).size(Size(width: 130, height: 130)).at(
                            Track(Point(x: 960, y: 440)).hold(for: .milliseconds(1900))
                                .slowIn(to: Point(x: 960, y: 680), over: .milliseconds(900)))
                        Path("M0 500C240 430 420 560 640 560S1000 590 1280 540V720H0Z", in: size).fill(night)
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
                    for water in [swell, chop] {
                        Path(water.outline, in: sea).size(sea).glass(.clear)
                            .opacity(
                                Track<Opacity>(0).hold(for: .milliseconds(6000)).linear(to: 1, over: .milliseconds(700))
                            )
                            .at(
                                Track(Point(x: 1280, y: 360)).hold(for: .milliseconds(6000))
                                    .linear(to: Point(x: 1280 - water.speed * 6.5, y: 360), over: .milliseconds(6500)))
                    }
                    // The name floats on the nearer waves, up as a crest passes under its middle and down in the trough
                    // after. It's traced, then blinks on as a light does: twice, and stays.
                    Text("Blink").font(title).stroke(.white, width: 4)
                        .trim(to: Track(0).hold(for: .milliseconds(6800)).slowInOut(to: 1, over: .milliseconds(1800)))
                        .offset(floats)
                    Text("Blink").font(title)
                        .opacity(
                            Track<Opacity>(0).hold(for: .milliseconds(8700)).move(to: 1, over: .zero, .linear)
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
                    .rotation(Track(Angle.degrees(-520)).linear(to: .degrees(20), over: drop.length))
                    .opacity(Track<Opacity>(1).hold(until: touch).linear(to: 0, over: .milliseconds(60)))
                }
                .at(bounce(drop, from: 640, ground: 500, [(1020, 290), (1350, 170)]))
            }
        }

        /// The water's room: twice as wide as the picture, so a wave can slide a picture's width and still fill it.
        private var sea: Size { Size(width: 2560, height: 720) }

        /// Water with waves along its top, down to the picture's foot: how far apart its crests are, how high they
        /// stand over its troughs, where its surface rests, and how fast it goes, in points a second. Each point of
        /// the surface goes round a circle as a wave passes, which is what makes a crest sharper than a trough:
        /// Gerstner's wave, with the circles half as wide as would make the crest a point.
        private func water(crests apart: Double, high: Double, at rest: Double, speed: Double) -> (
            outline: String, speed: Double
        ) {
            let (turn, radius) = (2 * Double.pi / apart, high / 2)
            var outline = ""
            for step in stride(from: -apart, through: 2560 + apart, by: apart / 32) {
                let (x, y) = (
                    step - 0.5 / turn * Angle.radians(turn * step).sine,
                    rest - radius * Angle.radians(turn * step).cosine
                )
                outline += "\(outline.isEmpty ? "M" : "L")\((x * 10).rounded() / 10) \((y * 10).rounded() / 10)"
            }
            return (outline + "V720H\(-apart)Z", speed)
        }
        /// A long swell behind, and shorter waves in front: on deep water a wave goes as fast as the root of how far
        /// apart its crests are, so the short ones fall behind.
        private var swell: (outline: String, speed: Double) { water(crests: 640, high: 64, at: 396, speed: 185) }
        private var chop: (outline: String, speed: Double) {
            water(crests: 400, high: 34, at: 432, speed: 185 * (400.0 / 640).squareRoot())
        }

        /// How the name rides the nearer waves: up six points as each crest passes under the picture's middle, down
        /// six in each trough, from where the waves are as they come in.
        private var floats: Track<Point> {
            let passes = 400 / chop.speed
            // A crest is under the middle when the wave has slid so far that a crest's place in it is there.
            let first = (800 - 640) / chop.speed
            var track = Track(Point(x: 0, y: 4.6)).hold(for: .milliseconds(6000))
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
            let flies = Cue("flies", at: .milliseconds(5600))
            return Stack(.layered) {
                Rectangle().fill(.linearGradient([night, violet, pink], from: .top, to: Anchor(x: 0.5, y: 0.55))).size(
                    size)
                for star in 0..<90 {
                    Circle().fill(cream).size(Size(width: 5, height: 5))
                        .at(Point(x: Double((star * star * 37 + star * 211) % 1280), y: Double(star * 97 % 400)))
                }
                Circle().fill(cream).size(Size(width: 150, height: 150)).at(
                    Track(Point(x: 760, y: 560)).hold(for: appears)
                        .slowInOut(to: Point(x: 900, y: 320), over: .milliseconds(3800)))
                Path("M0 400C200 330 380 370 600 410S1040 340 1280 380V720H0Z", in: size).fill(blue)
            }
            .mask {
                Camera(
                    zoom: Track<Scale>(1).hold(until: flies).slowIn(to: 40, over: .milliseconds(1300)),
                    on: Track(Placement.inLayout).hold(until: flies)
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
        private var title: Font { .custom(typeface, size: 150).weight(.bold) }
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
