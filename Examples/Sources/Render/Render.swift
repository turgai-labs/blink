import ArgumentParser
import Blink
import BlinkCoreText
import BlinkLayout
import BlinkUI
import BlinkVideo
import DemoScenes
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Renders the demo into `out/`: videos, stills and sheets. The web pages are `Web`'s.
@main
struct Render: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Renders the demo into out/: videos, stills and sheets.")

    @Argument(help: "What to render; all of it when none is given.")
    var outputs: [Output] = Output.allCases

    func run() async throws { try await Output.render(outputs) }
}

/// What Render makes.
enum Output: String, CaseIterable, ExpressibleByArgument {
    /// The scene as an HEVC video, an HEVC video in Display P3 10-bit, and a ProRes video.
    case video
    /// Chosen frames of the demo and the gallery from Core Animation and from SwiftUI, to compare with each other and
    /// with the web.
    case compare
    /// A contact sheet, and a wedge of three glow sizes.
    case sheets
    /// A quick, rough video to check motion: half size, every other frame.
    case draft
    /// A clip playing, holding and playing on, with its sound, as a video, and chosen frames from Core Animation and
    /// SwiftUI.
    case playback
    /// The intro, Turgai filled with the steppe, as a video, and chosen frames from Core Animation and SwiftUI.
    case intro
    /// A ball that bounces a world into being, as a video, and chosen frames.
    case bounce

    static let out = URL(filePath: "out", directoryHint: .isDirectory)
    static let checkFrames = [60, 162, 210, 288, 342, 400, 450]
    static let galleryFrames = [30, 90, 120, 150, 210]
    static let playbackFrames = [60, 150, 180, 240, 330, 450]
    static let introFrames = [0, 45, 90, 135, 180, 225, 270, 315, 360, 400]

    /// Renders each output in turn, on the main actor, where Apple's renderers run and SwiftUI draws.
    @MainActor
    static func render(_ outputs: [Output]) async throws {
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let geist = try Demo.geist()
        for output in outputs { try await output.render(typeface: geist) }
    }

    @MainActor
    func render(typeface: Typeface) async throws {
        let renderer = try VideoRenderer()
        switch self {
        case .video:
            for (name, format) in [("demo", VideoRenderer.Format.hevc), ("demo-p3", .hevcP3), ("demo-prores", .proRes)]
            {
                let url = Self.out.appending(path: "\(name).\(format.fileExtension)")
                let started = ContinuousClock.now
                let frames = try await renderer.render(
                    Demo(label: "Core Animation", typeface: typeface).scene, to: url, format: format)
                print("\(url.lastPathComponent): \(frames) frames in \(ContinuousClock.now - started)")
            }
        case .compare:
            let scene = Demo(label: "Core Animation", typeface: typeface).scene
            let frames = Self.checkFrames.map { scene.frames[$0] }
            try await renderer.stills(scene, at: frames, to: Self.out.appending(path: "video"))
            try await Self.swiftUIStills(
                Demo(label: "SwiftUI", typeface: typeface).scene, at: frames, to: Self.out.appending(path: "ui"))
            let gallery = Gallery(typeface: typeface, horizon: try Gallery.horizon()).scene
            let galleryFrames = Self.galleryFrames.map { gallery.frames[$0] }
            try await renderer.stills(gallery, at: galleryFrames, to: Self.out.appending(path: "video/gallery"))
            try await Self.swiftUIStills(gallery, at: galleryFrames, to: Self.out.appending(path: "ui/gallery"))
            print(
                "stills of the demo's frames \(Self.checkFrames) and the gallery's \(Self.galleryFrames) in out/video and out/ui"
            )
        case .playback:
            let scene = Playback(typeface: typeface, clip: try Playback.clip()).scene
            let url = Self.out.appending(path: "playback.mp4")
            let started = ContinuousClock.now
            let count = try await renderer.render(scene, to: url, format: .hevc)
            print("\(url.lastPathComponent): \(count) frames in \(ContinuousClock.now - started)")
            let frames = Self.playbackFrames.map { scene.frames[$0] }
            try await renderer.stills(scene, at: frames, to: Self.out.appending(path: "video/playback"))
            try await Self.swiftUIStills(scene, at: frames, to: Self.out.appending(path: "ui/playback"))
            print("stills of the playback's frames \(Self.playbackFrames) in out/video/playback and out/ui/playback")
        case .intro:
            let scene = Intro(typeface: typeface, pictures: try Intro.steppe()).scene
            let url = Self.out.appending(path: "intro.mp4")
            let started = ContinuousClock.now
            let count = try await renderer.render(scene, to: url, format: .hevc)
            print("\(url.lastPathComponent): \(count) frames in \(ContinuousClock.now - started)")
            let frames = Self.introFrames.map { scene.frames[$0] }
            try await renderer.stills(scene, at: frames, to: Self.out.appending(path: "video/intro"))
            try await Self.swiftUIStills(scene, at: frames, to: Self.out.appending(path: "ui/intro"))
            print("stills of the intro's frames \(Self.introFrames) in out/video/intro and out/ui/intro")
        case .bounce:
            let scene = Bounce(typeface: typeface).scene
            let frames = try await renderer.render(scene, to: Self.out.appending(path: "bounce.mp4"), format: .hevc)
            let chosen = stride(from: 6, to: scene.frames.count, by: 6).map { scene.frames[$0] }
            try await renderer.stills(scene, at: chosen, to: Self.out.appending(path: "video/bounce"))
            print("bounce.mp4: \(frames) frames")
        case .draft:
            let url = Self.out.appending(path: "demo-draft.mp4")
            let started = ContinuousClock.now
            let frames = try await renderer.render(
                Demo(label: "Draft", typeface: typeface).scene, to: url, draft: .quick)
            print("\(url.lastPathComponent): \(frames) frames in \(ContinuousClock.now - started)")
        case .sheets:
            let scene = Demo(label: "Core Animation", typeface: typeface).scene
            try await renderer.sheet(
                scene, frames: stride(from: 0, to: scene.frames.count, by: 30).map { scene.frames[$0] }, columns: 4,
                to: Self.out.appending(path: "sheet.png"))
            try await renderer.wedge(
                [10, 22, 40].map { Demo(label: "glow \(Int($0.points))", typeface: typeface, glow: $0).scene },
                at: scene.frames[288],
                columns: 3,
                to: Self.out.appending(path: "wedge.png"))
            print("sheet.png, wedge.png")
        }
    }

    /// SwiftUI's own drawing of chosen frames, as PNG pictures.
    @MainActor
    static func swiftUIStills(_ scene: Blink.Scene, at frames: [Frame], to directory: URL) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let composition = Composition(scene, measure: .coreText)
        for frame in frames {
            // Its videos' frames decoded first, so the still is whole the moment it's drawn.
            let view = try await SceneView.ready(composition, at: frame)
            let renderer = ImageRenderer(
                content: view.frame(width: scene.size.width.points, height: scene.size.height.points))
            renderer.scale = 1
            guard let image = renderer.cgImage,
                let file = CGImageDestinationCreateWithURL(
                    directory.appending(path: "frame-\(String(format: "%04d", frame.index)).png") as CFURL,
                    UTType.png.identifier as CFString, 1, nil)
            else { throw VideoRenderer.Failure.image }
            CGImageDestinationAddImage(file, image, nil)
            guard CGImageDestinationFinalize(file) else { throw VideoRenderer.Failure.image }
        }
    }
}
