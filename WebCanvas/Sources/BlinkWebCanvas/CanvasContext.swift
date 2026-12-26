public import JavaScriptKit

/// A browser's 2D canvas context, the calls of it Blink draws with: `canvas.getContext("2d")`.
@JSClass public struct CanvasContext {
    @JSFunction public func save() throws(JSException)
    @JSFunction public func restore() throws(JSException)
    @JSFunction public func setTransform(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ e: Double, _ f: Double)
        throws(JSException)
    @JSFunction public func translate(_ x: Double, _ y: Double) throws(JSException)
    @JSFunction public func rotate(_ angle: Double) throws(JSException)
    @JSFunction public func fillRect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) throws(JSException)
    @JSFunction public func beginPath() throws(JSException)
    @JSFunction public func closePath() throws(JSException)
    @JSFunction public func moveTo(_ x: Double, _ y: Double) throws(JSException)
    @JSFunction public func lineTo(_ x: Double, _ y: Double) throws(JSException)
    @JSFunction public func quadraticCurveTo(_ cx: Double, _ cy: Double, _ x: Double, _ y: Double) throws(JSException)
    @JSFunction public func bezierCurveTo(
        _ c1x: Double, _ c1y: Double, _ c2x: Double, _ c2y: Double, _ x: Double, _ y: Double
    ) throws(JSException)
    @JSFunction public func roundRect(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double)
        throws(JSException)
    @JSFunction public func fill() throws(JSException)
    @JSFunction public func stroke() throws(JSException)
    @JSFunction public func fillText(_ text: String, _ x: Double, _ y: Double) throws(JSException)
    @JSFunction public func setLineDash(_ segments: [Double]) throws(JSException)
    @JSFunction public func clearRect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) throws(JSException)
    @JSFunction func createLinearGradient(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double) throws(JSException)
        -> CanvasGradient
    @JSSetter(jsName: "fillStyle") func setFillGradient(_ value: CanvasGradient) throws(JSException)
    @JSSetter(jsName: "strokeStyle") func setStrokeGradient(_ value: CanvasGradient) throws(JSException)
    @JSFunction(jsName: "createPattern") func createImagePattern(_ image: CanvasImage, _ repetition: String)
        throws(JSException) -> CanvasPattern
    @JSFunction(jsName: "createPattern") func createFramePattern(_ frame: VideoFrame, _ repetition: String)
        throws(JSException) -> CanvasPattern
    @JSSetter(jsName: "fillStyle") func setFillPattern(_ value: CanvasPattern) throws(JSException)
    @JSSetter(jsName: "strokeStyle") func setStrokePattern(_ value: CanvasPattern) throws(JSException)
    @JSFunction(jsName: "drawImage") func drawImage(
        _ image: CanvasImage, _ x: Double, _ y: Double, _ width: Double, _ height: Double
    ) throws(JSException)
    @JSFunction(jsName: "drawImage") func drawFrame(
        _ frame: VideoFrame, _ x: Double, _ y: Double, _ width: Double, _ height: Double
    ) throws(JSException)
    @JSSetter public func setGlobalCompositeOperation(_ value: String) throws(JSException)
    @JSFunction(jsName: "drawImage") func drawCanvasScaled(
        _ canvas: CanvasElement, _ x: Double, _ y: Double, _ width: Double, _ height: Double
    ) throws(JSException)
    /// A part of a canvas, drawn into a part of this one.
    @JSFunction(jsName: "drawImage") func drawCanvasPart(
        _ canvas: CanvasElement, _ fromX: Double, _ fromY: Double, _ fromWidth: Double, _ fromHeight: Double,
        _ x: Double, _ y: Double, _ width: Double, _ height: Double
    ) throws(JSException)
    /// What's drawn casts a soft copy of its shape in this colour: transparent for none.
    @JSSetter func setShadowColor(_ value: String) throws(JSException)
    /// How soft the copy is: about twice a Gaussian blur's standard deviation.
    @JSSetter func setShadowBlur(_ value: Double) throws(JSException)
    @JSSetter func setShadowOffsetX(_ value: Double) throws(JSException)
    @JSSetter func setShadowOffsetY(_ value: Double) throws(JSException)
    /// A CSS filter on what's drawn, `none` for none. Not every browser's canvas has it: see `CanvasFilters`.
    @JSSetter func setFilter(_ value: String) throws(JSException)
    @JSSetter public func setGlobalAlpha(_ value: Double) throws(JSException)
    @JSSetter public func setFillStyle(_ value: String) throws(JSException)
    @JSSetter public func setStrokeStyle(_ value: String) throws(JSException)
    @JSSetter public func setLineWidth(_ value: Double) throws(JSException)
    @JSSetter public func setLineCap(_ value: String) throws(JSException)
    @JSSetter public func setLineJoin(_ value: String) throws(JSException)
    @JSSetter public func setLineDashOffset(_ value: Double) throws(JSException)
    @JSSetter public func setFont(_ value: String) throws(JSException)
    @JSSetter public func setTextAlign(_ value: String) throws(JSException)
    @JSSetter public func setTextBaseline(_ value: String) throws(JSException)
    @JSFunction public func scale(_ x: Double, _ y: Double) throws(JSException)
    @JSFunction func measureText(_ text: String) throws(JSException) -> TextMetrics
    /// Room added after each character, as CSS writes a length: `1.5px`.
    @JSSetter func setLetterSpacing(_ value: String) throws(JSException)
}

/// How wide a browser sets a line of text, at the context's font.
@JSClass struct TextMetrics {
    @JSGetter var width: Double
}

/// Colours along a line, to fill with.
@JSClass struct CanvasGradient {
    @JSFunction func addColorStop(_ offset: Double, _ color: String) throws(JSException)
}

/// A picture to fill or stroke with.
@JSClass struct CanvasPattern {
    @JSFunction func setTransform(_ transform: PatternTransform) throws(JSException)
}

/// Where a pattern is drawn: a matrix, as the canvas's own `setTransform` takes one.
@JS struct PatternTransform {
    var a: Double
    var b: Double
    var c: Double
    var d: Double
    var e: Double
    var f: Double
}

/// A `<canvas>` element: the page's, or one made to draw a layer on before it's shown.
@JSClass struct CanvasElement {
    @JSFunction func getContext(_ kind: String, _ options: CanvasContextOptions) throws(JSException) -> CanvasContext
    @JSSetter func setWidth(_ value: Double) throws(JSException)
    @JSSetter func setHeight(_ value: Double) throws(JSException)
    @JSFunction func setAttribute(_ name: String, _ value: String) throws(JSException)
}

/// How a canvas keeps its colours.
@JS struct CanvasContextOptions {
    var colorSpace: String
}

@JSClass struct PageDocument {
    @JSFunction func getElementById(_ id: String) throws(JSException) -> CanvasElement
    @JSFunction func createElement(_ tag: String) throws(JSException) -> CanvasElement
    /// The typefaces the page has, of its own and registered.
    @JSGetter var fonts: FontFaceSet
}

@JSGetter(jsName: "document", from: .global) var pageDocument: PageDocument

/// A typeface under a name, from an address written as CSS does: `url("…")`.
@JSClass(from: .global) struct FontFace {
    @JSFunction init(_ family: String, _ source: String, _ descriptors: FontFaceDescriptors) throws(JSException)
    /// Starts loading it, answering with a promise of it loaded.
    @JSFunction func load() throws(JSException) -> JSObject
}

@JS struct FontFaceDescriptors {
    /// The weights the file has, as CSS writes a range.
    var weight: String
}

@JSClass struct FontFaceSet {
    @JSFunction func add(_ face: FontFace) throws(JSException)
}

/// A picture the page loads: an `<img>` that's in no page.
@JSClass(jsName: "Image", from: .global) struct CanvasImage {
    @JSFunction init() throws(JSException)
    @JSSetter func setSrc(_ value: String) throws(JSException)
    /// Answers with a promise of it loaded and decoded, which fails when it isn't a picture.
    @JSFunction func decode() throws(JSException) -> JSObject
}

/// A file's bytes as the page holds them, and the address the page gives them, to load them as it loads any file.
@JSClass(from: .global) struct Blob {
    @JSFunction init(_ parts: [JSTypedArray<UInt8>], _ options: BlobOptions) throws(JSException)
}

@JS struct BlobOptions {
    var type: String
}

@JSClass(jsName: "URL", from: .global) struct PageURL {
    @JSFunction static func createObjectURL(_ blob: Blob) throws(JSException) -> String
    /// Lets go of the bytes an address was made for: what's loaded from it already stays.
    @JSFunction static func revokeObjectURL(_ address: String) throws(JSException)
}
