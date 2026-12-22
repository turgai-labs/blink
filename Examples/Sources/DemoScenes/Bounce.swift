#if os(macOS)
    package import Blink

    /// A basketball bounces in through the dark; in the middle it turns to glass, and a world spreads from the touch.
    /// A night shows through the letters of the next words, and we fly through one of them into it.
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
                            words(["every", "world", "starts"], after: 400)
                            words(["with", "a", "bounce"], after: 800)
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
                    Text("make your own").font(title).stroke(.white, width: 4)
                        .trim(to: Track(0).hold(for: .milliseconds(6800)).slowInOut(to: 1, over: .milliseconds(1800)))
                    Text("make your own").font(title)
                        .opacity(
                            Track<Opacity>(0).hold(for: .milliseconds(8300)).linear(to: 1, over: .milliseconds(600)))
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
                        .slowInOut(to: Point(x: 900, y: 200), over: .milliseconds(3800)))
                Path("M0 400C200 330 380 370 600 410S1040 340 1280 380V720H0Z", in: size).fill(blue)
                Path("M0 450C260 390 460 480 720 430S1100 400 1280 450V720H0Z", in: size).fill(night)
            }
            .mask {
                Camera(
                    zoom: Track<Scale>(1).hold(until: flies).slowIn(to: 40, over: .milliseconds(1300)),
                    on: Track(Placement.inLayout).hold(until: flies)
                        .slowOut(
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
