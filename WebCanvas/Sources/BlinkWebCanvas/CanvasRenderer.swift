public import Blink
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
            case .shape(let shape): try draw(shape, on: context)
            case .image(let image): try draw(image, on: context)
            case .masked(let masked): try draw(masked, on: context, depth: depth)
            case .video(let video): try draw(video, on: context)
            }
        }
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
        try around(box.center, turned: box.rotation, opacity: box.opacity, on: context)
        let (width, height) = (box.size.width.points, box.size.height.points)
        try context.beginPath()
        try context.roundRect(-width / 2, -height / 2, width, height, box.radius.points)
        switch box.paint {
        case .fill(let color):
            try context.setFillStyle(Self.css(color))
            try context.fill()
        case .gradient(let gradient):
            // Its ends are points of the box, in the box's own turned space.
            let fill = try context.createLinearGradient(
                (gradient.start.x - 0.5) * width, (gradient.start.y - 0.5) * height, (gradient.end.x - 0.5) * width,
                (gradient.end.y - 0.5) * height)
            for stop in gradient.stops { try fill.addColorStop(stop.location, Self.css(stop.color)) }
            try context.setFillGradient(fill)
            try context.fill()
        case .stroke(let color, let width):
            try context.setStrokeStyle(Self.css(color))
            try context.setLineWidth(width.points)
            try context.setLineDash([])
            try context.stroke()
        }
    }

    private func draw(_ text: Picture.Text, on context: CanvasContext) throws(JSException) {
        try around(text.center, turned: text.rotation, opacity: text.opacity, on: context)
        let family =
            switch text.font.face {
            case .system: "system-ui"
            case .typeface(let typeface): typeface.name
            }
        try context.setFont("\(Int(text.font.weight.value)) \(Self.number(text.font.size.points))px \(family)")
        try context.setTextAlign("left")
        try context.setTextBaseline("alphabetic")
        try context.setFillStyle(Self.css(text.color))
        try context.fillText(
            text.string, -text.size.width.points / 2, -text.size.height.points / 2 + text.baseline.points)
    }

    private func draw(_ image: Picture.Image, on context: CanvasContext) throws(JSException) {
        try around(image.center, turned: image.rotation, opacity: image.opacity, on: context)
        let (width, height) = (image.size.width.points, image.size.height.points)
        guard let picture = images[image.asset.name] else { return }
        try context.drawImage(picture, -width / 2, -height / 2, width, height)
    }

    /// A video's frame for its moment of the clip; while that one decodes, the nearest there is.
    private func draw(_ video: Picture.Video, on context: CanvasContext) throws(JSException) {
        guard let shown = try videos[video.asset.name]?.frame(at: video.moment) else {
            drewEveryFrame = false
            return
        }
        if !shown.isExact { drewEveryFrame = false }
        try around(video.center, turned: video.rotation, opacity: video.opacity, on: context)
        let (width, height) = (video.size.width.points, video.size.height.points)
        try context.drawFrame(shown.frame, -width / 2, -height / 2, width, height)
    }

    /// A line: its path stroked as far as it's drawn on, with the canvas's own dash, and its arrowheads.
    private func draw(_ line: Picture.Line, on context: CanvasContext) throws(JSException) {
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(line.opacity.value)
        let drawing = line.drawing
        try stroke(
            drawing.path, from: drawing.from, to: drawing.to, Self.css(line.color), width: line.width, cap: line.cap,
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

    private func draw(_ shape: Picture.Shape, on context: CanvasContext) throws(JSException) {
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(shape.opacity.value)
        switch shape.paint {
        case .fill(let color):
            try trace(shape.path, on: context)
            try context.setFillStyle(Self.css(color))
            try context.fill()
        case .stroke(let color, let width, let cap, let from, let to):
            try stroke(shape.path, from: from, to: to, Self.css(color), width: width, cap: cap, on: context)
        }
    }

    /// A path's outline from one fraction of its whole length to another. The canvas starts its dash again at each
    /// subpath, so each is stroked on its own, with its part of what shows, as the other renderers trim across all.
    private func stroke(
        _ path: Layer.Path, from: Double, to: Double, _ color: String, width: Distance, cap: Blink.Line.Cap,
        on context: CanvasContext
    ) throws(JSException) {
        let name =
            switch cap {
            case .butt: "butt"
            case .round: "round"
            case .square: "square"
            }
        try context.setStrokeStyle(color)
        try context.setLineWidth(width.points)
        try context.setLineJoin("round")
        try context.setLineCap(name)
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
