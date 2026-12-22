public import Blink
internal import BlinkGlassMap
public import BlinkLayout
internal import JavaScriptEventLoop
public import JavaScriptKit

/// Draws a scene's pictures on a browser's canvas, as `SceneView` draws them with SwiftUI: every position comes from
/// layout, and the canvas only draws. Text is set from its left on its baseline, both as the engine that measured it
/// gave them, so the browser places nothing itself. One renderer for one canvas: it keeps the layers it draws masked
/// items on.
public final class CanvasRenderer {
    private let context: CanvasContext
    /// Canvases to draw layers on before they're shown, two for each depth of masking, made when first needed.
    private var layers: [(canvas: CanvasElement, context: CanvasContext)] = []
    private var size = Size.zero
    /// The scene's pictures as the page loads them, by their names.
    private var images: [String: CanvasImage] = [:]
    /// The scene's videos as the page decodes them, by their names.
    private var videos: [String: DecodedVideo] = [:]
    /// Whether the picture last drawn showed every video's own frame for its moment.
    private var drewEveryFrame = true
    /// Whether the canvas has CSS filters, once it's been asked.
    private var filterKnown: Bool?
    /// Canvases a layer is drawn smaller and smaller on, to soften it where the canvas has no filter.
    private var smalls: [(canvas: CanvasElement, context: CanvasContext)] = []
    /// Glass drawn with WebGL, made the first time a picture has glass.
    private var glass: CanvasGlass?

    /// A renderer for the page's canvas of this id, keeping colours in Display P3 as Blink's are.
    public convenience init(canvas id: String) throws(JSException) {
        try self.init(try pageDocument.getElementById(id))
    }

    /// A renderer for a canvas, keeping colours in Display P3 as Blink's are.
    init(_ canvas: CanvasElement) throws(JSException) {
        context = try canvas.getContext("2d", CanvasContextOptions(colorSpace: "display-p3"))
        // What waits for the page, a fetch for one, runs on the page's own loop.
        JavaScriptEventLoop.installGlobalExecutor()
    }

    /// Loads what a scene draws with, in the page, and waits for it: its typefaces, registered under their names with
    /// every weight a variable file has, its pictures and its videos, each from its file or its URL. What the
    /// browser already has comes from its cache. One that can't be loaded is logged, and isn't drawn.
    public func load(_ composition: Composition) async throws(JSException) {
        // Everything starts loading before anything is waited for.
        var loading: [(name: String, loaded: JSObject)] = []
        for typeface in composition.typefaces {
            let address =
                switch typeface.source {
                case .file(.trueType, let bytes): try Self.address(of: bytes, type: "font/ttf")
                case .file(.openType, let bytes): try Self.address(of: bytes, type: "font/otf")
                case .url(let url): url.absoluteString
                }
            let face = try FontFace(typeface.name, "url(\"\(address)\")", FontFaceDescriptors(weight: "1 1000"))
            try pageDocument.fonts.add(face)
            loading.append((typeface.name, try face.load()))
        }
        var decoding: [(name: String, image: CanvasImage, decoded: JSObject)] = []
        for asset in composition.images where images[asset.name] == nil {
            let address: String
            switch asset.source {
            case .file(let bytes):
                let type =
                    switch asset.format {
                    case .png: "image/png"
                    case .jpeg: "image/jpeg"
                    case .webP: "image/webp"
                    case .avif: "image/avif"
                    }
                address = try Self.address(of: bytes, type: type)
            case .url(let url): address = url.absoluteString
            }
            let image = try CanvasImage()
            try image.setSrc(address)
            decoding.append((asset.name, image, try image.decode()))
        }
        var unpacking: [DecodedVideo] = []
        for asset in composition.videos where videos[asset.name] == nil {
            let video = DecodedVideo(asset)
            videos[asset.name] = video
            unpacking.append(video)
        }
        for typeface in loading where await !Self.arrived(typeface.loaded) {
            try pageConsole.error("Blink: the typeface \(typeface.name) couldn't be loaded")
        }
        for picture in decoding {
            if await Self.arrived(picture.decoded) {
                images[picture.name] = picture.image
            } else {
                try pageConsole.error("Blink: the picture \(picture.name) couldn't be loaded")
            }
        }
        for video in unpacking { await video.load() }
    }

    /// A video's file, once loaded: its sound is decoded from the same bytes.
    func fileBytes(of asset: VideoAsset) -> [UInt8]? { videos[asset.name]?.bytes }

    /// Whether what the page promised came.
    private static func arrived(_ promise: JSObject) async -> Bool {
        do {
            _ = try await JSPromise(promise)?.value
            return true
        } catch {
            return false
        }
    }

    /// Whether the picture last drawn showed every video's own frame for its moment, which may still be decoding:
    /// what a still waits for, drawing again until it is.
    public var isReady: Bool { drewEveryFrame }

    /// An address the page gives a file's bytes, so it loads them as it loads any file.
    private static func address(of bytes: [UInt8], type: String) throws(JSException) -> String {
        try PageURL.createObjectURL(Blob([JSTypedArray<UInt8>(bytes)], BlobOptions(type: type)))
    }

    /// Draws a picture over the whole canvas, in the scene's points.
    public func draw(_ picture: Picture) throws(JSException) {
        if picture.size != size {
            // Layers made for another size are made again.
            (size, layers) = (picture.size, [])
        }
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(1)
        try context.setFillStyle(Self.css(picture.background))
        try context.fillRect(0, 0, size.width.points, size.height.points)
        drewEveryFrame = true
        try draw(picture.items, on: context, depth: 0)
    }

    /// Items in order, those behind first.
    private func draw(_ items: [Picture.Item], on context: CanvasContext, depth: Int) throws(JSException) {
        for item in items {
            switch item {
            case .box(let box): try draw(box, on: context)
            case .text(let text): try draw(text, on: context)
            case .line(let line): try draw(line, on: context)
            case .path(let painted): try draw(painted, on: context)
            case .masked(let masked): try draw(masked, on: context, depth: depth)
            case .filtered(let filtered): try draw(filtered, on: context, depth: depth)
            }
        }
    }

    /// Filtered items: drawn on a layer of their own, then drawn where they belong through the filter. A shadow is
    /// the canvas's own, of all the layer shows. A blur is the canvas's filter where it has one; where it doesn't,
    /// as Safari's doesn't, the layer is drawn small and enlarged again, which softens it about as much but isn't
    /// the same blur.
    private func draw(_ filtered: Picture.Filtered, on context: CanvasContext, depth: Int) throws(JSException) {
        let held = try layer(depth * 2)
        try held.context.setTransform(1, 0, 0, 1, 0, 0)
        try held.context.setGlobalCompositeOperation("source-over")
        try held.context.clearRect(0, 0, size.width.points, size.height.points)
        try draw(filtered.items, on: held.context, depth: depth + 1)
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(1)
        switch filtered.filter {
        case .shadow(let color, let radius, let offset):
            try context.setShadowColor(Self.css(color))
            try context.setShadowBlur(radius.points * 2)
            try context.setShadowOffsetX(offset.x)
            try context.setShadowOffsetY(offset.y)
            try context.drawCanvas(held.canvas, 0, 0)
            try context.setShadowColor("transparent")
        case .glass(let look):
            if glass == nil { glass = try CanvasGlass(width: Int(size.width.points), height: Int(size.height.points)) }
            guard let glass else {
                try pageConsole.error("Blink: this page has no WebGL 2 to draw glass with")
                return
            }
            guard let area = Picture.area(of: filtered, look) else { return }
            try glass.draw(
                look, key: GlassMap.Key(filtered, look, in: area), of: filtered.identity, shape: held.canvas,
                behind: context, in: area)
        case .blur(let radius) where radius.points < 0.01:
            try context.drawCanvas(held.canvas, 0, 0)
        case .blur(let radius) where try hasFilter():
            try context.setFilter("blur(\(Self.number(radius.points))px)")
            try context.drawCanvas(held.canvas, 0, 0)
            try context.setFilter("none")
        case .blur(let radius):
            // Drawn half as big, and half again, until each pixel is so many of the layer's, then enlarged back by
            // doubles: each step spreads every point over its neighbours.
            var (current, left, step) = (held.canvas, radius.points * Self.shrinkPerDeviation, 0)
            var sizes: [(width: Double, height: Double)] = []
            var (width, height) = (size.width.points, size.height.points)
            while left > 1.0001 {
                let by = min(2, left)
                left /= by
                (width, height) = (max(1, (width / by).rounded()), max(1, (height / by).rounded()))
                let small = try shrunk(step)
                // Setting its size empties it.
                try small.canvas.setWidth(width)
                try small.canvas.setHeight(height)
                try small.context.drawCanvasScaled(current, 0, 0, width, height)
                sizes.append((width, height))
                (current, step) = (small.canvas, step + 1)
            }
            // Each smaller one drawn into the one before it, which its own picture has left.
            for larger in stride(from: step - 2, through: 0, by: -1) {
                let onto = try shrunk(larger)
                try onto.context.clearRect(0, 0, sizes[larger].width, sizes[larger].height)
                try onto.context.drawCanvasScaled(current, 0, 0, sizes[larger].width, sizes[larger].height)
                current = onto.canvas
            }
            try context.drawCanvasScaled(current, 0, 0, size.width.points, size.height.points)
        }
    }

    /// How many of a layer's pixels become one, for each point of a blur's standard deviation, where the canvas has
    /// no filter. Shrunk by halves to this, a shape's edge is on average 5 to 9 of 255 levels from a true Gaussian's
    /// at radii from 2 to 20, and at worst about 25 in one pixel, measured in Safari's engine over many positions of
    /// the edge: how far off it is depends on where the edge falls among the larger pixels, so it isn't the same
    /// blur, and something blurred that moves can shimmer a little.
    private static var shrinkPerDeviation: Double { 1.5 }

    /// Whether the canvas has CSS filters, asked once.
    private func hasFilter() throws(JSException) -> Bool {
        if let hasFilter = filterKnown { return hasFilter }
        let has = try ObjectProperties.has(context.jsObject, "filter")
        filterKnown = has
        return has
    }

    /// A canvas to draw a layer smaller on, by its place among the steps, made when first needed.
    private func shrunk(_ step: Int) throws(JSException) -> (canvas: CanvasElement, context: CanvasContext) {
        while smalls.count <= step {
            let canvas = try pageDocument.createElement("canvas")
            smalls.append((canvas, try canvas.getContext("2d", CanvasContextOptions(colorSpace: "display-p3"))))
        }
        return smalls[step]
    }

    /// Masked items: drawn on a layer of their own, kept only where the mask's items, drawn on another, are opaque,
    /// then drawn where they belong.
    private func draw(_ masked: Picture.Masked, on context: CanvasContext, depth: Int) throws(JSException) {
        let (held, mask) = (try layer(depth * 2), try layer(depth * 2 + 1))
        for layer in [held, mask] {
            try layer.context.setTransform(1, 0, 0, 1, 0, 0)
            try layer.context.setGlobalCompositeOperation("source-over")
            try layer.context.clearRect(0, 0, size.width.points, size.height.points)
        }
        try draw(masked.items, on: held.context, depth: depth + 1)
        try draw(masked.mask, on: mask.context, depth: depth + 1)
        try held.context.setTransform(1, 0, 0, 1, 0, 0)
        try held.context.setGlobalAlpha(1)
        try held.context.setGlobalCompositeOperation("destination-in")
        try held.context.drawCanvas(mask.canvas, 0, 0)
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(1)
        try context.drawCanvas(held.canvas, 0, 0)
    }

    private func layer(_ index: Int) throws(JSException) -> (canvas: CanvasElement, context: CanvasContext) {
        while layers.count <= index {
            let canvas = try pageDocument.createElement("canvas")
            try canvas.setWidth(size.width.points)
            try canvas.setHeight(size.height.points)
            layers.append((canvas, try canvas.getContext("2d", CanvasContextOptions(colorSpace: "display-p3"))))
        }
        return layers[index]
    }

    private func draw(_ box: Picture.Box, on context: CanvasContext) throws(JSException) {
        if let whole = box.whole { return try draw(whole, opacity: box.opacity, on: context) }
        try around(box.center, turned: box.rotation, opacity: box.opacity, on: context)
        let (width, height) = (box.size.width.points, box.size.height.points)
        try context.beginPath()
        try context.roundRect(-width / 2, -height / 2, width, height, box.radius.points)
        // The box is traced turned already; its gradient's ends are points of the scene.
        try context.setTransform(1, 0, 0, 1, 0, 0)
        guard let stroke = box.stroke else { return try fill(box.paint, on: context) }
        guard try setStroke(box.paint, width: stroke.width, cap: stroke.cap, on: context) else { return }
        try context.setLineDash([])
        try context.stroke()
    }

    /// What's traced filled, in the scene's own space.
    private func fill(_ paint: Picture.Paint, on context: CanvasContext) throws(JSException) {
        switch paint {
        case .color(let color): try context.setFillStyle(Self.css(color))
        case .gradient(let gradient): try context.setFillGradient(made(gradient, on: context))
        case .picture(let image):
            guard let pattern = try made(image, on: context) else { return }
            try context.setFillPattern(pattern)
        }
        try context.fill()
    }

    /// How what's stroked next is painted, in the scene's own space, joined round; false while its picture isn't there.
    private func setStroke(_ paint: Picture.Paint, width: Distance, cap: Blink.Line.Cap, on context: CanvasContext)
        throws(JSException) -> Bool
    {
        switch paint {
        case .color(let color): try context.setStrokeStyle(Self.css(color))
        case .gradient(let gradient): try context.setStrokeGradient(made(gradient, on: context))
        case .picture(let image):
            guard let pattern = try made(image, on: context) else { return false }
            try context.setStrokePattern(pattern)
        }
        try context.setLineWidth(width.points)
        try context.setLineJoin("round")
        let name =
            switch cap {
            case .butt: "butt"
            case .round: "round"
            case .square: "square"
            }
        try context.setLineCap(name)
        return true
    }

    /// A picture as a paint, where it's drawn in the scene; none while there's none to draw.
    private func made(_ image: Picture.Image, on context: CanvasContext) throws(JSException) -> CanvasPattern? {
        let (pattern, pixels): (CanvasPattern, (width: Int, height: Int))
        switch image.content {
        case .image(let asset):
            guard let picture = images[asset.name] else { return nil }
            (pattern, pixels) = (try context.createImagePattern(picture, "no-repeat"), asset.pixels)
        case .video(let asset, let moment):
            guard let frame = try frame(of: asset, at: moment) else { return nil }
            (pattern, pixels) = (try context.createFramePattern(frame, "no-repeat"), asset.pixels)
        }
        let (x, y) = (
            image.size.width.points / Double(pixels.width), image.size.height.points / Double(pixels.height)
        )
        let (left, top) = (image.size.width.points / 2, image.size.height.points / 2)
        let (cosine, sine) = (image.rotation.cosine, image.rotation.sine)
        try pattern.setTransform(
            PatternTransform(
                a: cosine * x, b: sine * x, c: -sine * y, d: cosine * y,
                e: image.center.x - cosine * left + sine * top, f: image.center.y - sine * left - cosine * top))
        return pattern
    }

    private func made(_ gradient: Picture.Gradient, on context: CanvasContext) throws(JSException) -> CanvasGradient {
        let made = try context.createLinearGradient(
            gradient.start.x, gradient.start.y, gradient.end.x, gradient.end.y)
        for stop in gradient.stops { try made.addColorStop(stop.location, Self.css(stop.color)) }
        return made
    }

    private func draw(_ text: Picture.Text, on context: CanvasContext) throws(JSException) {
        try around(text.center, turned: text.rotation, opacity: text.opacity, on: context)
        let family =
            switch text.font.face {
            case .system: "system-ui"
            case .typeface(let typeface): typeface.name
            }
        // Set at its font's own size, as layout measured it, then drawn as big as its scale: a scaled element's text
        // is spaced as it is unscaled.
        try context.scale(text.scale, text.scale)
        let (width, height, baseline) = (
            text.size.width.points / text.scale, text.size.height.points / text.scale,
            text.baseline.points / text.scale
        )
        try context.setFont("\(Int(text.font.weight.value)) \(Self.number(text.font.size.points))px \(family)")
        try context.setTextAlign("left")
        try context.setTextBaseline("alphabetic")
        try context.setFillStyle(Self.css(text.color))
        // As wide as layout measured it: a browser spaces a font a little apart from the engine layout measures with,
        // so the room between its characters is evened out to end where layout's line ends.
        try context.setLetterSpacing("0px")
        let count = text.string.count
        if count > 1 {
            let natural = try context.measureText(text.string).width
            try context.setLetterSpacing("\(Self.number((width - natural) / Double(count - 1)))px")
        }
        try context.fillText(text.string, -width / 2, -height / 2 + baseline)
    }

    /// A picture as it is, turned around its middle.
    private func draw(_ image: Picture.Image, opacity: Opacity, on context: CanvasContext) throws(JSException) {
        try around(image.center, turned: image.rotation, opacity: opacity, on: context)
        let (width, height) = (image.size.width.points, image.size.height.points)
        switch image.content {
        case .image(let asset):
            guard let picture = images[asset.name] else { return }
            try context.drawImage(picture, -width / 2, -height / 2, width, height)
        case .video(let asset, let moment):
            guard let frame = try frame(of: asset, at: moment) else { return }
            try context.drawFrame(frame, -width / 2, -height / 2, width, height)
        }
    }

    /// A video's frame for a moment of its clip; while that one decodes, the nearest there is.
    private func frame(of asset: VideoAsset, at moment: Moment) throws(JSException) -> VideoFrame? {
        guard let shown = try videos[asset.name]?.frame(at: moment) else {
            drewEveryFrame = false
            return nil
        }
        if !shown.isExact { drewEveryFrame = false }
        return shown.frame
    }

    /// A line: its path stroked as far as it's drawn on, with the canvas's own dash, and its arrowheads.
    private func draw(_ line: Picture.Line, on context: CanvasContext) throws(JSException) {
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(line.opacity.value)
        let drawing = line.drawing
        try stroke(
            drawing.path, from: drawing.from, to: drawing.to, .color(line.color), width: line.width, cap: line.cap,
            on: context)
        try context.setFillStyle(Self.css(line.color))
        for head in drawing.arrowheads {
            guard let tip = head.first else { continue }
            try context.beginPath()
            try context.moveTo(tip.x, tip.y)
            for corner in head.dropFirst() { try context.lineTo(corner.x, corner.y) }
            try context.closePath()
            try context.fill()
        }
    }

    private func draw(_ shape: Picture.PaintedPath, on context: CanvasContext) throws(JSException) {
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(shape.opacity.value)
        guard let stroke = shape.stroke else {
            try trace(shape.path, on: context)
            return try fill(shape.paint, on: context)
        }
        try self.stroke(
            shape.path, from: stroke.from, to: stroke.to, shape.paint, width: stroke.width, cap: stroke.cap, on: context
        )
    }

    /// A path's outline from one fraction of its whole length to another. The canvas starts its dash again at each
    /// subpath, so each is stroked on its own, with its part of what shows, as the other renderers trim across all.
    private func stroke(
        _ path: Layer.Path, from: Double, to: Double, _ paint: Picture.Paint, width: Distance, cap: Blink.Line.Cap,
        on context: CanvasContext
    ) throws(JSException) {
        guard try setStroke(paint, width: width, cap: cap, on: context) else { return }
        let total = path.length
        var before = 0.0
        for subpath in path.subpaths {
            let length = subpath.length
            defer { before += length }
            let start = min(length, max(0, from * total - before))
            let end = min(length, max(0, to * total - before))
            // A stroke of nothing still draws its caps: none shows instead.
            guard end - start > 0.000_01 else { continue }
            try trace(subpath, on: context)
            try context.setLineDash([end - start, length + 1])
            try context.setLineDashOffset(-start)
            try context.stroke()
        }
    }

    private func trace(_ path: Layer.Path, on context: CanvasContext) throws(JSException) {
        try context.beginPath()
        try context.moveTo(path.start.x, path.start.y)
        for segment in path.segments {
            switch segment {
            case .move(let to): try context.moveTo(to.x, to.y)
            case .line(let to): try context.lineTo(to.x, to.y)
            case .quadratic(let control, let to): try context.quadraticCurveTo(control.x, control.y, to.x, to.y)
            case .cubic(let control1, let control2, let to):
                try context.bezierCurveTo(control1.x, control1.y, control2.x, control2.y, to.x, to.y)
            case .close: try context.closePath()
            }
        }
    }

    /// The canvas's space moved to a point and turned around it, drawing this opaque.
    private func around(_ center: Point, turned rotation: Angle, opacity: Opacity, on context: CanvasContext)
        throws(JSException)
    {
        try context.setTransform(1, 0, 0, 1, center.x, center.y)
        try context.rotate(rotation.radians)
        try context.setGlobalAlpha(opacity.value)
    }

    /// A colour as CSS writes Display P3, which Blink's colours are in.
    static func css(_ color: Color) -> String {
        "color(display-p3 \(number(color.red)) \(number(color.green)) \(number(color.blue)) / \(number(color.alpha.value)))"
    }

    /// A number with four decimals, written from whole numbers: Embedded Swift prints no fractions itself.
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "0" }
        let scaled = Int((abs(value) * 10_000).rounded())
        let fraction = String(scaled % 10_000)
        return (value < 0 && scaled > 0 ? "-" : "") + "\(scaled / 10_000)."
            + String(repeating: "0", count: 4 - fraction.count) + fraction
    }
}
