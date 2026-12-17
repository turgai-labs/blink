import Blink
import BlinkVideo
import Foundation
import WebCanvasScenes

// Writes chosen frames of each scene as the video renderer draws them: `swift run ReferenceStills <folder>`.
let package = (0..<3).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
guard
    let horizon = ImageAsset(
        name: "horizon", bytes: [UInt8](try Data(contentsOf: package.appending(path: "web/horizon.png"))))
else { fatalError("web/horizon.png isn't a picture") }
let out = URL(filePath: CommandLine.arguments.dropFirst().first ?? "reference", directoryHint: .isDirectory)
let renderer = try VideoRenderer()
for (name, scene, seconds) in [
    ("line-following", LineFollowing().scene, [0.6, 1.5, 2.5]),
    ("showcase", Showcase(horizon: horizon).scene, [0.5, 1.5, 2.5, 3.5]),
] {
    let frames = seconds.map { scene.frame(at: Moment(seconds: $0) ?? .start) }
    try await renderer.stills(scene, at: frames, to: out.appending(path: name))
    print("\(name): frames \(frames.map(\.index))")
}
