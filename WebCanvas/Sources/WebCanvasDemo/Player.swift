import Blink
import BlinkLayout
import BlinkWebCanvas
import JavaScriptKit
import WebCanvasScenes

/// The demo's scenes in a page, each played by a `CanvasPlayer`: what the page's buttons call.
@JS class Player {
    private let player: CanvasPlayer

    /// A player of a scene on the page's canvas of this id. The showcase's typeface and picture are given by their
    /// URLs, and with bytes for any, by its file instead; the clip scenes' video the same.
    @JS init(
        canvas: String, scene: String, fontURL: String, fontBytes: [UInt8], horizonURL: String, horizonBytes: [UInt8],
        clipURL: String, clipBytes: [UInt8]
    ) throws(JSException) {
        let composition: Composition
        if scene == "clip" || scene == "sound" {
            let clip =
                clipBytes.isEmpty
                ? URL(string: clipURL).flatMap { Measured.clip(at: $0) } : VideoAsset(name: "demo", bytes: clipBytes)
            guard let clip else { preconditionFailure("the clip couldn't be read") }
            composition = Composition(
                (scene == "clip" ? Clip(clip: clip).scene : Sounding(clip: clip).scene), measure: .replaying([]))
        } else if scene == "showcase" || scene == "soft" || scene == "glass" || scene == "letters" {
            let font =
                fontBytes.isEmpty
                ? URL(string: fontURL).flatMap { Typeface(name: "Geist", url: $0) }
                : Typeface(name: "Geist", bytes: fontBytes)
            let picture =
                horizonBytes.isEmpty
                ? URL(string: horizonURL).flatMap { Measured.horizon(at: $0) }
                : ImageAsset(name: "horizon", bytes: horizonBytes)
            guard let font, let picture else { preconditionFailure("the showcase's font or picture couldn't be read") }
            composition =
                scene == "soft"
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
            let picture =
                horizonBytes.isEmpty
                ? URL(string: horizonURL).flatMap { Measured.horizon(at: $0) }
                : ImageAsset(name: "horizon", bytes: horizonBytes)
            guard let picture else { preconditionFailure("the picture couldn't be read") }
            composition = Composition(
                scene == "lines" ? Lines(horizon: picture).scene : Pictures(horizon: picture).scene,
                measure: .replaying([]))
        } else if scene == "shapes" {
            composition = Composition(Shapes().scene, measure: .replaying([]))
        } else {
            composition = Composition(LineFollowing().scene, measure: .replaying(Measured.lineFollowing))
        }
        player = try CanvasPlayer(composition, canvas: canvas)
    }

    /// Loads the scene's files and its sound: the page waits for it before playing.
    @JS func load() async throws(JSException) { try await player.load() }

    @JS var length: Double { player.composition.scene.length.seconds }
    @JS var width: Double { player.composition.scene.size.width.points }
    @JS var height: Double { player.composition.scene.size.height.points }

    @JS func play() throws(JSException) { try player.play() }
    @JS func pause() throws(JSException) { try player.pause() }
    /// Shows the scene as it is this many seconds in.
    @JS func seek(seconds: Double) throws(JSException) { try player.seek(to: .seconds(seconds)) }
    /// How many seconds in the scene is.
    @JS func seconds() throws(JSException) -> Double { try player.moment.seconds }
    @JS func isPlaying() -> Bool { player.isPlaying }
    /// Whether the picture last drawn was the scene's own, with every video's frame for its moment.
    @JS func isReady() -> Bool { player.isReady }
    /// Lets the scene's sound play: the page calls it from within a click or a key.
    @JS func allowSound() throws(JSException) { try player.allowSound() }
    /// What the scene's sound would start from so many seconds in, four numbers each: when, from where in the clip,
    /// for how long of it, how fast.
    @JS func soundSchedule(seconds: Double) -> [Double] {
        player.soundSchedule(from: .seconds(seconds)).flatMap { $0 }
    }
}
