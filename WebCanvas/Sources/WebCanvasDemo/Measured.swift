// Written by `swift run MeasureScenes`: don't edit.
import Blink
import BlinkLayout

enum Measured {
    /// The clip at a URL, with what its file says.
    static func clip(at url: URL) -> VideoAsset? {
        Length(
            Duration(
                secondsComponent: 6,
                attosecondsComponent: 0)
        ).flatMap {
            VideoAsset(
                name: "demo", url: url, container: .mp4,
                pixels: (width: 960, height: 540), length: $0,
                hasSound: true)
        }
    }

    /// The horizon picture at a URL, with what its file says.
    static func horizon(at url: URL) -> ImageAsset? {
        ImageAsset(
            name: "horizon", url: url, format: .png,
            pixels: (width: 600, height: 400))
    }

    /// lineFollowing's text, as Core Text measured it.
    static var lineFollowing: [Measure.Answer] {
        [
            Measure.Answer(
                string: "Blink", typeface: nil,
                size: Distance(clamping: 48.0), weight: Font.Weight(clamping: 600.0),
                width: Distance(clamping: 1280.0),
                lines: [
                    Measure.Line(
                        "Blink",
                        size: Size(width: Distance(clamping: 105.41451644897461), height: Distance(clamping: 56.53125)),
                        baseline: Distance(clamping: 46.40625),
                        offsets: [
                            0.0, 30.435882568359375, 41.74207305908203, 53.03811264038086, 80.17045783996582,
                            105.41451644897461,
                        ])
                ])
        ]
    }

    /// showcase's text, as Core Text measured it.
    static var showcase: [Measure.Answer] {
        [
            Measure.Answer(
                string: "turn", typeface: "Geist",
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "turn",
                        size: Size(
                            width: Distance(clamping: 59.982216796875), height: Distance(clamping: 39.000091552734375)),
                        baseline: Distance(clamping: 30.150146484375),
                        offsets: [0.0, 12.7740673828125, 30.63010986328125, 42.4321728515625, 59.982216796875])
                ]),
            Measure.Answer(
                string: "Gradients", typeface: "Geist",
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Gradients",
                        size: Size(
                            width: Distance(clamping: 139.35048339843755),
                            height: Distance(clamping: 39.000091552734375)),
                        baseline: Distance(clamping: 30.150146484375),
                        offsets: [
                            0.0, 21.768046875, 33.51010620117188, 50.238160400390626, 68.50220947265626,
                            76.1762585449219, 93.59431274414064, 110.9223522949219, 122.97042114257813,
                            139.35048339843755,
                        ])
                ]),
            Measure.Answer(
                string: "Paths", typeface: "Geist",
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Paths",
                        size: Size(
                            width: Distance(clamping: 81.96025268554686), height: Distance(clamping: 39.000091552734375)
                        ),
                        baseline: Distance(clamping: 30.150146484375),
                        offsets: [
                            0.0, 19.6020263671875, 35.976082763671876, 47.91015380859375, 65.55619262695312,
                            81.96025268554686,
                        ])
                ]),
            Measure.Answer(
                string: "Images", typeface: "Geist",
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Images",
                        size: Size(
                            width: Distance(clamping: 104.75427246093751),
                            height: Distance(clamping: 39.000091552734375)),
                        baseline: Distance(clamping: 30.150146484375),
                        offsets: [
                            0.0, 8.79003662109375, 35.46606262207031, 52.554111328124996, 70.89015747070312,
                            88.30821166992186, 104.75427246093751,
                        ])
                ]),
            Measure.Answer(
                string: "Wipe", typeface: "Geist",
                size: Distance(clamping: 72.0), weight: Font.Weight(clamping: 700.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Wipe",
                        size: Size(
                            width: Distance(clamping: 180.31625683593745), height: Distance(clamping: 93.6002197265625)),
                        baseline: Distance(clamping: 72.3603515625),
                        offsets: [0.0, 72.086203125, 91.58370117187499, 137.08758691406248, 180.31625683593745])
                ]),
            Measure.Answer(
                string: "Masks", typeface: "Geist",
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Masks",
                        size: Size(
                            width: Distance(clamping: 93.70825927734377), height: Distance(clamping: 39.000091552734375)
                        ),
                        baseline: Distance(clamping: 30.150146484375),
                        offsets: [
                            0.0, 26.916046142578125, 44.034096679687494, 60.3541552734375, 78.07821166992187,
                            93.70825927734377,
                        ])
                ]),
            Measure.Answer(
                string: "turn", typeface: "Geist",
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: Distance(clamping: 180.0),
                lines: [
                    Measure.Line(
                        "turn",
                        size: Size(
                            width: Distance(clamping: 59.982216796875), height: Distance(clamping: 39.000091552734375)),
                        baseline: Distance(clamping: 30.150146484375),
                        offsets: [0.0, 12.7740673828125, 30.63010986328125, 42.4321728515625, 59.982216796875])
                ]),
            Measure.Answer(
                string: "Wipe", typeface: "Geist",
                size: Distance(clamping: 72.0), weight: Font.Weight(clamping: 700.0),
                width: Distance(clamping: 300.0),
                lines: [
                    Measure.Line(
                        "Wipe",
                        size: Size(
                            width: Distance(clamping: 180.31625683593745), height: Distance(clamping: 93.6002197265625)),
                        baseline: Distance(clamping: 72.3603515625),
                        offsets: [0.0, 72.086203125, 91.58370117187499, 137.08758691406248, 180.31625683593745])
                ]),
        ]
    }

    /// soft's text, as Core Text measured it.
    static var soft: [Measure.Answer] {
        [
            Measure.Answer(
                string: "Chip", typeface: "Geist",
                size: Distance(clamping: 44.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Chip",
                        size: Size(
                            width: Distance(clamping: 97.14342236328125), height: Distance(clamping: 57.20013427734375)),
                        baseline: Distance(clamping: 44.22021484375),
                        offsets: [0.0, 31.697644042968747, 57.860085937499996, 69.68735253906249, 97.14342236328125])
                ]),
            Measure.Answer(
                string: "Soft", typeface: "Geist",
                size: Distance(clamping: 72.0), weight: Font.Weight(clamping: 700.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Soft",
                        size: Size(
                            width: Distance(clamping: 154.05212607020547), height: Distance(clamping: 93.6002197265625)),
                        baseline: Distance(clamping: 72.3603515625),
                        offsets: [0.0, 49.305489257812496, 92.96616796874999, 123.03469833583046, 154.05212607020547])
                ]),
            Measure.Answer(
                string: "Chip", typeface: "Geist",
                size: Distance(clamping: 44.0), weight: Font.Weight(clamping: 600.0),
                width: Distance(clamping: 220.0),
                lines: [
                    Measure.Line(
                        "Chip",
                        size: Size(
                            width: Distance(clamping: 97.14342236328125), height: Distance(clamping: 57.20013427734375)),
                        baseline: Distance(clamping: 44.22021484375),
                        offsets: [0.0, 31.697644042968747, 57.860085937499996, 69.68735253906249, 97.14342236328125])
                ]),
        ]
    }

    /// glassy's text, as Core Text measured it.
    static var glassy: [Measure.Answer] {
        [
            Measure.Answer(
                string: "behind the glass", typeface: "Geist",
                size: Distance(clamping: 44.0), weight: Font.Weight(clamping: 700.0),
                width: Distance(clamping: 1280.0),
                lines: [
                    Measure.Line(
                        "behind the glass",
                        size: Size(
                            width: Distance(clamping: 356.17905468749996), height: Distance(clamping: 57.20013427734375)
                        ),
                        baseline: Distance(clamping: 44.22021484375),
                        offsets: [
                            0.0, 27.675930175781247, 53.873450683593745, 80.40539697265623, 92.77813037109374,
                            119.50367773437499, 147.109208984375, 157.15884765624997, 176.48354882812498,
                            202.83069189453124, 229.17781347656248, 239.22745214843746, 267.10578124999995,
                            280.80730175781247, 306.68802978515623, 331.32794384765623, 356.17905468749996,
                        ])
                ])
        ]
    }
}
