import Blink
import BlinkLayout
import BlinkWebCanvas
import JavaScriptKit
import WebCanvasScenes

/// Defines the `blink-scene` tag for the demo's page: each scene by its name, its files by their URLs, as a site's
/// own are, relative to the page.
@JS func defineSceneElements() throws(JSException) {
    try SceneElements.define("blink-scene") { name in
        let font = URL(string: "../../Fonts/Geist/Geist%5Bwght%5D.ttf").flatMap { Typeface(name: "Geist", url: $0) }
        let horizon = URL(string: "../../Examples/Assets/horizon.png").flatMap { Measured.horizon(at: $0) }
        let clip = URL(string: "../../Examples/Assets/Clips/demo.mp4").flatMap { Measured.clip(at: $0) }
        guard let font, let horizon, let clip else { return nil }
        switch name {
        case "line-following": return Composition(LineFollowing().scene, measure: .replaying(Measured.lineFollowing))
        case "showcase":
            return Composition(
                Showcase(typeface: font, horizon: horizon).scene, measure: .replaying(Measured.showcase))
        case "soft":
            return Composition(Soft(typeface: font, horizon: horizon).scene, measure: .replaying(Measured.soft))
        case "glass":
            return Composition(Glassy(typeface: font, horizon: horizon).scene, measure: .replaying(Measured.glassy))
        case "letters":
            return Composition(
                Letters(typeface: font, horizon: horizon).scene,
                measure: .replaying(Measured.letters, outlines: Measured.letterOutlines))
        case "shapes": return Composition(Shapes().scene, measure: .replaying([]))
        case "pictures": return Composition(Pictures(horizon: horizon).scene, measure: .replaying([]))
        case "lines": return Composition(Lines(horizon: horizon).scene, measure: .replaying([]))
        case "clip": return Composition(Clip(clip: clip).scene, measure: .replaying([]))
        case "sound": return Composition(Sounding(clip: clip).scene, measure: .replaying([]))
        default: return nil
        }
    }
}
