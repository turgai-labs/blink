#if os(macOS) && DEBUG
    import Blink
    import BlinkUI
    import SwiftUI

    /// A line from a label to a box, drawn on, following the box as it moves.
    #Preview("A line following a box") {
        let arrives = Cue("arrives", at: 1)
        ScenePlayer(
            Blink.Scene(size: Size(width: 1280, height: 720), length: 3, background: Color(sRGB: 0x09151e)) {
                Box(size: Size(width: 200, height: 120)).radius(24).fill(Color(sRGB: 0x2864e8))
                    .at(Track(Point(x: 320, y: 360)).hold(until: arrives).slowInOut(to: Point(x: 900, y: 360), over: 1))
                    .named("box")
                Text("Blink").font(.system(size: 48, weight: .semibold)).at(Point(x: 320, y: 200)).named("label")
                Line(from: .place(of: "label", at: .bottom), to: .place(of: "box", at: .top))
                    .stroke(.white, width: 3)
                    .inset(8)
                    .trim(to: Track(0).hold(for: 0.3).slowInOut(to: 1, over: 0.6))
                    .arrow(at: .end, size: 16)
            }
        )
        .padding()
    }
#endif
