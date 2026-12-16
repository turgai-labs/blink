#if os(macOS)
    import Blink
    import BlinkCoreText
    import BlinkLayout
    import BlinkUI
    import BlinkVideo
    import BlinkWeb
    import Elementary
    import Foundation
    import ImageIO
    import SwiftUI
    import UniformTypeIdentifiers

    /// What the demo can make, each into `out/`: the shell around the scene.
    enum Command: String, CaseIterable {
        /// The scene as an HEVC video, an HEVC video in Display P3 10-bit, and a ProRes video.
        case video
        /// The scene as a web page: the video beside the SVG drawing, both looping.
        case web
        /// Chosen frames from each of the three outputs, side by side to compare.
        case compare
        /// A contact sheet, and a wedge of three glow sizes.
        case sheets
        /// A quick, rough video to check motion: half size, every other frame.
        case draft

        static let out = URL(filePath: "out", directoryHint: .isDirectory)
        static let checkFrames = [60, 162, 210, 288, 342]

        static func run(_ arguments: [String]) async throws {
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let commands = arguments.isEmpty ? allCases : arguments.compactMap(Command.init(rawValue:))
            guard !commands.isEmpty else {
                print("usage: BlinkDemo [\(allCases.map(\.rawValue).joined(separator: "|"))]...")
                return
            }
            let geist = try Demo.geist()
            for command in commands { try await command.run(typeface: geist) }
        }

        func run(typeface: Typeface) async throws {
            let renderer = try Video.Renderer()
            switch self {
            case .video:
                for (name, format) in [("demo", Video.Format.hevc), ("demo-p3", .hevcP3), ("demo-prores", .proRes)] {
                    let url = Self.out.appending(path: "\(name).\(format.fileExtension)")
                    let started = ContinuousClock.now
                    let frames = try await renderer.render(
                        Demo(label: "Core Animation", typeface: typeface).scene, to: url, format: format)
                    print("\(url.lastPathComponent): \(frames) frames in \(ContinuousClock.now - started)")
                }
            case .web:
                let page = Page(
                    composition: Composition(
                        Demo(label: "Web, no JavaScript", typeface: typeface).scene, measure: .coreText))
                try page.render().write(to: Self.out.appending(path: "demo.html"), atomically: true, encoding: .utf8)
                print("demo.html: \(page.render().utf8.count / 1024) KB")
            case .compare:
                let scene = Demo(label: "Core Animation", typeface: typeface).scene
                let frames = Self.checkFrames.map { scene.frames[$0] }
                try await renderer.stills(scene, at: frames, to: Self.out.appending(path: "video"))
                try await Self.swiftUIStills(
                    Demo(label: "SwiftUI", typeface: typeface).scene, at: frames, to: Self.out.appending(path: "ui"))
                print("stills of frames \(Self.checkFrames) in out/video and out/ui; out/demo.html for the web")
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
        static func swiftUIStills(_ scene: Blink.Scene, at frames: [Frame], to directory: URL) throws {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for frame in frames {
                let renderer = ImageRenderer(
                    content: SceneView(scene, at: frame).frame(
                        width: scene.size.width.points, height: scene.size.height.points))
                renderer.scale = 1
                guard let image = renderer.cgImage,
                    let file = CGImageDestinationCreateWithURL(
                        directory.appending(path: "frame-\(String(format: "%04d", frame.index)).png") as CFURL,
                        UTType.png.identifier as CFString, 1, nil)
                else { throw Video.Failure.image }
                CGImageDestinationAddImage(file, image, nil)
                guard CGImageDestinationFinalize(file) else { throw Video.Failure.image }
            }
        }
    }

    /// The web check: the video and the SVG drawing of one scene, side by side.
    struct Page: HTMLDocument {
        let composition: Composition

        var title: String { "Blink: one scene, two outputs" }
        var lang: String { "en" }
        var head: some HTML {
            meta(.name(.viewport), .content("width=device-width, initial-scale=1"))
            HTMLRaw(
                """
                <style>
                body { margin: 0; background: #09151e; color: #eef4f3; font: 500 17px system-ui, -apple-system, sans-serif; }
                main { max-width: 1500px; margin: 0 auto; padding: 32px; display: grid; gap: 24px; grid-template-columns: 1fr 1fr; }
                h1 { grid-column: 1 / -1; font-size: 28px; margin: 0; }
                figure { margin: 0; } figcaption { color: #a0b7bf; margin-top: 8px; }
                svg, video { width: 100%; height: auto; display: block; border-radius: 12px; }
                </style>
                """)
        }
        var body: some HTML {
            main {
                h1 { "One scene in Swift, drawn twice" }
                figure {
                    HTMLRaw("<video src=\"demo.mp4\" autoplay loop muted playsinline></video>")
                    figcaption { "Core Animation → demo.mp4" }
                }
                figure {
                    SceneSVG(composition)
                    figcaption { "SVG in this page, no JavaScript" }
                }
            }
        }
    }
#endif
