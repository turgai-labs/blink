// Written by `swift run MeasureScenes`: don't edit.
import Blink
import BlinkLayout

enum Measured {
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
                string: "turn", typeface: nil,
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "turn",
                        size: Size(
                            width: Distance(clamping: 55.421916246414185), height: Distance(clamping: 35.33203125)),
                        baseline: Distance(clamping: 29.00390625),
                        offsets: [0.0, 10.458687543869019, 27.59218454360962, 38.288419246673584, 55.421916246414185])
                ]),
            Measure.Answer(
                string: "Gradients", typeface: nil,
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Gradients",
                        size: Size(
                            width: Distance(clamping: 133.1397557258606), height: Distance(clamping: 35.33203125)),
                        baseline: Distance(clamping: 29.00390625),
                        offsets: [
                            0.0, 21.976786851882935, 32.503345012664795, 48.64588022232056, 66.44588828086853,
                            73.6816942691803, 90.25513887405396, 107.38863587379456, 117.84732341766357,
                            133.1397557258606,
                        ])
                ]),
            Measure.Answer(
                string: "Paths", typeface: nil,
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Paths",
                        size: Size(
                            width: Distance(clamping: 76.83667659759521), height: Distance(clamping: 35.33203125)),
                        baseline: Distance(clamping: 29.00390625),
                        offsets: [
                            0.0, 17.914263010025024, 33.66006374359131, 44.11875128746033, 61.54424428939819,
                            76.83667659759521,
                        ])
                ]),
            Measure.Answer(
                string: "Images", typeface: nil,
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Images",
                        size: Size(
                            width: Distance(clamping: 99.4057309627533), height: Distance(clamping: 35.33203125)),
                        baseline: Distance(clamping: 29.00390625),
                        offsets: [
                            0.0, 7.894492149353027, 33.52773427963257, 49.839946031570435, 67.53985404968262,
                            84.11329865455627, 99.4057309627533,
                        ])
                ]),
            Measure.Answer(
                string: "Wipe", typeface: nil,
                size: Distance(clamping: 72.0), weight: Font.Weight(clamping: 700.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Wipe",
                        size: Size(width: Distance(clamping: 169.927734375), height: Distance(clamping: 84.796875)),
                        baseline: Distance(clamping: 69.609375),
                        offsets: [0.0, 69.609375, 87.046875, 129.8671875, 169.927734375])
                ]),
            Measure.Answer(
                string: "Masks", typeface: nil,
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Masks",
                        size: Size(
                            width: Distance(clamping: 87.97779321670532), height: Distance(clamping: 35.33203125)),
                        baseline: Distance(clamping: 29.00390625),
                        offsets: [
                            0.0, 25.712737441062927, 41.84001088142395, 57.13244318962097, 72.88556098937988,
                            87.97779321670532,
                        ])
                ]),
            Measure.Answer(
                string: "turn", typeface: nil,
                size: Distance(clamping: 30.0), weight: Font.Weight(clamping: 600.0),
                width: Distance(clamping: 180.0),
                lines: [
                    Measure.Line(
                        "turn",
                        size: Size(
                            width: Distance(clamping: 55.421916246414185), height: Distance(clamping: 35.33203125)),
                        baseline: Distance(clamping: 29.00390625),
                        offsets: [0.0, 10.458687543869019, 27.59218454360962, 38.288419246673584, 55.421916246414185])
                ]),
            Measure.Answer(
                string: "Wipe", typeface: nil,
                size: Distance(clamping: 72.0), weight: Font.Weight(clamping: 700.0),
                width: Distance(clamping: 300.0),
                lines: [
                    Measure.Line(
                        "Wipe",
                        size: Size(width: Distance(clamping: 169.927734375), height: Distance(clamping: 84.796875)),
                        baseline: Distance(clamping: 69.609375),
                        offsets: [0.0, 69.609375, 87.046875, 129.8671875, 169.927734375])
                ]),
        ]
    }
}
