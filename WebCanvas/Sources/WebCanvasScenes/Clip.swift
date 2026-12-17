public import Blink

/// A clip that plays, holds, runs back and plays on: every way a video's moment can move.
public struct Clip {
    public let clip: VideoAsset

    public init(clip: VideoAsset) { self.clip = clip }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: 8, background: Color(sRGB: 0x09151e)) {
            Video(clip).size(Size(width: 960, height: 540))
                .currentTime(
                    Track(0).linear(to: 2.5, over: 2.5).hold(for: 1).linear(to: 1, over: 1.5).linear(to: 6, over: 3)
                )
                .at(Point(x: 640, y: 360))
        }
    }
}
