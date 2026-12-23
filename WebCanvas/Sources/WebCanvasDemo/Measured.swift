// Written by `swift run MeasureScenes`: don't edit.
import Blink
import BlinkLayout

enum Measured {
    /// The clip at a URL, with what its file says.
    static func clip(at url: URL) throws(AssetFailure) -> VideoAsset {
        let duration = Duration(
            secondsComponent: 6,
            attosecondsComponent: 0)
        guard let length = Length(duration) else { preconditionFailure("the clip has no length") }
        return try VideoAsset(
            name: "demo", url: url, container: .mp4,
            pixels: (width: 960, height: 540), length: length,
            hasSound: true)
    }

    /// The horizon picture at a URL, with what its file says.
    static func horizon(at url: URL) throws(AssetFailure) -> ImageAsset {
        try ImageAsset(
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

    /// letters's text, as Core Text measured it.
    static var letters: [Measure.Answer] {
        [
            Measure.Answer(
                string: "Blink", typeface: "Geist",
                size: Distance(clamping: 170.0), weight: Font.Weight(clamping: 700.0),
                width: Distance(clamping: 1280.0),
                lines: [
                    Measure.Line(
                        "Blink",
                        size: Size(
                            width: Distance(clamping: 429.7927258300782), height: Distance(clamping: 221.00051879882812)
                        ),
                        baseline: Distance(clamping: 170.850830078125),
                        offsets: [
                            0.0, 117.91187133789063, 168.8095849609375, 216.44332763671878, 320.3131201171875,
                            429.7927258300782,
                        ],
                        glyphs: [
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 25),
                                at: Point(x: 0.0, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 312),
                                at: Point(x: 116.34790039062501, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 292),
                                at: Point(x: 168.1295849609375, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 318),
                                at: Point(x: 216.95332763671877, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 309),
                                at: Point(x: 319.8031201171875, y: -0.0)),
                        ])
                ]),
            Measure.Answer(
                string: "Draw", typeface: "Geist",
                size: Distance(clamping: 170.0), weight: Font.Weight(clamping: 700.0),
                width: Distance(clamping: 1280.0),
                lines: [
                    Measure.Line(
                        "Draw",
                        size: Size(
                            width: Distance(clamping: 427.6850537109375), height: Distance(clamping: 221.00051879882812)
                        ),
                        baseline: Distance(clamping: 170.850830078125),
                        offsets: [0.0, 121.65185058593751, 190.94351440429688, 286.2112280273438, 427.6850537109375],
                        glyphs: [
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 32),
                                at: Point(x: 0.0, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 350),
                                at: Point(x: 121.65185058593751, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 227),
                                at: Point(x: 188.05349365234378, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 386),
                                at: Point(x: 283.3552612304688, y: -0.0)),
                        ])
                ]),
            Measure.Answer(
                string: "Reveal", typeface: "Geist",
                size: Distance(clamping: 170.0), weight: Font.Weight(clamping: 700.0),
                width: Distance(clamping: 1280.0),
                lines: [
                    Measure.Line(
                        "Reveal",
                        size: Size(
                            width: Distance(clamping: 566.6762402343751), height: Distance(clamping: 221.00051879882812)
                        ),
                        baseline: Distance(clamping: 170.850830078125),
                        offsets: [
                            0.0, 116.99384643554689, 215.89957458496096, 314.4650952148438, 414.5948254394532,
                            514.3845556640625, 566.6762402343751,
                        ],
                        glyphs: [
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 122),
                                at: Point(x: 0.0, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 262),
                                at: Point(x: 115.4638671875, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 385),
                                at: Point(x: 213.41758911132814, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 262),
                                at: Point(x: 312.051103515625, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 227),
                                at: Point(x: 414.2208544921875, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 312),
                                at: Point(x: 513.5345556640625, y: -0.0)),
                        ])
                ]),
            Measure.Answer(
                string: "B", typeface: "Geist",
                size: Distance(clamping: 170.0), weight: Font.Weight(clamping: 700.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "B",
                        size: Size(
                            width: Distance(clamping: 119.47584228515626),
                            height: Distance(clamping: 221.00051879882812)),
                        baseline: Distance(clamping: 170.850830078125), offsets: [0.0, 119.47584228515626],
                        glyphs: [
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 25),
                                at: Point(x: 0.0, y: -0.0))
                        ])
                ]),
            Measure.Answer(
                string: "Letters along a curve", typeface: "Geist",
                size: Distance(clamping: 56.0), weight: Font.Weight(clamping: 700.0),
                width: nil,
                lines: [
                    Measure.Line(
                        "Letters along a curve",
                        size: Size(
                            width: Distance(clamping: 575.4094882812501), height: Distance(clamping: 72.8001708984375)),
                        baseline: Distance(clamping: 56.2802734375),
                        offsets: [
                            0.0, 32.17756787109375, 64.5342509765625, 86.519712890625, 108.807576171875,
                            142.049072265625, 164.42656835937498, 195.2152548828125, 208.00570410156251,
                            241.0008056640625, 257.95750585937503, 292.01660742187505, 325.58294042968754,
                            360.69485156250005, 373.48530078125003, 406.76040234375, 419.5508515625, 452.73633398437494,
                            486.47066015624995, 509.63215283203124, 542.30238671875, 575.4094882812501,
                        ],
                        glyphs: [
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 84),
                                at: Point(x: 0.0, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 262),
                                at: Point(x: 31.37115625, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 490),
                                at: Point(x: 63.795046875, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 262),
                                at: Point(x: 108.4267734375, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 350),
                                at: Point(x: 141.769072265625, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 354),
                                at: Point(x: 163.306568359375, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 737),
                                at: Point(x: 195.2152548828125, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 227),
                                at: Point(x: 208.00570410156251, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 312),
                                at: Point(x: 240.7208056640625, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 324),
                                at: Point(x: 257.6887099609375, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 318),
                                at: Point(x: 291.736607421875, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 281),
                                at: Point(x: 325.21334179687506, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 737),
                                at: Point(x: 360.69485156250005, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 227),
                                at: Point(x: 373.48530078125003, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 737),
                                at: Point(x: 406.76040234375, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 252),
                                at: Point(x: 419.5508515625, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 366),
                                at: Point(x: 452.45633398437496, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 350),
                                at: Point(x: 486.47066015624995, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 385),
                                at: Point(x: 509.01614941406245, y: -0.0)),
                            Measure.Glyph(
                                Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 262),
                                at: Point(x: 541.507189453125, y: -0.0)),
                        ])
                ]),
        ]
    }

    /// The outlines of the letters painted as shapes, as Core Text drew them.
    static var letterOutlines: [Measure.Glyph.Shape: Layer.Path] {
        [
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 25): Layer.Path(
                Path(
                    "M12.580 -0.000L12.580 -120.700L59.569 -120.700Q82.009 -120.700 93.892 -112.830Q105.775 -104.959 105.775 -87.925Q105.775 -80.410 102.732 -74.868Q99.689 -69.325 93.807 -66.113Q87.925 -62.900 79.560 -62.289L79.491 -62.491Q94.756 -61.575 102.815 -53.840Q110.875 -46.105 110.875 -33.251Q110.875 -16.455 99.042 -8.228Q87.210 -0.000 65.349 -0.000ZM38.420 -21.011L64.021 -21.011Q73.371 -21.011 79.066 -24.836Q84.761 -28.661 84.761 -36.345Q84.761 -44.030 79.118 -48.008Q73.475 -51.985 64.021 -51.985L38.420 -51.985ZM38.420 -70.755L58.751 -70.755Q68.340 -70.755 74.000 -74.443Q79.661 -78.131 79.661 -85.205Q79.661 -92.685 74.153 -96.187Q68.645 -99.689 58.751 -99.689L38.420 -99.689Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 32): Layer.Path(
                Path(
                    "M12.580 -0.000L12.580 -120.700L54.161 -120.700Q83.571 -120.700 99.381 -104.975Q115.191 -89.250 115.191 -60.180Q115.191 -31.280 99.636 -15.640Q84.081 -0.000 55.181 -0.000ZM38.420 -21.725L54.161 -21.725Q71.740 -21.725 80.155 -31.212Q88.570 -40.699 88.570 -60.281Q88.570 -80.001 80.155 -89.488Q71.740 -98.975 54.161 -98.975L38.420 -98.975Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 122): Layer.Path(
                Path(
                    "M38.420 -44.131L64.159 -44.131C70.233 -44.131 74.539 -43.026 77.078 -40.816C79.616 -38.606 81.044 -35.178 81.361 -30.531L83.605 -0.000L109.921 -0.000L106.930 -34.611C106.386 -41.751 104.006 -47.072 99.790 -50.575C96.741 -53.108 92.689 -54.725 87.622 -55.413C90.588 -56.319 93.329 -57.613 95.845 -59.295C99.879 -61.992 103.053 -65.500 105.365 -69.818C107.678 -74.136 108.835 -79.084 108.835 -84.660C108.835 -92.004 107.061 -98.373 103.513 -103.768C99.965 -109.163 94.944 -113.333 88.450 -116.280C81.957 -119.227 74.290 -120.700 65.450 -120.700L12.580 -120.700L12.580 -0.000L38.420 -0.000ZM38.420 -65.859L38.420 -98.975L61.779 -98.975C68.466 -98.975 73.560 -97.569 77.062 -94.758C80.564 -91.947 82.315 -87.844 82.315 -82.450C82.315 -77.169 80.586 -73.084 77.130 -70.194C73.673 -67.304 68.805 -65.859 62.525 -65.859Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 227): Layer.Path(
                Path(
                    "M54.145 -0.493C58.712 -2.181 62.458 -4.567 65.382 -7.650C67.193 -9.559 68.647 -11.654 69.743 -13.938C70.189 -11.257 70.971 -9.023 72.080 -7.225C73.961 -4.176 76.465 -2.051 79.593 -0.850C82.721 0.351 86.087 0.951 89.691 0.951C91.437 0.951 93.194 0.855 94.962 0.663C96.730 0.471 98.011 0.250 98.805 -0.000L98.805 -17.475L96.255 -17.475C94.555 -17.475 93.268 -17.918 92.395 -18.802C91.522 -19.687 91.085 -21.421 91.085 -24.005L91.085 -55.011C91.085 -67.478 87.651 -76.952 80.783 -83.435C73.915 -89.918 63.681 -93.160 50.081 -93.160C38.250 -93.160 28.685 -90.593 21.387 -85.460C14.088 -80.326 9.555 -72.726 7.785 -62.661L33.421 -61.575C34.305 -65.835 36.101 -69.082 38.810 -71.315C41.520 -73.548 45.277 -74.665 50.081 -74.665C55.114 -74.665 58.956 -73.169 61.608 -70.177C64.260 -67.185 65.585 -62.742 65.585 -56.849L36.279 -51.000C26.350 -48.983 18.864 -45.781 13.820 -41.395C8.777 -37.009 6.255 -30.827 6.255 -22.849C6.255 -15.006 9.225 -8.897 15.163 -4.522C21.102 -0.147 28.820 2.040 38.319 2.040C44.303 2.040 49.578 1.196 54.145 -0.493ZM35.563 -18.003C33.545 -19.714 32.536 -22.123 32.536 -25.229C32.536 -28.153 33.562 -30.538 35.614 -32.385C37.665 -34.232 40.765 -35.587 44.915 -36.449L65.585 -40.869L65.585 -36.449C65.585 -32.073 64.690 -28.316 62.900 -25.177C61.110 -22.038 58.634 -19.630 55.472 -17.952C52.310 -16.274 48.609 -15.435 44.370 -15.435C40.517 -15.435 37.581 -16.291 35.563 -18.003Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 262): Layer.Path(
                Path(
                    "M52.259 2.040Q38.285 2.040 27.948 -3.842Q17.611 -9.725 11.933 -20.452Q6.255 -31.179 6.255 -45.560Q6.255 -59.941 11.933 -70.583Q17.611 -81.225 27.880 -87.193Q38.149 -93.160 51.985 -93.160Q65.551 -93.160 75.633 -87.227Q85.715 -81.295 91.188 -70.245Q96.661 -59.195 96.661 -43.860L96.661 -38.691L32.640 -38.691Q33.185 -27.915 38.540 -22.593Q43.895 -17.271 52.665 -17.271Q59.160 -17.271 63.530 -20.060Q67.899 -22.849 69.700 -28.425L95.405 -26.929Q91.731 -13.225 80.205 -5.593Q68.680 2.040 52.259 2.040ZM32.640 -54.331L70.619 -54.331Q70.109 -64.361 65.042 -69.308Q59.975 -74.255 51.985 -74.255Q44.065 -74.255 38.880 -69.053Q33.695 -63.851 32.640 -54.331Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 292): Layer.Path(
                Path(
                    "M11.220 -0.000L11.220 -91.120L36.720 -91.120L36.720 -0.000ZM10.710 -102.340L10.710 -122.740L37.060 -122.740L37.060 -102.340Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 309): Layer.Path(
                Path(
                    "M11.151 -0.000L11.151 -120.700L36.651 -120.700L36.651 -53.786L70.515 -91.120L101.185 -91.120L65.755 -53.585L102.205 -0.000L74.255 -0.000L49.231 -39.100L36.651 -25.705L36.651 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 312): Layer.Path(
                Path(
                    "M34.951 -0.000Q23.869 -0.000 17.510 -5.610Q11.151 -11.220 11.151 -23.731L11.151 -120.700L36.651 -120.700L36.651 -26.451Q36.651 -22.506 38.555 -20.756Q40.460 -19.005 43.995 -19.005L50.081 -19.005L50.081 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 318): Layer.Path(
                Path(
                    "M36.651 -50.115C36.651 -57.482 38.091 -63.126 40.970 -67.048C43.849 -70.969 47.929 -72.930 53.210 -72.930C56.791 -72.930 59.607 -72.040 61.658 -70.260C63.710 -68.481 65.149 -65.897 65.977 -62.508C66.805 -59.120 67.219 -54.989 67.219 -50.115L67.219 -0.000L92.716 -0.000L92.716 -58.581C92.716 -65.608 91.493 -71.699 89.045 -76.856C86.598 -82.013 83.068 -86.019 78.455 -88.875C73.842 -91.732 68.249 -93.160 61.675 -93.160C56.689 -93.160 52.116 -92.242 47.957 -90.405C43.798 -88.569 40.319 -85.617 37.520 -81.548C36.434 -79.971 35.495 -78.188 34.705 -76.191L34.135 -91.120L11.151 -91.120L11.151 -0.000L36.651 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 350): Layer.Path(
                Path(
                    "M36.651 -51.239C36.651 -55.817 37.416 -59.465 38.946 -62.185C40.476 -64.905 42.777 -66.883 45.848 -68.120C48.920 -69.356 52.824 -69.974 57.561 -69.974L65.925 -69.974L65.925 -91.120L57.696 -91.120C51.079 -91.120 45.888 -89.080 42.125 -85.000C39.522 -82.177 37.466 -78.127 35.972 -72.822L35.360 -91.120L11.151 -91.120L11.151 -0.000L36.651 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 385): Layer.Path(
                Path(
                    "M36.855 -0.000L3.535 -91.120L30.191 -91.120L51.781 -25.635L73.270 -91.120L99.925 -91.120L66.505 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 170.0 2003265652=700", id: 386): Layer.Path(
                Path(
                    "M30.600 -0.000L3.535 -91.120L29.171 -91.120L44.949 -29.445L61.675 -91.120L82.485 -91.120L99.315 -29.445L115.159 -91.120L140.795 -91.120L113.730 -0.000L88.979 -0.000L72.080 -56.985L55.285 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 84): Layer.Path(
                Path("M30.991 -7.157L12.656 -7.157L12.656 -39.760L4.144 -39.760L4.144 -0.000L30.991 -0.000Z", in: .zero)
            ),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 227): Layer.Path(
                Path(
                    "M17.836 -0.162C19.340 -0.719 20.574 -1.504 21.538 -2.520C22.134 -3.149 22.613 -3.839 22.974 -4.591C23.121 -3.708 23.379 -2.972 23.744 -2.380C24.363 -1.376 25.188 -0.675 26.219 -0.280C27.249 0.115 28.358 0.313 29.545 0.313C30.120 0.313 30.699 0.282 31.282 0.218C31.864 0.155 32.286 0.082 32.547 -0.000L32.547 -5.757L31.707 -5.757C31.147 -5.757 30.724 -5.902 30.436 -6.194C30.148 -6.485 30.005 -7.056 30.005 -7.907L30.005 -18.121C30.005 -22.228 28.873 -25.349 26.611 -27.485C24.348 -29.620 20.977 -30.688 16.497 -30.688C12.600 -30.688 9.449 -29.842 7.045 -28.151C4.641 -26.460 3.147 -23.957 2.565 -20.641L11.009 -20.283C11.300 -21.687 11.892 -22.756 12.785 -23.492C13.677 -24.228 14.915 -24.595 16.497 -24.595C18.155 -24.595 19.421 -24.103 20.294 -23.117C21.168 -22.132 21.605 -20.668 21.605 -18.727L11.951 -16.800C8.680 -16.136 6.214 -15.081 4.553 -13.636C2.891 -12.191 2.061 -10.155 2.061 -7.527C2.061 -4.943 3.039 -2.931 4.995 -1.490C6.951 -0.049 9.494 0.672 12.623 0.672C14.594 0.672 16.332 0.394 17.836 -0.162ZM11.715 -5.930C11.050 -6.494 10.718 -7.288 10.718 -8.311C10.718 -9.274 11.056 -10.060 11.732 -10.668C12.407 -11.276 13.429 -11.723 14.795 -12.007L21.605 -13.463L21.605 -12.007C21.605 -10.565 21.310 -9.328 20.720 -8.294C20.130 -7.260 19.315 -6.466 18.273 -5.914C17.232 -5.361 16.012 -5.085 14.616 -5.085C13.347 -5.085 12.380 -5.367 11.715 -5.930Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 252): Layer.Path(
                Path(
                    "M17.315 0.672Q12.701 0.672 9.279 -1.266Q5.857 -3.203 3.959 -6.737Q2.061 -10.271 2.061 -15.008Q2.061 -19.745 3.959 -23.251Q5.857 -26.757 9.279 -28.722Q12.701 -30.688 17.315 -30.688Q21.303 -30.688 24.450 -29.282Q27.597 -27.877 29.562 -25.262Q31.528 -22.647 31.965 -18.939L23.307 -18.536Q22.904 -21.336 21.302 -22.764Q19.701 -24.192 17.315 -24.192Q14.168 -24.192 12.443 -21.773Q10.718 -19.353 10.718 -15.008Q10.718 -10.629 12.443 -8.210Q14.168 -5.791 17.315 -5.791Q19.735 -5.791 21.353 -7.252Q22.971 -8.713 23.307 -11.771L31.965 -11.435Q31.561 -7.728 29.629 -5.006Q27.697 -2.285 24.550 -0.806Q21.403 0.672 17.315 0.672Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 262): Layer.Path(
                Path(
                    "M17.215 0.672Q12.611 0.672 9.206 -1.266Q5.801 -3.203 3.931 -6.737Q2.061 -10.271 2.061 -15.008Q2.061 -19.745 3.931 -23.251Q5.801 -26.757 9.184 -28.722Q12.567 -30.688 17.125 -30.688Q21.593 -30.688 24.914 -28.734Q28.235 -26.779 30.038 -23.139Q31.841 -19.499 31.841 -14.448L31.841 -12.745L10.752 -12.745Q10.931 -9.195 12.695 -7.442Q14.459 -5.689 17.349 -5.689Q19.488 -5.689 20.927 -6.608Q22.367 -7.527 22.960 -9.363L31.427 -8.871Q30.217 -4.357 26.421 -1.842Q22.624 0.672 17.215 0.672ZM10.752 -17.897L23.263 -17.897Q23.095 -21.201 21.426 -22.831Q19.757 -24.461 17.125 -24.461Q14.515 -24.461 12.807 -22.747Q11.099 -21.033 10.752 -17.897Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 281): Layer.Path(
                Path(
                    "M17.147 9.072Q12.847 9.072 9.951 8.008Q7.056 6.944 5.354 5.034Q3.651 3.125 2.968 0.649L11.592 0.045Q12.062 1.512 13.300 2.346Q14.537 3.181 17.147 3.181Q20.137 3.181 21.739 1.758Q23.341 0.336 23.341 -2.777L23.341 -6.015Q22.277 -3.931 19.925 -2.666Q17.573 -1.400 14.661 -1.400Q10.976 -1.400 8.120 -3.214Q5.264 -5.029 3.662 -8.310Q2.061 -11.592 2.061 -15.993Q2.061 -20.317 3.651 -23.621Q5.241 -26.925 8.075 -28.806Q10.909 -30.688 14.571 -30.688Q17.875 -30.688 20.149 -29.232Q22.423 -27.776 23.565 -25.379L23.565 -30.016L31.808 -30.016L31.808 -2.957Q31.808 1.053 29.954 3.730Q28.101 6.407 24.802 7.739Q21.504 9.072 17.147 9.072ZM17.069 -7.593Q19.969 -7.593 21.677 -9.833Q23.385 -12.073 23.408 -16.061Q23.431 -18.704 22.663 -20.597Q21.896 -22.489 20.468 -23.509Q19.040 -24.528 17.069 -24.528Q14.056 -24.528 12.387 -22.221Q10.718 -19.913 10.718 -16.061Q10.718 -12.175 12.443 -9.884Q14.168 -7.593 17.069 -7.593Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 312): Layer.Path(
                Path(
                    "M11.513 -0.000Q7.863 -0.000 5.768 -1.848Q3.673 -3.696 3.673 -7.817L3.673 -39.760L12.073 -39.760L12.073 -8.713Q12.073 -7.414 12.701 -6.837Q13.328 -6.261 14.493 -6.261L16.497 -6.261L16.497 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 318): Layer.Path(
                Path(
                    "M12.073 -16.509C12.073 -18.935 12.547 -20.795 13.496 -22.086C14.445 -23.378 15.789 -24.024 17.528 -24.024C18.707 -24.024 19.635 -23.731 20.311 -23.145C20.987 -22.558 21.461 -21.707 21.734 -20.591C22.006 -19.475 22.143 -18.114 22.143 -16.509L22.143 -0.000L30.542 -0.000L30.542 -19.297C30.542 -21.612 30.139 -23.619 29.333 -25.317C28.526 -27.016 27.364 -28.336 25.844 -29.277C24.324 -30.218 22.482 -30.688 20.317 -30.688C18.674 -30.688 17.168 -30.386 15.798 -29.781C14.428 -29.176 13.282 -28.203 12.359 -26.863C12.002 -26.344 11.692 -25.756 11.432 -25.098L11.245 -30.016L3.673 -30.016L3.673 -0.000L12.073 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 324): Layer.Path(
                Path(
                    "M17.315 0.672Q12.723 0.672 9.290 -1.266Q5.857 -3.203 3.959 -6.737Q2.061 -10.271 2.061 -15.008Q2.061 -19.768 3.959 -23.274Q5.857 -26.779 9.290 -28.734Q12.723 -30.688 17.315 -30.688Q21.907 -30.688 25.329 -28.734Q28.750 -26.779 30.649 -23.274Q32.547 -19.768 32.547 -15.008Q32.547 -10.271 30.649 -6.737Q28.750 -3.203 25.329 -1.266Q21.907 0.672 17.315 0.672ZM17.315 -5.791Q20.463 -5.791 22.176 -8.210Q23.889 -10.629 23.889 -15.008Q23.889 -19.353 22.176 -21.789Q20.463 -24.225 17.315 -24.225Q14.168 -24.225 12.443 -21.789Q10.718 -19.353 10.718 -15.008Q10.718 -10.629 12.443 -8.210Q14.168 -5.791 17.315 -5.791Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 350): Layer.Path(
                Path(
                    "M12.073 -16.879C12.073 -18.387 12.325 -19.589 12.829 -20.485C13.333 -21.381 14.091 -22.032 15.103 -22.439C16.115 -22.847 17.401 -23.050 18.961 -23.050L21.717 -23.050L21.717 -30.016L19.006 -30.016C16.826 -30.016 15.116 -29.344 13.877 -28.000C13.019 -27.070 12.342 -25.736 11.850 -23.988L11.648 -30.016L3.673 -30.016L3.673 -0.000L12.073 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 354): Layer.Path(
                Path(
                    "M16.497 0.672Q11.671 0.672 8.563 -0.633Q5.455 -1.937 3.870 -4.222Q2.285 -6.507 2.061 -9.453L10.584 -9.755Q10.965 -7.605 12.325 -6.446Q13.686 -5.287 16.531 -5.287Q18.783 -5.287 19.964 -6.031Q21.145 -6.776 21.145 -8.288Q21.145 -9.229 20.697 -9.845Q20.249 -10.461 18.967 -10.931Q17.685 -11.401 15.199 -11.827Q10.483 -12.645 7.812 -13.787Q5.141 -14.929 4.054 -16.693Q2.968 -18.457 2.968 -21.079Q2.968 -25.391 6.328 -28.039Q9.688 -30.688 16.341 -30.688Q20.865 -30.688 23.761 -29.333Q26.656 -27.977 28.146 -25.642Q29.635 -23.307 29.848 -20.361L21.425 -20.025Q21.381 -21.425 20.804 -22.489Q20.227 -23.553 19.107 -24.141Q17.987 -24.729 16.229 -24.729Q14.011 -24.729 12.818 -23.817Q11.625 -22.904 11.625 -21.369Q11.625 -20.283 12.113 -19.578Q12.600 -18.872 13.798 -18.435Q14.997 -17.999 17.035 -17.685Q21.773 -17.024 24.573 -15.837Q27.373 -14.649 28.588 -12.829Q29.803 -11.009 29.803 -8.423Q29.803 -4.032 26.236 -1.680Q22.669 0.672 16.497 0.672Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 366): Layer.Path(
                Path(
                    "M20.351 -1.618C21.290 -2.472 22.032 -3.558 22.570 -4.884L22.703 -0.000L30.341 -0.000L30.341 -30.016L21.941 -30.016L21.941 -13.059C21.941 -10.700 21.470 -8.932 20.530 -7.756C19.589 -6.580 18.256 -5.992 16.531 -5.992C15.008 -5.992 13.885 -6.528 13.160 -7.599C12.435 -8.671 12.073 -10.364 12.073 -12.679L12.073 -30.016L3.673 -30.016L3.673 -10.685C3.673 -7.108 4.549 -4.321 6.300 -2.324C8.051 -0.327 10.469 0.672 13.552 0.672C16.405 0.672 18.671 -0.091 20.351 -1.618Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 385): Layer.Path(
                Path(
                    "M12.141 -0.000L1.165 -30.016L9.945 -30.016L17.057 -8.445L24.136 -30.016L32.917 -30.016L21.907 -0.000Z",
                    in: .zero)),
            Measure.Glyph.Shape(face: "Geist-Bold 56.0 2003265652=700", id: 490): Layer.Path(
                Path(
                    "M27.608 -9.016C27.608 -5.880 28.336 -3.593 29.792 -2.156C31.248 -0.719 33.525 -0.000 36.624 -0.000L43.904 -0.000L43.904 -6.272L39.704 -6.272C38.472 -6.272 37.548 -6.533 36.932 -7.056C36.316 -7.579 36.008 -8.568 36.008 -10.024L36.008 -23.744L43.904 -23.744L43.904 -30.016L36.008 -30.016L36.008 -37.072L27.608 -37.072L27.608 -30.016L15.512 -30.016L15.512 -37.072L7.112 -37.072L7.112 -30.016L2.296 -30.016L2.296 -23.744L7.112 -23.744L7.112 -9.016C7.112 -5.880 7.840 -3.593 9.296 -2.156C10.752 -0.719 13.029 -0.000 16.128 -0.000L23.408 -0.000L23.408 -6.272L19.208 -6.272C17.976 -6.272 17.052 -6.533 16.436 -7.056C15.820 -7.579 15.512 -8.568 15.512 -10.024L15.512 -23.744L27.608 -23.744Z",
                    in: .zero)),
        ]
    }
}
