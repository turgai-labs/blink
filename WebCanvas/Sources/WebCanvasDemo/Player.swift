import Blink
import BlinkLayout
import BlinkWebCanvas
import JavaScriptKit
import WebCanvasScenes

/// The demo's scenes in a page, each played by a `CanvasPlayer`: what the page's buttons call.
@JS class Player {
    /// The scene's player, once its files are loaded.
    private var player: CanvasPlayer?
    private let canvas: String
    /// What the scene is made from: it's laid out for its size, and again, for the player alone, as it's loaded.
    private let made: Made
    private let seconds: Double
    private let points: Size

    private struct Made {
        let scene: String
        let (fontURL, horizonURL, clipURL): (String, String, String)
        let (fontBytes, horizonBytes, clipBytes): ([UInt8], [UInt8], [UInt8])
    }

    /// A player of a scene on the page's canvas of this id. The showcase's typeface and picture are given by their
    /// URLs, and with bytes for any, by its file instead; the clip scenes' video the same.
    @JS init(
        canvas: String, scene: String, fontURL: String, fontBytes: [UInt8], horizonURL: String, horizonBytes: [UInt8],
        clipURL: String, clipBytes: [UInt8]
    ) throws(JSException) {
        // What waits, as loading does, runs on the page's own loop from here on.
        CanvasPlayer.prepare()
        made = Made(
            scene: scene, fontURL: fontURL, horizonURL: horizonURL, clipURL: clipURL, fontBytes: fontBytes,
            horizonBytes: horizonBytes, clipBytes: clipBytes)
        let composition = Self.composition(of: made)
        (seconds, points, self.canvas) = (composition.scene.length.seconds, composition.scene.size, canvas)
    }

    private static func composition(of made: Made) -> Composition {
        let (scene, fontURL, horizonURL, clipURL) = (made.scene, made.fontURL, made.horizonURL, made.clipURL)
        let (fontBytes, horizonBytes, clipBytes) = (made.fontBytes, made.horizonBytes, made.clipBytes)
        if scene == "clip" || scene == "sound" {
            let clip = loaded { () throws(AssetFailure) in
                try clipBytes.isEmpty
                    ? Measured.clip(at: address(clipURL)) : VideoAsset(name: "demo", bytes: clipBytes)
            }
            return Composition(
                (scene == "clip" ? Clip(clip: clip).scene : Sounding(clip: clip).scene), measure: .replaying([]))
        } else if scene == "showcase" || scene == "soft" || scene == "glass" || scene == "letters" {
            let font = loaded { () throws(AssetFailure) in
                try fontBytes.isEmpty
                    ? Typeface(name: "Geist", url: address(fontURL)) : Typeface(name: "Geist", bytes: fontBytes)
            }
            let picture = loaded { () throws(AssetFailure) in
                try horizonBytes.isEmpty
                    ? Measured.horizon(at: address(horizonURL)) : ImageAsset(name: "horizon", bytes: horizonBytes)
            }
            return scene == "soft"
                ? Composition(Soft(typeface: font, horizon: picture).scene, measure: .replaying(Measured.soft))
                : scene == "glass"
                    ? Composition(Glassy(typeface: font, horizon: picture).scene, measure: .replaying(Measured.glassy))
                    : scene == "letters"
                        ? Composition(
                            Letters(typeface: font, horizon: picture).scene,
                            measure: .replaying(Measured.letters, outlines: Measured.letterOutlines))
                        : Composition(
                            Showcase(typeface: font, horizon: picture).scene, measure: .replaying(Measured.showcase))
        } else if scene == "pictures" || scene == "lines" {
            let picture = loaded { () throws(AssetFailure) in
                try horizonBytes.isEmpty
                    ? Measured.horizon(at: address(horizonURL)) : ImageAsset(name: "horizon", bytes: horizonBytes)
            }
            return Composition(
                scene == "lines" ? Lines(horizon: picture).scene : Pictures(horizon: picture).scene,
                measure: .replaying([]))
        } else if scene == "shapes" {
            return Composition(Shapes().scene, measure: .replaying([]))
        } else {
            return Composition(LineFollowing().scene, measure: .replaying(Measured.lineFollowing))
        }
    }

    /// Loads the scene's files and its sound: the page waits for it before playing.
    @JS func load() async throws(JSException) {
        player = try await CanvasPlayer.loaded(Self.composition(of: made), canvas: canvas)
    }

    @JS var length: Double { seconds }
    @JS var width: Double { points.width.points }
    @JS var height: Double { points.height.points }

    // What a player is asked is answered in the page's next turn: each of these is a promise there.

    @JS func play() async throws(JSException) { try await player?.play() }
    @JS func pause() async throws(JSException) { try await player?.pause() }
    /// Shows the scene as it is this many seconds in.
    @JS func seek(seconds: Double) async throws(JSException) { try await player?.seek(to: .seconds(seconds)) }
    /// How many seconds in the scene is.
    @JS func seconds() async throws(JSException) -> Double { try await player?.moment.seconds ?? 0 }
    @JS func isPlaying() async throws(JSException) -> Bool { await player?.isPlaying ?? false }
    /// Whether the picture last drawn was the scene's own, with every video's frame for its moment.
    @JS func isReady() async throws(JSException) -> Bool { await player?.isReady ?? false }
    /// Lets the scene's sound play: the page calls it from within a click or a key.
    @JS func allowSound() async throws(JSException) { try await player?.allowSound() }
    /// What the scene's sound would start from so many seconds in, four numbers each: when, from where in the clip,
    /// for how long of it, how fast.
    @JS func soundSchedule(seconds: Double) async throws(JSException) -> [Double] {
        await player?.soundSchedule(from: .seconds(seconds)).flatMap { $0 } ?? []
    }
}
