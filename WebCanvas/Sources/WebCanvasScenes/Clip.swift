public import Blink

/// A clip that plays, holds, runs back and plays on, without its sound: every way a video's moment can move.
public struct Clip {
    public let clip: VideoAsset

    public init(clip: VideoAsset) { self.clip = clip }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: 8, background: Color(sRGB: 0x09151e)) {
            Video(clip).size(Size(width: 960, height: 540))
                .currentTime(
                    Track(0).linear(to: 2.5, over: 2.5).hold(for: 1).linear(to: 1, over: 1.5).linear(to: 6, over: 3)
                )
                .muted()
                .at(Point(x: 640, y: 360))
        }
    }
}

/// A clip with its sound: it plays, holds a second, plays on, and its sound fades at the end.
public struct Sounding {
    public let clip: VideoAsset

    public init(clip: VideoAsset) { self.clip = clip }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: 7.5, background: Color(sRGB: 0x09151e)) {
            Video(clip).size(Size(width: 960, height: 540))
                .currentTime(Track(0).linear(to: 2.5, over: 2.5).hold(for: 1).linear(to: 6, over: 3.5))
                .volume(Track(1).hold(for: 6.5).linear(to: 0, over: 0.5))
                .at(Point(x: 640, y: 360))
        }
    }
}
