import Blink
import BlinkLayout
import Testing

/// Tinted glass as Apple's makes it, against readings of Apple's own that the rule wasn't fitted on: its colour over a
/// backdrop, in sRGB levels, as a renderer reads the tint's table there.
struct TintTests {
    /// The tint's colour over a backdrop, looked up as every renderer looks it up.
    static func tinted(_ tint: Color, over backdrop: [Double]) -> [Double] {
        let tinting = GlassOptics.Tinting(tint, in: .sRGB)
        let luma = 0.2126 * backdrop[0] + 0.7152 * backdrop[1] + 0.0722 * backdrop[2]
        let last = Double(GlassOptics.Tinting.steps - 1)
        let channels: [KeyPath<ColorSpace.Components, Double>] = [\.red, \.green, \.blue]
        return channels.enumerated().map { index, channel in
            let read = min(1, max(0, tinting.reads == .lightness ? luma : backdrop[index])) * last
            let step = min(Int(read), Int(last) - 1)
            let (a, b) = (tinting.table[step][keyPath: channel], tinting.table[step + 1][keyPath: channel])
            return (a + (b - a) * (read - Double(step))) * 255
        }
    }

    @Test(arguments: [
        // Blue over the sky, beside the tinted panel Blink once drew far too pale.
        (UInt32(0x0a84ff), [100.0, 150, 249], [0.0, 118, 239]),
        // Orange over Apple's blue.
        (UInt32(0xff9500), [10.0, 132, 255], [237.0, 121, 0]),
        // A grey tint keeps the colour behind it: over Apple's red, reddish.
        (UInt32(0x808080), [255.0, 59, 48], [172.0, 125, 119]),
    ])
    func comesOutAsApplesDoes(tint: UInt32, backdrop: [Double], apple: [Double]) {
        let made = Self.tinted(Color(sRGB: tint), over: backdrop.map { $0 / 255 })
        #expect(
            zip(made, apple).allSatisfy { abs($0 - $1) <= 9 },
            "made \(made.map { Int($0.rounded()) }), Apple's \(apple)")
    }

    /// Exactly grey and a hair from grey are made by different rules, as Apple's are: grey ½ over black comes out at
    /// 120, a hair bluer at 93.
    @Test func greyIsItsOwnCase() {
        let grey = Self.tinted(Color(sRGB: 0.5, 0.5, 0.5), over: [0, 0, 0])
        let nearly = Self.tinted(Color(sRGB: 0.5, 0.5, 0.504), over: [0, 0, 0])
        #expect(abs(grey[0] - 120) <= 4 && abs(nearly[0] - 93) <= 4, "grey \(grey), nearly grey \(nearly)")
    }
}
