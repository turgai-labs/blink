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

    /// A player drawing a scene on the page's canvas of this id. The showcase is given its picture's file, and its
    /// typeface either way a typeface can be given: the file's bytes, or when there are none, the file's address.
    @JS init(canvas: String, scene: String, fontURL: String, fontBytes: [UInt8], horizon: [UInt8])
        throws(JSException)
    {
        if scene == "showcase" {
            let font =
                fontBytes.isEmpty ? Typeface(name: "Geist", url: fontURL) : Typeface(name: "Geist", bytes: fontBytes)
            guard let font, let picture = ImageAsset(name: "horizon", bytes: horizon) else {
                preconditionFailure("the showcase's font or picture couldn't be read")
            }
            composition = Composition(
                Showcase(typeface: font, horizon: picture).scene, measure: .replaying(Measured.showcase))
        } else {
            composition = Composition(LineFollowing().scene, measure: .replaying(Measured.lineFollowing))
        }
        renderer = try CanvasRenderer(canvas: canvas)
        try renderer.register(composition.typefaces)
    }

    /// How long the scene lasts, in seconds.
    @JS var length: Double { composition.scene.length.seconds }
    @JS var width: Double { composition.scene.size.width.points }
    @JS var height: Double { composition.scene.size.height.points }

    /// Draws the scene as it is this many seconds in.
    @JS func draw(seconds: Double) throws(JSException) {
        try renderer.draw(composition.picture(at: Moment(seconds: seconds) ?? .start))
    }
}
