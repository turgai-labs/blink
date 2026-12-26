public import BlinkLayout
internal import JavaScriptEventLoop
public import JavaScriptKit

/// A tag a page plays scenes with, as a custom element: `<blink-scene scene="intro">`. The element makes a canvas of
/// its own, as big as the scene and as wide as the element, loads the scene named and plays it in a loop, or once and
/// holds its end with `playing="once"`, with its sound once the viewer has done something in the page. Taken out of the
/// page, it stops. Scenes are Swift an app is built with, so the app says which scene a name means.
@JS public final class SceneElements {
    private let scene: (String) -> sending Composition?
    /// The players of the elements in the page, by the number the page gives each.
    private var players: [Int: CanvasPlayer] = [:]
    /// How many times each element has been given a scene or taken out: a scene that finishes loading after its
    /// element has moved on isn't played.
    private var turns: [Int: Int] = [:]

    private init(_ scene: @escaping (String) -> sending Composition?) { self.scene = scene }

    /// Defines a tag for the page, whose `scene` attribute names the scene an element of it plays.
    public static func define(_ tag: String, scenes: @escaping (String) -> sending Composition?) throws(JSException) {
        // An element's scene loads in a task, which runs on the page's own loop.
        JavaScriptEventLoop.installGlobalExecutor()
        try defineSceneElement(tag, SceneElements(scenes))
    }

    /// An element came into the page: it gets a canvas, and its scene is loaded and played. The element is asked for
    /// here, by its number, so it and its canvas are the player's alone from the start.
    @JS func connect(id: Int) async throws(JSException) {
        let element = try sceneElement(id)
        guard let name = try element.getAttribute("scene"), let composition = scene(name) else {
            return try pageConsole.error("Blink: an element names no scene this page has")
        }
        let canvas = try pageDocument.createElement("canvas")
        try canvas.setWidth(composition.scene.size.width.points)
        try canvas.setHeight(composition.scene.size.height.points)
        try canvas.setAttribute("style", "display:block;width:100%;height:auto")
        let root: ShadowRoot
        if let made = try element.shadowRoot {
            root = made
        } else {
            root = try element.attachShadow(ShadowOptions(mode: "open"))
        }
        try root.replaceChildren(canvas)
        let playing: Playing = try element.getAttribute("playing") == "once" ? .once : .loop
        let turn = (turns[id] ?? 0) + 1
        turns[id] = turn
        let player = try await CanvasPlayer.loaded(composition, playing: playing, on: canvas)
        // Still the element's: it wasn't taken out, or given another scene, while this one loaded.
        guard turns[id] == turn else { return try await player.close() }
        players[id] = player
        try await player.play()
    }

    /// An element left the page: its scene stops.
    @JS func disconnect(id: Int) async throws(JSException) {
        turns[id] = (turns[id] ?? 0) + 1
        try await players.removeValue(forKey: id)?.close()
    }

    /// The viewer did something in the page: sound may play.
    @JS func allowSound() async throws(JSException) {
        for player in players.values { try await player.allowSound() }
    }
}

@JSFunction(from: .snippet("/JavaScript/scene-element.js"))
func defineSceneElement(_ name: String, _ scenes: SceneElements) throws(JSException)

/// The element of the tag the page gave a number.
@JSFunction(from: .snippet("/JavaScript/scene-element.js"))
func sceneElement(_ id: Int) throws(JSException) -> HostElement

/// An element of the tag, in the page.
@JSClass struct HostElement {
    @JSFunction func getAttribute(_ name: String) throws(JSException) -> String?
    /// What it shows, kept apart from the page's own elements and styles; none before it's made.
    @JSGetter var shadowRoot: ShadowRoot?
    @JSFunction func attachShadow(_ options: ShadowOptions) throws(JSException) -> ShadowRoot
}

@JS struct ShadowOptions {
    var mode: String
}

@JSClass struct ShadowRoot {
    @JSFunction func replaceChildren(_ canvas: CanvasElement) throws(JSException)
}
