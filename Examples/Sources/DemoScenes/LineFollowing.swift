#if os(macOS)
    package import Blink

    /// A line from a label to a box, drawn on, following the box as it moves.
    package struct LineFollowing {
        package init() {}

        package var scene: Blink.Scene {
            let arrives = Cue("arrives", at: .seconds(1))
            return Blink.Scene(
                size: Size(width: 1280, height: 720), length: .seconds(3), background: Color(sRGB: 0x09151e)
            ) {
                RoundedRectangle(cornerRadius: 24).size(Size(width: 200, height: 120)).fill(Color(sRGB: 0x2864e8))
                    .at(
                        Track(Point(x: 320, y: 360)).hold(until: arrives).slowInOut(
                            to: Point(x: 900, y: 360), over: .seconds(1))
                    )
                    .named("box")
                Text("Blink").font(.system(size: 48, weight: .semibold)).at(Point(x: 320, y: 200)).named("label")
                Line(from: .place(of: "label", at: .bottom), to: .place(of: "box", at: .top))
                    .stroke(.white, width: 3)
                    .inset(8)
                    .trim(to: Track(0).hold(for: .milliseconds(300)).slowInOut(to: 1, over: .milliseconds(600)))
                    .arrow(at: .end, size: 16)
            }
        }
    }
#endif
