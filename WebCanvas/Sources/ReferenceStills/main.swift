import Blink
import BlinkVideo
import Foundation
import WebCanvasScenes

// Writes chosen frames of each scene as the video renderer draws them: `swift run ReferenceStills <folder>`.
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
let out = URL(filePath: CommandLine.arguments.dropFirst().first ?? "reference", directoryHint: .isDirectory)
let renderer = try VideoRenderer()
for (name, scene, seconds) in [
    ("line-following", LineFollowing().scene, [0.6, 1.5, 2.5]),
    ("showcase", Showcase(typeface: geist, horizon: horizon).scene, [0.5, 1.5, 2.5, 3.5]),
    ("clip", Clip(clip: clip).scene, [1.0, 3.0, 4.5, 6.5]),
] {
    let frames = seconds.map { scene.frame(at: Moment(seconds: $0) ?? .start) }
    try await renderer.stills(scene, at: frames, to: out.appending(path: name))
    print("\(name): frames \(frames.map(\.index))")
}
