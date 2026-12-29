public import Blink
internal import BlinkGlassMap
public import BlinkLayout
internal import JavaScriptEventLoop
public import JavaScriptKit

/// Draws a scene's pictures on a browser's canvas, as `SceneView` draws them with SwiftUI: every position comes from
/// layout, and the canvas only draws. One renderer for one canvas: a stage with the canvas as its output, which owns
/// all it draws with.
public final class CanvasRenderer {
    private let context: CanvasContext
    private var stage: Stage<CanvasOutput>

    /// A renderer for the page's canvas of this id, keeping colours in Display P3 as Blink's are.
    public convenience init(canvas id: String) throws(JSException) {
        try self.init(try pageDocument.getElementById(id))
    }

    /// A renderer for a canvas, keeping colours in Display P3 as Blink's are.
    init(_ canvas: CanvasElement) throws(JSException) {
        context = try canvas.getContext("2d", CanvasContextOptions(colorSpace: "display-p3"))
        stage = Stage(CanvasOutput(context))
        // What waits for the page, a fetch for one, runs on the page's own loop.
        JavaScriptEventLoop.installGlobalExecutor()
    }

    /// Loads what a scene draws with, in the page, and waits for it: its typefaces, registered under their names with
    /// every weight a variable file has, its pictures and its videos, each from its file or its URL. What the
    /// browser already has comes from its cache. One that can't be loaded is logged, and isn't drawn.
    public func load(_ composition: Composition) async throws(JSException) {
        var files = PageFiles()
        try await withEffect(Loading(), by: &files) { (loading) async throws(JSException) in
            try await load(composition, with: &loading)
        }
    }

    func load(_ composition: Composition, with loading: inout Token<Loading>) async throws(JSException) {
        // Everything starts loading before anything is waited for.
        var typefaces: [(name: String, arriving: PageFiles.Arriving)] = []
        for typeface in composition.typefaces { typefaces.append((typeface.name, try loading.begin(typeface))) }
        let has = withEffect(Showing(), by: &stage) {
            $0.output { (images: Set($0.images.keys), videos: $0.videoNames) }
        }
        var pictures: [(name: String, image: CanvasImage, arriving: PageFiles.Arriving)] = []
        for asset in composition.images where !has.images.contains(asset.name) {
            let begun = try loading.begin(asset)
            pictures.append((asset.name, begun.image, begun.arriving))
        }
        for typeface in typefaces where await !loading.arrived(typeface.arriving) {
            try pageConsole.error("Blink: the typeface \(typeface.name) couldn't be loaded")
        }
        for picture in pictures {
            if await loading.arrived(picture.arriving) {
                withEffect(Showing(), by: &stage) { $0.output { $0.images[picture.name] = picture.image } }
            } else {
                try pageConsole.error("Blink: the picture \(picture.name) couldn't be loaded")
            }
        }
        try loading.settle()
        for asset in composition.videos where !has.videos.contains(asset.name) {
            var video: PageVideo? = await PageVideo(asset, with: &loading)
            withEffect(Showing(), by: &stage) { $0.output { $0.add(video.take(), named: asset.name) } }
        }
    }

    /// A video's file, once loaded: its sound is decoded from the same bytes.
    func fileBytes(of asset: VideoAsset) -> [UInt8]? {
        withEffect(Showing(), by: &stage) { $0.output { $0.fileBytes(of: asset) } }
    }

    /// Whether the picture last drawn showed every video's own frame for its moment, which may still be decoding:
    /// what a still waits for, drawing again until it is.
    public var isReady: Bool { withEffect(Showing(), by: &stage) { $0.output { $0.drewEveryFrame } } }

    /// Draws a picture over the whole canvas, in the scene's points. The videos of a picture that comes soon start
    /// decoding, so they're there when it does.
    public func draw(_ picture: Picture, before next: Picture? = nil) throws(JSException) {
        try withEffect(Showing(), by: &stage) { (showing) throws(JSException) in
            try showing.output { (output) throws(JSException) in try output.decode(for: picture, before: next) }
            try showing.show(picture)
        }
    }

    /// Draws the next picture as a scene plays: nothing, when it's the last one again and the canvas still shows it.
    public func draw(next picture: Picture, before next: Picture? = nil) throws(JSException) {
        try withEffect(Showing(), by: &stage) { (showing) throws(JSException) in
            try showing.output { (output) throws(JSException) in try output.decode(for: picture, before: next) }
            try showing.show(next: picture)
        }
    }

    /// Lets go of all it holds: a new stage is in the place of the one that held it.
    func close() { stage = Stage(CanvasOutput(context)) }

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

/// A browser's canvas as what a stage draws on. Text is set from its left on its baseline, both as the engine that
/// measured it gave them, so the browser places nothing itself. It owns the canvases it draws layers on and the
/// videos it decodes; of a picture's items only glass keeps anything, its textures.
struct CanvasOutput: ~Copyable, Output {
    private let context: CanvasContext
    /// Where items are drawn now: the canvas itself, or the layer of what holds them.
    private var surface: Surface
    /// How deep in layers what's drawn now is.
    private var depth = 0
    /// Canvases to draw layers on before they're shown, each out of here while it's drawn on. One the last picture
    /// picture didn't draw on is dropped as the picture ends.
    private var canvases = Owned<CanvasUse, CanvasLayer>()
    private var used: Set<CanvasUse> = []
    private var size = Size.zero
    /// The scene's pictures as the page loads them, by their names.
    var images: [String: CanvasImage] = [:]
    /// The scene's videos as the page decodes them, by their names. Dropped with it, each ends its decoder.
    private var videos = Owned<String, PageVideo>()
    /// Whether the picture last drawn showed every video's own frame for its moment.
    private(set) var drewEveryFrame = true
    /// Whether the canvas has CSS filters, once it's been asked.
    private var filterKnown: Bool?
    /// Glass drawn with WebGL, made the first time a picture has glass.
    private var glass: CanvasGlass?

    init(_ context: CanvasContext) {
        self.context = context
        surface = Surface(context: context, x: 0, y: 0)
    }

    /// The canvas keeps what's drawn on it; a video's frame that wasn't decoded yet is still to draw.
    var stillShowsLast: Bool { drewEveryFrame }

    mutating func start(_ picture: Picture) throws(JSException) {
        size = picture.size
        (surface, depth, drewEveryFrame) = (Surface(context: context, x: 0, y: 0), 0, true)
        try context.setTransform(1, 0, 0, 1, 0, 0)
        try context.setGlobalAlpha(1)
        try context.clearRect(0, 0, size.width.points, size.height.points)
        try context.setFillStyle(CanvasRenderer.css(picture.background))
        try context.fillRect(0, 0, size.width.points, size.height.points)
    }

    mutating func finish() {
        let drawnOn = used
        canvases.keep { drawnOn.contains($0) }
        used = []
        if var glass {
            withEffect(Glazing(), by: &glass) { $0.finish() }
        }
    }

    mutating func draw(_ box: Picture.Rectangle, _ difference: Picture.Difference, with kept: inout CanvasGlass.Kept?)
        throws(JSException)
    {
        try draw(box, on: surface)
    }

    mutating func draw(_ text: Picture.Text, _ difference: Picture.Difference, with kept: inout CanvasGlass.Kept?)
        throws(JSException)
    {
        try draw(text, on: surface)
    }

    mutating func draw(
        _ path: Picture.PaintedPath, _ difference: Picture.Difference, with kept: inout CanvasGlass.Kept?
    ) throws(JSException) {
        try draw(path, on: surface)
    }

    /// Has each video decode the moments of it a picture shows, and those one that comes soon will; one neither
    /// shows rests.
    mutating func decode(for picture: Picture, before next: Picture?) throws(JSException) {
        var moments: [String: [Moment]] = [:]
        for video in picture.videos + (next?.videos ?? []) {
            moments[video.asset.name, default: []].append(video.moment)
        }
        for name in Array(videos.keys) {
            _ = try decoding(name) { (video) throws(JSException) in
                if let moments = moments[name] { try video.show(moments) } else { try video.rest() }
            }
        }
    }

    /// The names of the videos it has.
    var videoNames: Set<String> { Set(videos.keys) }

    /// Takes a video the page has loaded; none is nothing to take.
    mutating func add(_ video: consuming PageVideo?, named name: String) {
        if let video { videos.insert(video, for: name) }
    }

    /// A video's file, once loaded: its sound is decoded from the same bytes.
    func fileBytes(of asset: VideoAsset) -> [UInt8]? {
        videos.read(asset.name) { $0.bytes } ?? nil
    }

    /// A scope for decoding one of its videos, which is out of here for as long. None when it has no such video.
    private mutating func decoding<Result>(
        _ name: String, _ body: (inout Token<Decoding>) throws(JSException) -> Result
    ) throws(JSException) -> Result? {
        guard var video = videos.remove(name) else { return nil }
        do throws(JSException) {
            let result = try withEffect(Decoding(), by: &video, body)
            videos.insert(video, for: name)
            return result
        } catch {
            videos.insert(video, for: name)
            throw error
        }
    }

    /// Items drawn on a layer, whose corner is a part's.
    private mutating func draw(
        _ items: Picture.Items, on layer: borrowing CanvasLayer, at part: Part,
        _ stage: inout Stage<CanvasOutput>.Held
    ) throws(JSException) {
        let outer = surface
        (surface, depth) = (Surface(context: layer.context, x: part.x, y: part.y), depth + 1)
        defer { (surface, depth) = (outer, depth - 1) }
        try stage.draw(items, on: &self)
    }

    /// Filtered items: drawn on a layer of their own, then drawn where they belong through the filter. A shadow is
    /// the canvas's own, of all the layer shows. A blur is the canvas's filter where it has one; where it doesn't,
    /// as Safari's doesn't, the layer is drawn small and enlarged again, which softens it about as much but isn't
    /// the same blur.
    mutating func draw(
        _ filtered: Picture.Filtered, _ difference: Picture.Difference, with kept: inout CanvasGlass.Kept?,
        on stage: inout Stage<CanvasOutput>.Held
    ) throws(JSException) {
        let surface = surface
        let context = surface.context
        guard let (area, part) = try part(for: filtered) else {
            // Off the canvas nothing's made of it: what's kept of a shape it no longer has goes all the same, as what
            // the stage says of the next picture is against this one.
            switch difference {
            case .same: break
            case .moved(.filtered(let was))
            where was.placement.scale == filtered.placement.scale
                && was.placement.rotation == filtered.placement.rotation:
                break
            case .new, .changed, .moved: kept = nil
            }
            return
        }
        let held = try layer(for: part)
        // Glass's shape is what it holds as opaque as it is by itself: how faded it's shown is the finished glass's.
        // One picture's too: it's the whole that fades.
        switch filtered.filter {
        case .glass, .whole: try draw(filtered.shape, on: held, at: part, &stage)
        case .blur, .shadow: try draw(filtered.items, on: held, at: part, &stage)
        }
        try surface.place()
        try context.setGlobalAlpha(1)
        switch filtered.filter {
        case .shadow(let color, let radius, let offset):
            try context.setShadowColor(CanvasRenderer.css(color))
            try context.setShadowBlur(radius.points * 2)
            try context.setShadowOffsetX(offset.x)
            try context.setShadowOffsetY(offset.y)
            try draw(part, of: held.canvas, on: context)
            try context.setShadowColor("transparent")
        case .glass(let look):
            if glass == nil { glass = try CanvasGlass(width: Int(size.width.points), height: Int(size.height.points)) }
            if var glass {
                var own = kept.take() ?? CanvasGlass.Kept()
                // Its shape is what it was while the glass is the same thing by itself, as big and turned the same way,
                // wherever it is. The stage says the first; the rest is where it is.
                let isSameShape: Bool =
                    switch difference {
                    case .same: true
                    case .moved(.filtered(let was)):
                        was.placement.scale == filtered.placement.scale
                            && was.placement.rotation == filtered.placement.rotation
                    case .new, .changed, .moved: false
                    }
                let canvas = held.canvas
                do throws(JSException) {
                    try withEffect(Glazing(), by: &glass) { (glazing) throws(JSException) in
                        try glazing.draw(
                            look, sameShape: isSameShape, shape: canvas, at: (Int(part.x), Int(part.y)),
                            behind: context, in: area, shown: filtered.opacity,
                            with: &own)
                    }
                    kept = consume own
                } catch {
                    kept = consume own
                    throw error
                }
            } else {
                try pageConsole.error("Blink: this page has no WebGL 2 to draw glass with")
            }
        case .whole:
            try context.setGlobalAlpha(filtered.opacity.value)
            try draw(part, of: held.canvas, on: context)
            try context.setGlobalAlpha(1)
        case .blur(let radius) where radius.points < 0.01:
            try draw(part, of: held.canvas, on: context)
        case .blur(let radius) where try hasFilter():
            try context.setFilter("blur(\(CanvasRenderer.number(radius.points))px)")
            try draw(part, of: held.canvas, on: context)
            try context.setFilter("none")
        case .blur(let radius):
            try soften(held, part, by: radius, on: context)
        }
        put(held)
    }

    /// A layer drawn softened where the canvas has no filter: drawn half as big, and half again, until each pixel is
    /// so many of the layer's, then enlarged back by doubles: each step spreads every point over its neighbours.
    private mutating func soften(
        _ held: borrowing CanvasLayer, _ part: Part, by radius: Distance, on context: CanvasContext
    ) throws(JSException) {
        var left = radius.points * Self.shrinkPerDeviation
        guard left > 1.0001 else { return try draw(part, of: held.canvas, on: context) }
        var smalls = UniqueArray<CanvasLayer>()
        var sizes: [(width: Double, height: Double)] = []
        var (width, height) = (part.width, part.height)
        while left > 1.0001 {
            let by = min(2, left)
            left /= by
            (width, height) = (max(1, (width / by).rounded()), max(1, (height / by).rounded()))
            let small = try smaller(smalls.count)
            // Setting its size empties it.
            try small.canvas.setWidth(width)
            try small.canvas.setHeight(height)
            if smalls.isEmpty {
                try small.context.drawCanvasPart(held.canvas, 0, 0, part.width, part.height, 0, 0, width, height)
            } else {
                try small.context.drawCanvasScaled(smalls[smalls.count - 1].canvas, 0, 0, width, height)
            }
            sizes.append((width, height))
            smalls.append(small)
        }
        // Each smaller one drawn into the one before it, which its own picture has left.
        for larger in stride(from: smalls.count - 2, through: 0, by: -1) {
            try smalls[larger].context.clearRect(0, 0, sizes[larger].width, sizes[larger].height)
            try smalls[larger].context.drawCanvasScaled(
                smalls[larger + 1].canvas, 0, 0, sizes[larger].width, sizes[larger].height)
        }
        try context.drawCanvasScaled(smalls[0].canvas, part.x, part.y, part.width, part.height)
        while let small = smalls.popLast() { put(small) }
    }

    /// Masked items: drawn on a layer of their own, kept only where the mask's items, drawn on another, are opaque,
    /// then drawn where they belong.
    mutating func draw(
        _ masked: Picture.Masked, _ difference: Picture.Difference, with kept: inout CanvasGlass.Kept?,
        on stage: inout Stage<CanvasOutput>.Held
    ) throws(JSException) {
        let surface = surface
        guard let reach = Picture.reach(of: [.masked(masked)]), var part = part(of: reach) else { return }
        if masked.items.readBehind || masked.mask.readBehind { part = whole }
        let held = try layer(for: part)
        let mask = try layer(for: part, isMask: true)
        try draw(masked.items, on: held, at: part, &stage)
        try draw(masked.mask, on: mask, at: part, &stage)
        try held.context.setTransform(1, 0, 0, 1, 0, 0)
        try held.context.setGlobalAlpha(1)
        try held.context.setGlobalCompositeOperation("destination-in")
        try held.context.drawCanvasPart(mask.canvas, 0, 0, part.width, part.height, 0, 0, part.width, part.height)
        try surface.place()
        try surface.context.setGlobalAlpha(1)
        try draw(part, of: held.canvas, on: surface.context)
        put(held)
        put(mask)
    }

    /// An empty layer for a part of the scene, handed over: put back when it's been drawn, it's there for the next
    /// picture. Its canvas is about as big, as a browser copies all of one each time it's drawn and then drawn on
    /// again, and is kept for every layer of about that size.
    private mutating func layer(for part: Part, isMask: Bool = false) throws(JSException) -> CanvasLayer {
        func room(for length: Double, in whole: Distance) -> Double {
            var room = 64.0
            while room < length { room *= 2 }
            return min(room, whole.points)
        }
        let (width, height) = (room(for: part.width, in: size.width), room(for: part.height, in: size.height))
        let layer = try taken(.layer(depth: depth, isMask: isMask, width: width, height: height)) {
            canvas throws(JSException) in
            try canvas.setWidth(width)
            try canvas.setHeight(height)
        }
        try layer.context.setTransform(1, 0, 0, 1, 0, 0)
        try layer.context.setGlobalCompositeOperation("source-over")
        try layer.context.clearRect(0, 0, width, height)
        return layer
    }

    /// A canvas to draw a layer smaller on, by its place among the steps.
    private mutating func smaller(_ step: Int) throws(JSException) -> CanvasLayer {
        try taken(.smaller(step)) { _ throws(JSException) in }
    }

    /// The canvas kept for a use, or a new one.
    private mutating func taken(_ use: CanvasUse, new: (CanvasElement) throws(JSException) -> Void)
        throws(JSException) -> CanvasLayer
    {
        if let kept = canvases.remove(use) { return kept }
        let canvas = try pageDocument.createElement("canvas")
        try new(canvas)
        return CanvasLayer(
            use: use, canvas: canvas,
            context: try canvas.getContext("2d", CanvasContextOptions(colorSpace: "display-p3")))
    }

    /// Puts a canvas back for the next picture.
    private mutating func put(_ layer: consuming CanvasLayer) {
        let use = layer.use
        used.insert(use)
        canvases.insert(layer, for: use)
    }

    /// How many of a layer's pixels become one, for each point of a blur's standard deviation, where the canvas has
    /// no filter. Shrunk by halves to this, a shape's edge is on average 5 to 9 of 255 levels from a true Gaussian's
    /// at radii from 2 to 20, and at worst about 25 in one pixel, measured in Safari's engine over many positions of
    /// the edge: how far off it is depends on where the edge falls among the larger pixels, so it isn't the same
    /// blur, and something blurred that moves can shimmer a little.
    private static var shrinkPerDeviation: Double { 1.5 }

    /// Whether the canvas has CSS filters, asked once.
    private mutating func hasFilter() throws(JSException) -> Bool {
        if let hasFilter = filterKnown { return hasFilter }
        let has = try ObjectProperties.has(context.jsObject, "filter")
        filterKnown = has
        return has
    }

    /// A canvas and where in the scene its corner is: everything's drawn at its own place in the scene, on the scene's
    /// canvas as on a layer that's only as big as what it holds.
    private struct Surface {
        let context: CanvasContext
        let x, y: Double

        /// The canvas's space moved to a point of the scene.
        func place(at point: Point = .zero) throws(JSException) {
            try context.setTransform(1, 0, 0, 1, point.x - x, point.y - y)
        }
    }

    /// A part of the scene in whole points, which are the canvas's pixels.
    private struct Part {
        let x, y, width, height: Double
    }

    /// The part a rectangle is in, its edges on every so many pixels; none when it's outside the canvas.
    private mutating func part(of area: Rect, on grid: Double = 1) -> Part? {
        func span(_ from: Double, _ length: Distance, in whole: Distance) -> (from: Double, length: Double)? {
            let low = max(0, (from / grid).rounded(.down) * grid)
            let high = min(whole.points, ((from + length.points) / grid).rounded(.up) * grid)
            return low < high ? (low, high - low) : nil
        }
        guard let across = span(area.origin.x, area.size.width, in: size.width),
            let down = span(area.origin.y, area.size.height, in: size.height)
        else { return nil }
        return Part(x: across.from, y: down.from, width: across.length, height: down.length)
    }

    /// Where filtered items are drawn, and the part of the scene their layer has to hold to filter them: glass's own
    /// area, or what they reach. A blur made by drawing small needs what it spreads over too, its edges on the halved
    /// pixels, so those are the same wherever the items are.
    private mutating func part(for filtered: Picture.Filtered) throws(JSException) -> (area: Rect, part: Part)? {
        let area: Rect?
        var (edge, grid) = (0.0, 1.0)
        switch filtered.filter {
        case .glass(let look): (area, edge) = (Picture.area(of: filtered, look), 1)
        // With the shadow itself, which Safari draws only within the part.
        case .shadow: area = Picture.reach(of: [.filtered(filtered)])
        case .whole: area = Picture.reach(of: filtered.items)
        case .blur(let radius):
            area = Picture.reach(of: filtered.items)
            if try !hasFilter() {
                edge = 3 * radius.points
                while grid * 2 <= radius.points * Self.shrinkPerDeviation { grid *= 2 }
            }
        }
        guard let area, let part = part(of: area.grown(by: edge), on: grid) else { return nil }
        return (area, filtered.items.readBehind ? whole : part)
    }

    /// A layer's part drawn where it is.
    private func draw(_ part: Part, of layer: CanvasElement, on context: CanvasContext) throws(JSException) {
        try context.drawCanvasPart(
            layer, 0, 0, part.width, part.height, part.x, part.y, part.width, part.height)
    }

    private var whole: Part { Part(x: 0, y: 0, width: size.width.points, height: size.height.points) }

    private mutating func draw(_ box: Picture.Rectangle, on surface: Surface) throws(JSException) {
        let context = surface.context
        if let whole = box.whole { return try draw(whole, opacity: box.opacity, on: surface) }
        try around(box.center, turned: box.rotation, opacity: box.opacity, on: surface)
        let (width, height) = (box.size.width.points, box.size.height.points)
        try context.beginPath()
        try context.roundRect(-width / 2, -height / 2, width, height, box.radius.points)
        // The box is traced turned already; its gradient's ends are points of the scene.
        try surface.place()
        guard let stroke = box.stroke else { return try fill(box.paint, on: context) }
        guard try setStroke(box.paint, width: stroke.width, cap: stroke.cap, on: context) else { return }
        try context.setLineDash([])
        try context.stroke()
    }

    /// What's traced filled, in the scene's own space.
    private mutating func fill(_ paint: Picture.Paint, on context: CanvasContext) throws(JSException) {
        switch paint {
        case .color(let color): try context.setFillStyle(CanvasRenderer.css(color))
        case .gradient(let gradient): try context.setFillGradient(made(gradient, on: context))
        case .picture(let image):
            guard let pattern = try made(image, on: context) else { return }
            try context.setFillPattern(pattern)
        }
        try context.fill()
    }

    /// How what's stroked next is painted, in the scene's own space, joined round; false while its picture isn't there.
    private mutating func setStroke(
        _ paint: Picture.Paint, width: Distance, cap: Blink.Line.Cap, on context: CanvasContext
    )
        throws(JSException) -> Bool
    {
        switch paint {
        case .color(let color): try context.setStrokeStyle(CanvasRenderer.css(color))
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
    private mutating func made(_ image: Picture.Image, on context: CanvasContext) throws(JSException) -> CanvasPattern?
    {
        let (pattern, pixels): (CanvasPattern, (width: Int, height: Int))
        switch image.content {
        case .image(let asset):
            guard let picture = images[asset.name] else { return nil }
            (pattern, pixels) = (try context.createImagePattern(picture, "no-repeat"), asset.pixels)
        case .video(let asset, let moment):
            let made = try withFrame(of: asset, at: moment) { frame throws(JSException) in
                try context.createFramePattern(frame, "no-repeat")
            }
            guard let made else { return nil }
            (pattern, pixels) = (made, asset.pixels)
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

    private mutating func made(_ gradient: Picture.Gradient, on context: CanvasContext) throws(JSException)
        -> CanvasGradient
    {
        let made = try context.createLinearGradient(
            gradient.start.x, gradient.start.y, gradient.end.x, gradient.end.y)
        for stop in gradient.stops { try made.addColorStop(stop.location, CanvasRenderer.css(stop.color)) }
        return made
    }

    private mutating func draw(_ text: Picture.Text, on surface: Surface) throws(JSException) {
        let context = surface.context
        try around(text.center, turned: text.rotation, opacity: text.opacity, on: surface)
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
        try context.setFont(
            "\(Int(text.font.weight.value)) \(CanvasRenderer.number(text.font.size.points))px \(family)")
        try context.setTextAlign("left")
        try context.setTextBaseline("alphabetic")
        try context.setFillStyle(CanvasRenderer.css(text.color))
        // As wide as layout measured it: a browser spaces a font a little apart from the engine layout measures with,
        // so the room between its characters is evened out to end where layout's line ends.
        try context.setLetterSpacing("0px")
        let count = text.string.count
        if count > 1 {
            let natural = try context.measureText(text.string).width
            try context.setLetterSpacing("\(CanvasRenderer.number((width - natural) / Double(count - 1)))px")
        }
        try context.fillText(text.string, -width / 2, -height / 2 + baseline)
    }

    /// A picture as it is, turned around its middle.
    private mutating func draw(_ image: Picture.Image, opacity: Opacity, on surface: Surface) throws(JSException) {
        let context = surface.context
        try around(image.center, turned: image.rotation, opacity: opacity, on: surface)
        let (width, height) = (image.size.width.points, image.size.height.points)
        switch image.content {
        case .image(let asset):
            guard let picture = images[asset.name] else { return }
            try context.drawImage(picture, -width / 2, -height / 2, width, height)
        case .video(let asset, let moment):
            _ = try withFrame(of: asset, at: moment) { frame throws(JSException) in
                try context.drawFrame(frame, -width / 2, -height / 2, width, height)
            }
        }
    }

    /// Lends a video's frame for a moment of its clip; while that one decodes, the nearest there is. None when
    /// there's none yet.
    private mutating func withFrame<Result>(
        of asset: VideoAsset, at moment: Moment, _ body: (VideoFrame) throws(JSException) -> Result
    ) throws(JSException) -> Result? {
        var isExact = false
        let result = try decoding(asset.name) { (video) throws(JSException) in
            try video.withFrame(at: moment) { frame, exact throws(JSException) in
                isExact = exact
                return try body(frame)
            }
        }
        if !isExact { drewEveryFrame = false }
        // None when it has no such video, and when the video has no frame yet.
        return result ?? nil
    }

    private mutating func draw(_ shape: Picture.PaintedPath, on surface: Surface) throws(JSException) {
        let context = surface.context
        try surface.place()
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
    private mutating func stroke(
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

    private mutating func trace(_ path: Layer.Path, on context: CanvasContext) throws(JSException) {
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
    private mutating func around(_ center: Point, turned rotation: Angle, opacity: Opacity, on surface: Surface)
        throws(JSException)
    {
        try surface.place(at: center)
        try surface.context.rotate(rotation.radians)
        try surface.context.setGlobalAlpha(opacity.value)
    }

}

/// What a canvas is for.
enum CanvasUse: Hashable {
    /// A layer: how deep in others it is, whether it's a mask's, and its size.
    case layer(depth: Int, isMask: Bool, width: Double, height: Double)
    /// A layer drawn smaller, by its place among the steps, to soften it where the canvas has no filter.
    case smaller(Int)
}

/// A canvas to draw a layer on before it's shown. It holds its pixels until the page gets round to collecting it,
/// and one of no size holds none: dropped, it's emptied.
struct CanvasLayer: ~Copyable {
    let use: CanvasUse
    let canvas: CanvasElement
    let context: CanvasContext

    deinit {
        let canvas = canvas
        logged { () throws(JSException) in try canvas.setWidth(0) }
    }
}
