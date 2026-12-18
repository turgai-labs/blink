#if os(macOS)
    package import Blink
    import Foundation

    /// A clip in a rounded frame: it plays, holds a second, plays on, and its sound fades at the end. Its picture and
    /// its sound follow the same course.
    package struct Playback {
        package let typeface: Typeface
        package let clip: VideoAsset

        package init(typeface: Typeface, clip: VideoAsset) { (self.typeface, self.clip) = (typeface, clip) }

        /// The examples' own clip: the demo's first six seconds, with a line spoken over it.
        package static func clip() throws -> VideoAsset {
            // Examples/Sources/DemoScenes/Playback.swift, three folders down from the examples' package.
            let examples = (0..<3).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
            let file = examples.appending(path: "Assets/Clips/demo.mp4")
            guard let asset = VideoAsset(name: "demo", bytes: [UInt8](try Data(contentsOf: file))) else {
                throw Failure.notAVideo(file)
            }
            return asset
        }

        enum Failure: Error { case notAVideo(URL) }

        static var ground: Color { Color(sRGB: 0x09151e) }
        static var muted: Color { Color(sRGB: 0xa0b7bf) }

        package var scene: Blink.Scene {
            Blink.Scene(size: Size(width: 1920, height: 1080), length: .seconds(8), background: Self.ground) {
                Stack(.vertical(alignment: .center), spacing: 36) {
                    // Its volume is on the clip's own time: it fades over the clip's last half second.
                    Video(clip).size(Size(width: 1280, height: 720))
                        .volume(Track(1).hold(for: .milliseconds(5500)).linear(to: 0, over: .milliseconds(500)))
                        .currentTime(
                            Track(Moment.start).linear(to: .milliseconds(2500), over: .milliseconds(2500))
                                .hold(for: .seconds(1)).linear(to: .seconds(6), over: .milliseconds(3500))
                        )
                        .mask { Box().radius(28) }
                    Text("Plays, holds a second, plays on").font(.custom(typeface, size: 34).weight(.medium))
                        .color(Self.muted)
                }
                .at(Point(x: 960, y: 540))
            }
        }
    }
#endif
