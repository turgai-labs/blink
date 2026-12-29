#if canImport(AVFoundation)
    internal import Blink
    internal import BlinkCoreText
    internal import BlinkLayout
    internal import BlinkGlassMap
    internal import BlinkMetal
    internal import CoreImage
    internal import CoreText
    internal import CoreVideo
    internal import Foundation
    internal import ImageIO
    internal import Metal
    internal import QuartzCore

    /// Core Animation as what a stage draws on: layers, drawn into a Metal texture, offscreen. It keeps a layer for every
    /// item, changed only where the item has; and owns a texture and a GPU queue, so only the renderer that made it
    /// uses it.
    struct LayerOutput: ~Copyable, Output {
        typealias Failure = any Error

        let width: Int
        let height: Int
        let pixelFormat: MTLPixelFormat
        private let target: any MTLTexture
        private let commands: any MTLCommandQueue
        /// What Core Animation draws the layers with. It keeps what it softens layers with for as long as it lasts, so
        /// it's made anew once no layer is softened: nothing else lets go of that.
        private var renderer: CARenderer
        /// Whether a layer has been softened in the picture being drawn, and by this renderer in any.
        private var softens = (now: false, ever: false)
        /// Whether what's made from what's behind it has been drawn in the picture being drawn.
        private var glazes = false
        private let content = CALayer()
        private let colorSpace: CGColorSpace
        private let textureCache: CVMetalTextureCache
        /// The picture files the picture being drawn shows, decoded before it's drawn.
        private var images: [ImageAsset: CGImage] = [:]
        /// The frames of the videos in the picture being drawn, decoded before it's drawn.
        private var frames: [Identity: CGImage] = [:]
        /// The layer items are drawn in now, and how many have been: each is over those before it.
        private var parent: CALayer
        private var place = 0
        /// The layers of what's been drawn of this picture so far, which are all that show: as each item is drawn,
        /// what's there is what's behind it.
        private var shown: [CALayer] = []
        /// Glass drawn on the GPU, there while a picture has glass.
        private var glazing: Glazing?
        private let device: any MTLDevice
        private let scale: Double
        /// The scene's background.
        private let ground: CGColor

        /// A glass's shape: what it's made for, how big in pixels, and where it was within its first pixel when made.
        fileprivate struct Shaped {
            let size: (width: Int, height: Int)
            let phase: (x: Double, y: Double)
            let shape: Glazing.Shape
        }

        /// What's kept for an item: the layer it's drawn with, the item it was last drawn as, and its shape when it's
        /// made from what's behind it. Dropped, its layer leaves the tree.
        struct Kept: ~Copyable {
            fileprivate let made: Made
            fileprivate var shape: Shaped?

            fileprivate init(made: Made) { self.made = made }

            // Dropped once a picture has started, so its leaving is one of that picture's changes.
            deinit { made.layer.removeFromSuperlayer() }
        }

        /// The layer an item is drawn with.
        fileprivate enum Made {
            /// A path filled or stroked in a colour.
            case color(CAShapeLayer)
            /// A gradient, as big as the path it's shown through.
            case gradient(CAGradientLayer)
            /// A picture, an image's or a video's frame, as big as it's drawn.
            case picture(CALayer)
            /// A line of text as its glyphs' outlines, those that are pictures on layers in it.
            case text(CAShapeLayer)
            /// A layer holding what a masked item holds, whose mask is a layer holding its mask's items.
            case masked(holder: CALayer, mask: CALayer)
            /// A layer holding what a filtered item holds, with the filter on it.
            case filtered(holder: CALayer)
            /// A layer showing glass's picture.
            case glass(CALayer)

            /// Its layer in the stage's own tree.
            var layer: CALayer {
                switch self {
                case .color(let layer), .text(let layer): layer
                case .gradient(let layer): layer
                case .picture(let layer), .masked(let layer, _), .filtered(let layer), .glass(let layer): layer
                }
            }
        }

        init(
            scene: Blink.Scene, scale: Double, depth: VideoRenderer.Format.Depth, device: any MTLDevice,
            commands: any MTLCommandQueue
        ) throws {
            // All that can fail comes before anything of it is set: one that can't be copied is whole or not there.
            let width = Int((scene.size.width.points * scale).rounded())
            let height = Int((scene.size.height.points * scale).rounded())
            let (pixelFormat, colorSpace): (MTLPixelFormat, CGColorSpace) =
                switch depth {
                case .sRGB8: (.bgra8Unorm, CGColorSpace(name: CGColorSpace.sRGB)!)
                case .displayP3TenBit: (.bgr10a2Unorm, CGColorSpace(name: CGColorSpace.displayP3)!)
                }

            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared  // CARenderer leaves a private texture unpainted (pink)
            guard let target = device.makeTexture(descriptor: descriptor) else { throw VideoRenderer.Failure.noTexture }

            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
            guard let cache else { throw VideoRenderer.Failure.noTexture }

            (self.commands, self.device, self.scale) = (commands, device, scale)
            (self.width, self.height, self.pixelFormat, self.colorSpace) = (width, height, pixelFormat, colorSpace)
            (self.target, textureCache, parent) = (target, cache, content)

            let root = CALayer()
            root.frame = CGRect(x: 0, y: 0, width: width, height: height)
            root.isGeometryFlipped = true
            ground = Self.cgColor(scene.background)
            root.backgroundColor = ground
            // Metal counts rows from the top and Core Animation from the bottom: mirror once so frames come out upright.
            root.sublayerTransform = CATransform3DMakeScale(1, -1, 1)
            content.anchorPoint = .zero
            content.bounds = CGRect(x: 0, y: 0, width: scene.size.width.points, height: scene.size.height.points)
            content.position = .zero
            content.transform = CATransform3DMakeScale(scale, scale, 1)
            root.addSublayer(content)

            renderer = Self.renderer(of: root, into: target, commands: commands, colorSpace: colorSpace)
        }

        private static func renderer(
            of root: CALayer?, into target: any MTLTexture, commands: any MTLCommandQueue, colorSpace: CGColorSpace
        ) -> CARenderer {
            let renderer = CARenderer(
                mtlTexture: target,
                options: [kCARendererMetalCommandQueue: commands, kCARendererColorSpace: colorSpace])
            renderer.layer = root
            renderer.bounds = root?.bounds ?? .zero
            return renderer
        }

        /// Takes what a picture is drawn with: its videos' frames, decoded, and its picture files, decoded here.
        mutating func take(_ frames: [Identity: CGImage], for picture: Picture) {
            self.frames = frames
            let assets = picture.images
            images = images.filter { assets.contains($0.key) }
            for asset in assets where images[asset] == nil { images[asset] = Pictures.decoded(asset) }
        }

        mutating func start(_ picture: Picture) {
            begin()
            // Nothing of the last picture shows until it's drawn again.
            for layer in shown { layer.isHidden = true }
            (shown, parent, place) = ([], content, 0)
            (softens.now, glazes) = (false, false)
        }

        /// Draws all that's been drawn of the picture into the target texture, and lets go of what it took to soften
        /// layers and to draw glass, once the picture has neither.
        mutating func finish() {
            render(on: ground)
            if softens.ever, !softens.now {
                let root = renderer.layer
                renderer.layer = nil
                renderer = Self.renderer(of: root, into: target, commands: commands, colorSpace: colorSpace)
                softens.ever = false
            }
            if !glazes { glazing = nil }
        }

        private func begin() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
        }

        /// Draws what shows now into the target texture, for whatever comes after it on the queue. Only within a part
        /// of it, in pixels from its top left, when given one.
        private func render(on background: CGColor, in part: (x: Int, y: Int, width: Int, height: Int)? = nil) {
            renderer.layer?.backgroundColor = background
            CATransaction.commit()
            CATransaction.flush()
            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(
                part.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) } ?? renderer.bounds)
            renderer.render()
            renderer.endFrame()
        }

        /// A layer that's been drawn: over those before it in what holds it, and showing.
        private mutating func settle(_ layer: CALayer) {
            layer.zPosition = CGFloat(place * 2 + 1)
            layer.isHidden = false
            shown.append(layer)
            place += 1
        }

        /// Its layers stay as they were drawn.
        var stillShowsLast: Bool { true }

        mutating func draw(_ box: Picture.Rectangle, _ difference: Picture.Difference, with kept: inout Kept?) {
            settle(show(box, as: .rectangle(box), difference, with: &kept))
        }

        mutating func draw(_ text: Picture.Text, _ difference: Picture.Difference, with kept: inout Kept?) {
            settle(show(text, as: .text(text), difference, with: &kept))
        }

        mutating func draw(_ path: Picture.PaintedPath, _ difference: Picture.Difference, with kept: inout Kept?) {
            settle(show(path, as: .path(path), difference, with: &kept))
        }

        /// Waits until all that's been drawn is there, for the CPU to read. The renderer draws on our queue, so a buffer
        /// committed after it completes after it; what the GPU itself reads next needs no waiting for.
        private func wait() {
            let done = commands.makeCommandBuffer()!
            done.commit()
            done.waitUntilCompleted()
        }

        /// Has the last drawn frame copied into a pixel buffer of the stage's format, and doesn't wait for it: the copy is
        /// in the buffer once what it gives back ends. The GPU does what it's given in order, so the next frame can be
        /// drawn meanwhile.
        func copy(into pixelBuffer: CVPixelBuffer) throws -> AsyncStream<Void> {
            var texture: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(
                nil, textureCache, pixelBuffer, nil, pixelFormat, width, height, 0, &texture)
            guard let texture, let destination = CVMetalTextureGetTexture(texture) else {
                throw VideoRenderer.Failure.noTexture
            }
            let buffer = commands.makeCommandBuffer()!
            let blit = buffer.makeBlitCommandEncoder()!
            blit.copy(from: target, to: destination)
            blit.endEncoding()
            let (copied, signal) = AsyncStream<Void>.makeStream()
            buffer.addCompletedHandler { _ in signal.finish() }
            buffer.commit()
            return copied
        }

        /// The last drawn frame as an image tagged with its colour space. 8-bit stages only.
        func image() throws -> CGImage {
            guard pixelFormat == .bgra8Unorm else { throw VideoRenderer.Failure.image }
            wait()
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            let info = CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                let image = CGImage(
                    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { throw VideoRenderer.Failure.image }
            return image
        }

        // MARK: Layers

        /// What an item was last drawn with, when it can be again: made anew when it's drawn with something else, as a shape
        /// painted with a colour, then a gradient. And the item it was in the last picture, as the stage found it: none
        /// when it's new, or drawn with something new.
        private func made<Layer>(
            for item: Picture.Item, before: Picture.Item?, with kept: inout Kept?, _ reused: (Made) -> Layer?,
            _ make: () -> (Layer, Made)
        ) -> (layer: Layer, before: Picture.Item?) {
            // Taken out to be changed, and put back: changed where it is, through `?.`, Swift 6.4 never lets go of what
            // a field held before.
            if let own = kept.take() {
                if let layer = reused(own.made) {
                    kept = consume own
                    return (layer, before)
                }
            }
            let (layer, made) = make()
            parent.addSublayer(made.layer)
            // What it was drawn with is dropped as this takes its place, and leaves the tree.
            kept = Kept(made: made)
            return (layer, nil)
        }

        /// Filtered items in a layer of their own, which Core Animation blurs or shadows as one picture: a shadow is
        /// of all the layer holds, as the layer has no shadow path of its own.
        mutating func draw(
            _ filtered: Picture.Filtered, _ difference: Picture.Difference, with kept: inout Kept?,
            on stage: inout Stage<LayerOutput>.Held
        )
            throws
        {
            if case .glass(let look) = filtered.filter {
                return try draw(glass: filtered, look, difference, with: &kept, on: &stage)
            }
            let bounds = parent.bounds
            let holder = made(for: .filtered(filtered), before: nil, with: &kept) { made in
                if case .filtered(let holder) = made { holder } else { nil }
            } _: {
                let holder = CALayer()
                holder.frame = bounds
                return (holder, .filtered(holder: holder))
            }.layer
            // As opaque as it is: what it holds is, each thing by itself, unless it's one picture, which fades together.
            holder.opacity = 1
            switch filtered.filter {
            case .whole:
                holder.filters = nil
                holder.shadowOpacity = 0
                (holder.allowsGroupOpacity, holder.opacity) = (true, Float(filtered.opacity.value))
            case .blur(let radius):
                softens = (true, true)
                holder.shadowOpacity = 0
                let blur = (holder.filters?.first as? CIFilter)?.value(forKey: kCIInputRadiusKey) as? Double
                if blur != radius.points {
                    holder.filters = [
                        CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: radius.points])!
                    ]
                }
            case .glass: break
            case .shadow(let color, let radius, let offset):
                holder.filters = nil
                (holder.shadowColor, holder.shadowOpacity) = (Self.cgColor(color), 1)
                (holder.shadowRadius, holder.shadowOffset) = (
                    radius.points * Self.shadowRadiusPerDeviation, CGSize(width: offset.x, height: offset.y)
                )
            }
            // It shows before what it holds is drawn, as what's behind one of those is seen through it.
            settle(holder)
            let (outer, drawn) = (parent, place)
            (parent, place) = (holder, 0)
            defer { (parent, place) = (outer, drawn) }
            if case .whole = filtered.filter {
                try stage.draw(filtered.shape, on: &self)
            } else {
                try stage.draw(filtered.items, on: &self)
            }
        }

        /// What's drawn behind its items, seen through glass in their shape: all that's been drawn so far, copied in
        /// its area, and its shape, made into its picture on the GPU. Its shape is kept while it holds still in itself;
        /// else made again from its own drawing alone, on black and on white, where it is as opaque as the two are alike:
        /// Core Animation's offscreen frames are opaque, so its own alpha can't say.
        private mutating func draw(
            glass filtered: Picture.Filtered, _ look: Picture.Glass, _ difference: Picture.Difference,
            with kept: inout Kept?, on stage: inout Stage<LayerOutput>.Held
        ) throws {
            let item = Picture.Item.filtered(filtered)
            let (layer, before) = made(for: item, before: difference.before(item), with: &kept) { made in
                if case .glass(let layer) = made { layer } else { nil }
            } _: {
                let layer = CALayer()
                layer.contentsGravity = .resize
                return (layer, .glass(layer))
            }
            // It's as it was, and so is what's behind it: what was drawn of it is it still.
            if before == item, layer.contents != nil, stage.isBehindSame(filtered.identity) {
                glazes = true
                settle(layer)
                return
            }
            // Whether its shape is what it was: it is while the glass is the same thing by itself, as big and turned
            // the same way, wherever it is. The stage says the first; the rest is where it is.
            let was: Picture.Filtered? = if case .filtered(let was)? = before { was } else { nil }
            let isSameShape: Bool =
                switch difference {
                case .same: before != nil
                case .moved:
                    was?.placement.scale == filtered.placement.scale
                        && was?.placement.rotation == filtered.placement.rotation
                case .new, .changed: false
                }
            // What's kept of a shape it no longer has goes now, whether or not it's drawn this time: off the picture
            // nothing's made of it, and what the stage says of the next picture is against this one, not against
            // the one its shape was last made for.
            if !isSameShape, var own = kept.take() {
                own.shape = nil
                kept = consume own
            }
            // Not showing yet: what it was isn't behind what it becomes.
            (layer.frame, layer.contents) = (.zero, nil)
            defer { settle(layer) }
            guard let area = Picture.area(of: filtered, look),
                let part = Picture.pixels(of: area, at: scale, in: (width, height))
            else { return }
            let phase = (x: area.origin.x * scale - Double(part.x), y: area.origin.y * scale - Double(part.y))
            let glazing = try self.glazing ?? Glazing(device: device, commands: commands)
            (self.glazing, glazes) = (glazing, true)
            render(on: ground, in: part)
            begin()
            let behind = try glazing.copy(target, part)
            let shape: Glazing.Shape
            let offset: (x: Double, y: Double)
            // Its shape is its own: all of it, as big as it is, whether it's in the frame or reaches past it. So a glass
            // that only moves keeps its shape however far it goes, and each frame reads the part of it that's there.
            let whole = Picture.pixels(of: area, at: scale)
            if isSameShape, let known = kept?.shape, known.size == (whole.width, whole.height) {
                (shape, offset) = (known.shape, (phase.x - known.phase.x, phase.y - known.phase.y))
            } else {
                // Its own drawing alone: all else is out of sight while it's drawn, and back after.
                let (others, outer, drawn) = (shown, parent, place)
                for layer in others { layer.isHidden = true }
                (shown, parent, place) = ([], content, 0)
                defer {
                    for layer in shown { layer.isHidden = true }
                    for layer in others { layer.isHidden = false }
                    (shown, parent, place) = (others, outer, drawn)
                }
                try stage.draw(filtered.shape, on: &self)
                // Gathered once on black and once on white.
                let onBlack = try glazing.surface(like: target, width: whole.width, height: whole.height)
                let onWhite = try glazing.surface(like: target, width: whole.width, height: whole.height)
                // All of it in the frame, it's drawn where it is. Reaching past the frame, it's drawn a frame's worth
                // at a time, each slid into the frame.
                let fits =
                    whole.x >= 0 && whole.y >= 0 && whole.x + whole.width <= width && whole.y + whole.height <= height
                let (across, down) = (fits ? whole.width : width, fits ? whole.height : height)
                for top in stride(from: 0, to: whole.height, by: down) {
                    for left in stride(from: 0, to: whole.width, by: across) {
                        let piece = (
                            x: fits ? whole.x : 0, y: fits ? whole.y : 0, width: min(across, whole.width - left),
                            height: min(down, whole.height - top)
                        )
                        if !fits {
                            content.sublayerTransform = CATransform3DMakeTranslation(
                                -Double(whole.x + left) / scale, -Double(whole.y + top) / scale, 0)
                        }
                        render(on: CGColor(gray: 0, alpha: 1), in: piece)
                        glazing.copy(target, piece, onto: onBlack, at: (left, top))
                        begin()
                        render(on: CGColor(gray: 1, alpha: 1), in: piece)
                        glazing.copy(target, piece, onto: onWhite, at: (left, top))
                        begin()
                    }
                }
                content.sublayerTransform = CATransform3DIdentity
                guard let made = try glazing.shape(look, onBlack: onBlack, onWhite: onWhite, scale: scale) else {
                    return
                }
                // Where its area's corner is in the first of its pixels: what it's moved from after.
                let made0 = (x: area.origin.x * scale - Double(whole.x), y: area.origin.y * scale - Double(whole.y))
                // Taken out and put back, as changing it where it is would keep the shape it had.
                if var own = kept.take() {
                    own.shape = Shaped(size: (whole.width, whole.height), phase: made0, shape: made)
                    kept = consume own
                }
                (shape, offset) = (made, (phase.x - made0.x, phase.y - made0.y))
            }
            layer.contents = try glazing.glass(
                look, behind: behind, shape: shape, offset: offset, scale: scale, colorSpace: colorSpace)
            // How faded it is, is how much of the finished glass shows.
            layer.opacity = Float(filtered.opacity.value)
            layer.frame = CGRect(
                x: Double(part.x) / scale, y: Double(part.y) / scale, width: Double(part.width) / scale,
                height: Double(part.height) / scale)
        }

        /// How much of Core Animation's shadow radius blurs as much as one standard deviation does.
        private static var shadowRadiusPerDeviation: Double { 1 }

        /// Masked items in a layer whose mask is another, holding the mask's items: those are drawn first, so the mask
        /// is whole when what's behind one of the items is seen through it.
        mutating func draw(
            _ masked: Picture.Masked, _ difference: Picture.Difference, with kept: inout Kept?,
            on stage: inout Stage<LayerOutput>.Held
        )
            throws
        {
            let bounds = parent.bounds
            let layers = made(for: .masked(masked), before: nil, with: &kept) { made in
                if case .masked(let holder, let mask) = made { (holder: holder, mask: mask) } else { nil }
            } _: {
                let (holder, mask) = (CALayer(), CALayer())
                (holder.frame, mask.frame) = (bounds, bounds)
                holder.mask = mask
                return ((holder: holder, mask: mask), .masked(holder: holder, mask: mask))
            }.layer
            settle(layers.holder)
            let (outer, drawn) = (parent, place)
            defer { (parent, place) = (outer, drawn) }
            (parent, place) = (layers.mask, 0)
            try stage.draw(masked.mask, on: &self)
            (parent, place) = (layers.holder, 0)
            try stage.draw(masked.items, on: &self)
        }

        private func show(
            _ box: Picture.Rectangle, as item: Picture.Item, _ difference: Picture.Difference, with kept: inout Kept?
        )
            -> CALayer
        {
            paint(
                item, difference, with: box.paint, stroke: box.stroke, isWhole: box.whole != nil,
                opacity: box.opacity, with: &kept
            ) {
                CGPath(
                    roundedRect: CGRect(
                        x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                        width: box.size.width.points, height: box.size.height.points),
                    cornerWidth: box.radius.points, cornerHeight: box.radius.points,
                    transform: [Self.turning(around: box.center, by: box.rotation)])
            }
        }

        private func show(
            _ shape: Picture.PaintedPath, as item: Picture.Item, _ difference: Picture.Difference,
            with kept: inout Kept?
        ) -> CALayer {
            // Cut already, not with the layer's own `strokeEnd`, which measures a curve otherwise.
            paint(item, difference, with: shape.paint, stroke: shape.stroke, opacity: shape.opacity, with: &kept) {
                Self.cgPath(shape.shown)
            }
        }

        /// A path painted inside or along its edge: a colour is a shape layer's own, and a gradient or a picture shows
        /// through it, a picture that's whole as it is. One that's as it was is left as it is.
        private func paint(
            _ item: Picture.Item, _ difference: Picture.Difference, with paint: Picture.Paint,
            stroke: Picture.Stroke?, isWhole: Bool = false,
            opacity: Opacity, with kept: inout Kept?, _ path: () -> CGPath
        ) -> CALayer {
            let before = difference.before(item)
            let painted: CALayer
            switch paint {
            case .color(let color):
                let (layer, before) = made(for: item, before: before, with: &kept) { made in
                    if case .color(let layer) = made { layer } else { nil }
                } _: {
                    let layer = CAShapeLayer()
                    return (layer, .color(layer))
                }
                painted = layer
                if before != item { draw(path(), stroke: stroke, in: Self.cgColor(color), on: layer) }
            case .gradient(let gradient):
                let (layer, before) = made(for: item, before: before, with: &kept) { made in
                    if case .gradient(let layer) = made { layer } else { nil }
                } _: {
                    let layer = CAGradientLayer()
                    return (layer, .gradient(layer))
                }
                painted = layer
                if before != item { show(gradient, through: path(), stroke: stroke, on: layer) }
            case .picture(let image):
                let (layer, before) = made(for: item, before: before, with: &kept) { made in
                    if case .picture(let layer) = made { layer } else { nil }
                } _: {
                    let layer = CALayer()
                    layer.contentsGravity = .resize
                    return (layer, .picture(layer))
                }
                painted = layer
                let picture: CGImage? =
                    if case .image(let asset) = image.content { images[asset] } else {
                        frames[item.identity]
                    }
                if before == item {
                    layer.contents = picture
                } else {
                    show(image, picture, through: isWhole ? nil : path(), stroke: stroke, on: layer)
                }
            }
            painted.opacity = Float(opacity.value)
            return painted
        }

        private func draw(_ path: CGPath, stroke: Picture.Stroke?, in color: CGColor, on layer: CAShapeLayer) {
            layer.path = path
            layer.lineJoin = .round
            (layer.fillColor, layer.strokeColor) = stroke == nil ? (color, nil) : (nil, color)
            guard let stroke else { return }
            (layer.lineWidth, layer.lineCap) = (stroke.width.points, Self.lineCap(stroke.cap))
        }

        /// A gradient shown through a path or its edge, both where they are in the scene: a square layer around what shows,
        /// whose ends Core Animation takes as fractions of it.
        private func show(
            _ gradient: Picture.Gradient, through path: CGPath, stroke: Picture.Stroke?, on layer: CAGradientLayer
        ) {
            // Square ends reach past half the width, never past all of it.
            let edge = stroke?.width.points ?? 0
            let shown = path.boundingBoxOfPath.insetBy(dx: -edge, dy: -edge)
            guard shown.width > 0, shown.height > 0 else {
                layer.frame = .zero
                return
            }
            // Square, as Core Animation slants a gradient's colours with its layer's sides: only in a square do they stay
            // straight across the way it goes.
            let side = max(shown.width, shown.height)
            let frame = CGRect(origin: shown.origin, size: CGSize(width: side, height: side))
            func end(_ point: Point) -> CGPoint {
                CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
            }
            layer.frame = frame
            layer.colors = gradient.stops.map { Self.cgColor($0.color) }
            layer.locations = gradient.stops.map { NSNumber(value: $0.location) }
            (layer.startPoint, layer.endPoint) = (end(gradient.start), end(gradient.end))
            let shape = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            var toLayer = CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
            draw(path.copy(using: &toLayer) ?? path, stroke: stroke, in: CGColor(gray: 0, alpha: 1), on: shape)
            layer.mask = shape
        }

        private func show(
            _ text: Picture.Text, as item: Picture.Item, _ difference: Picture.Difference, with kept: inout Kept?
        )
            -> CALayer
        {
            let (layer, before) = made(for: item, before: difference.before(item), with: &kept) { made in
                if case .text(let layer) = made { layer } else { nil }
            } _: {
                let layer = CAShapeLayer()
                return (layer, .text(layer))
            }
            guard before != item else { return layer }
            let last: Picture.Text? = if case .text(let text)? = before { text } else { nil }
            if last?.string != text.string || last?.font != text.font || last?.scale != text.scale {
                let drawn = Self.glyphs(of: text.string, in: text.font, scale: text.scale, pixels: scale)
                layer.path = drawn.outlines
                layer.sublayers = drawn.pictures.map { picture in
                    let holder = CALayer()
                    (holder.contents, holder.frame) = (picture.image, picture.frame)
                    return holder
                }
            }
            layer.fillColor = Self.cgColor(text.color)
            layer.bounds = CGRect(x: 0, y: 0, width: text.size.width.points, height: text.size.height.points)
            layer.position = CGPoint(x: text.center.x, y: text.center.y)
            layer.setAffineTransform(CGAffineTransform(rotationAngle: text.rotation.radians))
            layer.opacity = Float(text.opacity.value)
            return layer
        }

        /// A picture turned around its middle, shown through a path or its edge, both where they are in the scene; all of
        /// it through none.
        private func show(
            _ image: Picture.Image, _ picture: CGImage?, through path: CGPath?, stroke: Picture.Stroke?,
            on layer: CALayer
        ) {
            layer.contents = picture
            let (width, height) = (image.size.width.points, image.size.height.points)
            layer.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            layer.position = CGPoint(x: image.center.x, y: image.center.y)
            layer.setAffineTransform(CGAffineTransform(rotationAngle: image.rotation.radians))
            guard let path else {
                layer.mask = nil
                return
            }
            // The path in the picture's own space: moved back to its middle, turned back, and from its top left.
            var toLayer = CGAffineTransform(translationX: width / 2, y: height / 2)
                .rotated(by: -image.rotation.radians).translatedBy(x: -image.center.x, y: -image.center.y)
            let shape = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            draw(path.copy(using: &toLayer) ?? path, stroke: stroke, in: CGColor(gray: 0, alpha: 1), on: shape)
            layer.mask = shape
        }

        /// A line of text as the outlines of its glyphs, where Core Text sets them: the glyphs, kerning and ligatures
        /// layout measured, at the font's own size, then drawn `scale` times as big, as a scaled element's text is
        /// spaced as it is unscaled; from the line's top left, its baseline the font's ascent down. Outlines stay sharp
        /// at any size, where a text layer's bitmap can't grow past what Core Animation can make. A glyph in colours of its
        /// own, as an emoji is, has no outline: it's a picture, with so many `pixels` to a point of the scene.
        private static func glyphs(of string: String, in font: Blink.Font, scale: Double, pixels: Double) -> (
            outlines: CGPath, pictures: [(image: CGImage, frame: CGRect)]
        ) {
            let tracking = font.tracking * font.size.points
            let font = font.coreText
            let line = CTLineCreateWithAttributedString(
                CFAttributedStringCreate(nil, string as CFString, Blink.Font.attributes(font, tracking: tracking)))
            let path = CGMutablePath()
            var pictures: [(image: CGImage, frame: CGRect)] = []
            let baseline = CTFontGetAscent(font)
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let runFont = attributes[kCTFontAttributeName] as! CTFont
                let isInColor = CTFontGetSymbolicTraits(runFont).contains(.traitColorGlyphs)
                for (glyph, position) in zip(glyphs, positions) {
                    if isInColor, let (image, bounds) = picture(of: glyph, in: runFont, pixels: scale * pixels) {
                        pictures.append(
                            (
                                image,
                                CGRect(
                                    x: (position.x + bounds.minX) * scale,
                                    y: (baseline - position.y - bounds.maxY) * scale, width: bounds.width * scale,
                                    height: bounds.height * scale)
                            ))
                        continue
                    }
                    // Glyphs are drawn upwards from their baseline; the stage counts down from the top.
                    var place = CGAffineTransform(scaleX: scale, y: scale).translatedBy(
                        x: position.x, y: baseline - position.y
                    ).scaledBy(x: 1, y: -1)
                    if let outline = CTFontCreatePathForGlyph(runFont, glyph, &place) { path.addPath(outline) }
                }
            }
            return (path, pictures)
        }

        /// A glyph as its face draws it, with so many pixels to a point of its font, and where that is from its origin, up
        /// positive; none when it draws nothing.
        private static func picture(of glyph: CGGlyph, in font: CTFont, pixels: Double) -> (CGImage, CGRect)? {
            var glyph = glyph
            let bounds = CTFontGetBoundingRectsForGlyphs(font, .default, &glyph, nil, 1)
            guard bounds.width > 0, bounds.height > 0, pixels > 0 else { return nil }
            // Never bigger than a texture can be.
            let pixels = min(pixels, 4096 / max(bounds.width, bounds.height))
            let (width, height) = (
                Int((bounds.width * pixels).rounded(.up)), Int((bounds.height * pixels).rounded(.up))
            )
            guard
                let context = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.displayP3)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.scaleBy(x: Double(width) / bounds.width, y: Double(height) / bounds.height)
            var origin = CGPoint(x: -bounds.minX, y: -bounds.minY)
            CTFontDrawGlyphs(font, &glyph, &origin, 1, context)
            return context.makeImage().map { ($0, bounds) }
        }

        /// A path as Core Graphics draws it.
        private static func cgPath(_ path: Layer.Path) -> CGPath {
            let drawn = CGMutablePath()
            func cg(_ point: Point) -> CGPoint { CGPoint(x: point.x, y: point.y) }
            drawn.move(to: cg(path.start))
            for segment in path.segments {
                switch segment {
                case .move(let to): drawn.move(to: cg(to))
                case .line(let to): drawn.addLine(to: cg(to))
                case .quadratic(let control, let to): drawn.addQuadCurve(to: cg(to), control: cg(control))
                case .cubic(let control1, let control2, let to):
                    drawn.addCurve(to: cg(to), control1: cg(control1), control2: cg(control2))
                case .close: drawn.closeSubpath()
                }
            }
            return drawn
        }

        private static func lineCap(_ cap: Blink.Line.Cap) -> CAShapeLayerLineCap {
            switch cap {
            case .butt: .butt
            case .round: .round
            case .square: .square
            }
        }

        /// A turn around a point, as a transform of what's drawn in the scene's space.
        private static func turning(around center: Point, by angle: Angle) -> CGAffineTransform {
            CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle.radians)
                .translatedBy(x: -center.x, y: -center.y)
        }

        private static func cgColor(_ color: Blink.Color) -> CGColor {
            CGColor(
                colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
                components: [color.red, color.green, color.blue, color.alpha.value])!
        }
    }
#endif
