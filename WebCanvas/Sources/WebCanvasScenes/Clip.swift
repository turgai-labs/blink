public import Blink

/// A clip that plays, holds, runs back and plays on, without its sound: every way a video's moment can move.
public struct Clip {
    public let clip: VideoAsset

    public init(clip: VideoAsset) { self.clip = clip }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: .seconds(8), background: Color(sRGB: 0x09151e)) {
            Video(clip).size(Size(width: 960, height: 540)).muted()
                .currentTime(
                    Track(Moment.start).linear(to: .milliseconds(2500), over: .milliseconds(2500))
                        .hold(for: .seconds(1)).linear(to: .seconds(1), over: .milliseconds(1500))
                        .linear(to: .seconds(6), over: .seconds(3))
                )
                .at(Point(x: 640, y: 360))
        }
    }
}

/// A clip with its sound: it plays, holds a second, plays on, and its sound fades at the end.
public struct Sounding {
    public let clip: VideoAsset

    public init(clip: VideoAsset) { self.clip = clip }

    public var scene: Scene {
        Scene(size: Size(width: 1280, height: 720), length: .milliseconds(7500), background: Color(sRGB: 0x09151e)) {
            // Its volume is on the clip's own time: it fades over the clip's last half second.
            Video(clip).size(Size(width: 960, height: 540))
                .volume(Track(1).hold(for: .milliseconds(5500)).linear(to: 0, over: .milliseconds(500)))
                .currentTime(
                    Track(Moment.start).linear(to: .milliseconds(2500), over: .milliseconds(2500))
                        .hold(for: .seconds(1)).linear(to: .seconds(6), over: .milliseconds(3500))
                )
                .at(Point(x: 640, y: 360))
        }
    }
}
