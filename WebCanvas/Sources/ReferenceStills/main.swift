import Blink
import BlinkCoreText
import BlinkLayout
import BlinkUI
import BlinkVideo
import BlinkWeb
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import WebCanvasScenes

// Writes chosen frames of each scene as the video and SwiftUI outputs draw them, and each scene as SVG:
// `swift run ReferenceStills <folder>`.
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
    ("soft", Soft(typeface: geist, horizon: horizon).scene, [0.2, 2.8]),
    ("glass", Glassy(typeface: geist, horizon: horizon).scene, [0.0, 1.5]),
    ("glass-motion", GlassMotion(typeface: geist, horizon: horizon).scene, [0.0, 1.5, 2.9]),
    ("shapes", Shapes().scene, [0.2, 0.9, 1.1, 1.7]),
    ("pictures", Pictures(horizon: horizon).scene, [0.2, 0.9, 1.1, 1.7]),
    ("lines", Lines(horizon: horizon).scene, [0.2, 0.9, 1.1, 1.7]),
    ("letters", Letters(typeface: geist, horizon: horizon).scene, [0.2, 0.9, 1.1, 1.7]),
    ("glass-shapes", GlassShapes(typeface: geist, horizon: horizon).scene, [1.0]),
] {
    let frames = seconds.map { scene.frame(at: .seconds($0)) }
    try await renderer.stills(scene, at: frames, to: out.appending(path: name))
    // The same frames as SwiftUI draws them, and the scene as SVG in a page of its own.
    let composition = Composition(scene, measure: .coreText)
    let ui = out.appending(path: "\(name)-ui")
    try FileManager.default.createDirectory(at: ui, withIntermediateDirectories: true)
    for frame in frames {
        let view = try await SceneView.ready(composition, at: frame)
        let image = ImageRenderer(content: view.frame(width: scene.size.width.points, height: scene.size.height.points))
        image.scale = 1
        guard let picture = image.cgImage,
            let file = CGImageDestinationCreateWithURL(
                ui.appending(path: "frame-\(String(format: "%04d", frame.index)).png") as CFURL,
                UTType.png.identifier as CFString, 1, nil)
        else { fatalError("SwiftUI drew no picture") }
        CGImageDestinationAddImage(file, picture, nil)
        guard CGImageDestinationFinalize(file) else { fatalError("the picture couldn't be written") }
    }
    if composition.videos.isEmpty {
        let page =
            "<!doctype html><meta charset=\"utf-8\"><body style=\"margin:0\">\(SVGRenderer.drawing(of: composition))"
        try page.write(to: out.appending(path: "\(name).html"), atomically: true, encoding: .utf8)
    }
    print("\(name): frames \(frames.map(\.index))")
}
