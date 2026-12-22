import Blink
import BlinkCoreText
import BlinkLayout
import Foundation
import WebCanvasScenes

// Lays each scene out with Core Text, writing down what layout asked and what Core Text answered, as Swift the demo
// is built with: `swift run MeasureScenes`, before the demo is built for the web.
func literal(_ distance: Distance?) -> String { distance.map { "Distance(clamping: \($0.points))" } ?? "nil" }

/// A scene's answers; with the glyphs its lines are drawn with, for one whose letters are painted as shapes.
func source(of answers: [Measure.Answer], named name: String, glyphs: Bool = false) -> String {
    let entries = answers.map { answer in
        let lines = answer.lines.map { line in
            """
                            Measure.Line(
                                \(String(reflecting: line.string)),
                                size: Size(width: Distance(clamping: \(line.size.width.points)), height: Distance(clamping: \(line.size.height.points))),
                                baseline: Distance(clamping: \(line.baseline.points)), offsets: \(line.offsets)\(glyphs ? ", glyphs: [\(line.glyphs.map(literal).joined(separator: ", "))]" : "")),
            """
        }.joined(separator: "\n")
        return """
                    Measure.Answer(
                        string: \(String(reflecting: answer.string)), typeface: \(answer.typeface.map { String(reflecting: $0) } ?? "nil"),
                        size: Distance(clamping: \(answer.size.points)), weight: Font.Weight(clamping: \(answer.weight.value)),
                        width: \(literal(answer.width)),
                        lines: [
            \(lines)
                        ]),
            """
    }.joined(separator: "\n")
    return """
            /// \(name)'s text, as Core Text measured it.
            static var \(name): [Measure.Answer] {
                [
        \(entries)
                ]
            }
        """
}

func literal(_ shape: Measure.Glyph.Shape) -> String {
    "Measure.Glyph.Shape(face: \(String(reflecting: shape.face)), id: \(shape.id))"
}
func literal(_ glyph: Measure.Glyph) -> String {
    "Measure.Glyph(\(literal(glyph.shape)), at: Point(x: \(glyph.position.x), y: \(glyph.position.y)))"
}
/// Glyphs' outlines, each as SVG path data.
func source(of outlines: [Measure.Glyph.Shape: Layer.Path], named name: String) -> String {
    func point(_ point: Point) -> String {
        [point.x, point.y].map { String(format: "%.3f", $0) }.joined(separator: " ")
    }
    func data(_ path: Layer.Path) -> String {
        "M" + point(path.start)
            + path.segments.map {
                switch $0 {
                case .move(let to): "M" + point(to)
                case .line(let to): "L" + point(to)
                case .quadratic(let control, let to): "Q" + point(control) + " " + point(to)
                case .cubic(let control1, let control2, let to):
                    "C" + point(control1) + " " + point(control2) + " " + point(to)
                case .close: "Z"
                }
            }.joined()
    }
    let entries = outlines.sorted { ($0.key.face, $0.key.id) < ($1.key.face, $1.key.id) }.map {
        "            \(literal($0.key)): Layer.Path(Path(\"\(data($0.value))\", in: .zero)),"
    }
    return """
            /// The outlines of the letters painted as shapes, as Core Text drew them.
            static var \(name): [Measure.Glyph.Shape: Layer.Path] {
                [
        \(entries.joined(separator: "\n"))
                ]
            }
        """
}

// WebCanvas/Sources/<target>/main.swift, four folders down from Blink's repository, whose font and picture these are.
let blink = (0..<4).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
guard
    let geist = Typeface(
        name: "Geist", bytes: [UInt8](try Data(contentsOf: blink.appending(path: "Fonts/Geist/Geist[wght].ttf")))),
    let horizon = ImageAsset(
        name: "horizon", bytes: [UInt8](try Data(contentsOf: blink.appending(path: "Examples/Assets/horizon.png"))))
else { fatalError("the font or the picture couldn't be read") }

guard
    let clip = VideoAsset(
        name: "demo", bytes: [UInt8](try Data(contentsOf: blink.appending(path: "Examples/Assets/Clips/demo.mp4"))))
else { fatalError("the clip couldn't be read") }

func measured(_ scene: Blink.Scene) -> [Measure.Answer] {
    let record = Measure.Record()
    _ = Composition(scene, measure: Measure.coreText.recording(into: record))
    return record.answers
}
let (lineFollowing, showcase) = (
    measured(LineFollowing().scene), measured(Showcase(typeface: geist, horizon: horizon).scene)
)
let soft = measured(Soft(typeface: geist, horizon: horizon).scene)
let glassy = measured(Glassy(typeface: geist, horizon: horizon).scene)
let letters = Measure.Record()
_ = Composition(
    Letters(typeface: geist, horizon: horizon).scene, measure: Measure.coreText.recording(into: letters))
let file = """
    // Written by `swift run MeasureScenes`: don't edit.
    import Blink
    import BlinkLayout

    enum Measured {
        /// The clip at a URL, with what its file says.
        static func clip(at url: URL) -> VideoAsset? {
            Length(
                Duration(
                    secondsComponent: \(clip.length.duration.components.seconds),
                    attosecondsComponent: \(clip.length.duration.components.attoseconds))
            ).flatMap {
                VideoAsset(
                    name: "demo", url: url, container: .\(clip.container),
                    pixels: (width: \(clip.pixels.width), height: \(clip.pixels.height)), length: $0,
                    hasSound: \(clip.hasSound))
            }
        }

        /// The horizon picture at a URL, with what its file says.
        static func horizon(at url: URL) -> ImageAsset? {
            ImageAsset(
                name: "horizon", url: url, format: .\(horizon.format),
                pixels: (width: \(horizon.pixels.width), height: \(horizon.pixels.height)))
        }

    \(source(of: lineFollowing, named: "lineFollowing"))

    \(source(of: showcase, named: "showcase"))

    \(source(of: soft, named: "soft"))

    \(source(of: glassy, named: "glassy"))

    \(source(of: letters.answers, named: "letters", glyphs: true))

    \(source(of: letters.outlines, named: "letterOutlines"))
    }

    """
let sources = blink.appending(path: "WebCanvas/Sources")
try file.write(to: sources.appending(path: "WebCanvasDemo/Measured.swift"), atomically: true, encoding: .utf8)
print(
    "measured \(lineFollowing.count + showcase.count + soft.count + glassy.count + letters.answers.count) texts into WebCanvasDemo/Measured.swift"
)
