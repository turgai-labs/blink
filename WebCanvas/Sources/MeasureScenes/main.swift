import Blink
import BlinkCoreText
import BlinkLayout
import Foundation
import WebCanvasScenes

// Lays each scene out with Core Text, writing down what layout asked and what Core Text answered, as Swift the demo
// is built with: `swift run MeasureScenes`, before the demo is built for the web.
func literal(_ distance: Distance?) -> String { distance.map { "Distance(clamping: \($0.points))" } ?? "nil" }

func source(of answers: [Measure.Answer], named name: String) -> String {
    let entries = answers.map { answer in
        let lines = answer.lines.map { line in
            """
                            Measure.Line(
                                \(String(reflecting: line.string)),
                                size: Size(width: Distance(clamping: \(line.size.width.points)), height: Distance(clamping: \(line.size.height.points))),
                                baseline: Distance(clamping: \(line.baseline.points)), offsets: \(line.offsets)),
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
    }

    """
let sources = blink.appending(path: "WebCanvas/Sources")
try file.write(to: sources.appending(path: "WebCanvasDemo/Measured.swift"), atomically: true, encoding: .utf8)
print(
    "measured \(lineFollowing.count + showcase.count + soft.count + glassy.count) texts into WebCanvasDemo/Measured.swift"
)
