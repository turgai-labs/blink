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
    @JSFunction(jsName: "drawImage") func drawImage(
        _ image: CanvasImage, _ x: Double, _ y: Double, _ width: Double, _ height: Double
    ) throws(JSException)
    @JSFunction(jsName: "drawImage") func drawCanvas(_ canvas: CanvasElement, _ x: Double, _ y: Double)
        throws(JSException)
    @JSSetter public func setGlobalCompositeOperation(_ value: String) throws(JSException)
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
}

/// Colours along a line, to fill with.
@JSClass struct CanvasGradient {
    @JSFunction func addColorStop(_ offset: Double, _ color: String) throws(JSException)
}

/// A picture the page has decoded, ready to draw: an `ImageBitmap` or an `<img>`.
@JSClass struct CanvasImage {}

/// The picture the page loaded under an asset's name. The page gives this: it fetches and decodes pictures before a
/// scene is drawn.
@JSFunction func loadedImage(_ name: String) throws(JSException) -> CanvasImage

/// A `<canvas>` element: the page's, or one made to draw a layer on before it's shown.
@JSClass struct CanvasElement {
    @JSFunction func getContext(_ kind: String, _ options: CanvasContextOptions) throws(JSException) -> CanvasContext
    @JSSetter func setWidth(_ value: Double) throws(JSException)
    @JSSetter func setHeight(_ value: Double) throws(JSException)
}

/// How a canvas keeps its colours.
@JS struct CanvasContextOptions {
    var colorSpace: String
}

@JSClass struct PageDocument {
    @JSFunction func getElementById(_ id: String) throws(JSException) -> CanvasElement
    @JSFunction func createElement(_ tag: String) throws(JSException) -> CanvasElement
}

@JSGetter(jsName: "document", from: .global) var pageDocument: PageDocument

@JSFunction(from: .snippet("/JavaScript/Typefaces.js"))
func registerTypefaceFile(_ name: String, _ bytes: [UInt8]) throws(JSException)

@JSFunction(from: .snippet("/JavaScript/Typefaces.js"))
func registerTypefaceURL(_ name: String, _ url: String) throws(JSException)
