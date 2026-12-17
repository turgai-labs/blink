import Blink
import BlinkLayout
import BlinkWebCanvas
import JavaScriptKit
import WebCanvasScenes

/// A scene in a page: laid out once from Core Text's recorded measures, and drawn on a canvas at any moment the page
/// asks for. The page owns the clock.
@JS class Player {
    private let composition: Composition
    private let renderer: CanvasRenderer

    /// A player drawing a scene on the page's canvas of this id. The showcase's typeface and picture are given by
    /// their URLs, and with bytes for any, by its file instead; the clip scene's video the same.
    @JS init(
        canvas: String, scene: String, fontURL: String, fontBytes: [UInt8], horizonURL: String, horizonBytes: [UInt8],
        clipURL: String, clipBytes: [UInt8]
    ) throws(JSException) {
        if scene == "clip" {
            let clip =
                clipBytes.isEmpty
                ? URL(string: clipURL).flatMap { Measured.clip(at: $0) } : VideoAsset(name: "demo", bytes: clipBytes)
            guard let clip else { preconditionFailure("the clip couldn't be read") }
            composition = Composition(Clip(clip: clip).scene, measure: .replaying([]))
        } else if scene == "showcase" {
            let font =
                fontBytes.isEmpty
                ? URL(string: fontURL).flatMap { Typeface(name: "Geist", url: $0) }
                : Typeface(name: "Geist", bytes: fontBytes)
            let picture =
                horizonBytes.isEmpty
                ? URL(string: horizonURL).flatMap { Measured.horizon(at: $0) }
                : ImageAsset(name: "horizon", bytes: horizonBytes)
            guard let font, let picture else { preconditionFailure("the showcase's font or picture couldn't be read") }
            composition = Composition(
                Showcase(typeface: font, horizon: picture).scene, measure: .replaying(Measured.showcase))
        } else {
            composition = Composition(LineFollowing().scene, measure: .replaying(Measured.lineFollowing))
        }
        renderer = try CanvasRenderer(canvas: canvas)
    }

    /// Loads the scene's files: the page waits for it before drawing.
    @JS func load() async throws(JSException) { try await renderer.load(composition) }

    /// Whether the scene's files have loaded.
    @JS func isReady() throws(JSException) -> Bool { try renderer.isReady }

    /// How long the scene lasts, in seconds.
    @JS var length: Double { composition.scene.length.seconds }
    @JS var width: Double { composition.scene.size.width.points }
    @JS var height: Double { composition.scene.size.height.points }

    /// Draws the scene as it is this many seconds in.
    @JS func draw(seconds: Double) throws(JSException) {
        try renderer.draw(composition.picture(at: Moment(seconds: seconds) ?? .start))
    }
}
