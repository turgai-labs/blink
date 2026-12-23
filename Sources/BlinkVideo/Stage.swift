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

    /// Pictures drawn with Core Animation into a Metal texture, offscreen. The shell around the pure picture: it owns
    /// layers, a texture and a GPU queue, so only the renderer that made it uses it.
    final class Stage {
        let width: Int
        let height: Int
        let pixelFormat: MTLPixelFormat
        private let target: any MTLTexture
        private let commands: any MTLCommandQueue
        private let renderer: CARenderer
        private let content = CALayer()
        private let colorSpace: CGColorSpace
        private let textureCache: CVMetalTextureCache
        /// What's been drawn for each item, by its identity, kept from picture to picture.
        private var drawn: [Identity: Drawn] = [:]
        /// The frames of the videos in the picture being drawn, decoded before it's drawn.
        private var frames: [Identity: CGImage] = [:]
        /// Each glass's picture for the picture being drawn, made before it's drawn, and where it goes in the scene's
        /// points.
        private var glazed: [Identity: (image: CGImage, frame: CGRect)] = [:]
        /// Glass drawn on the GPU, made the first time a picture has glass.
        private var glazing: Glazing?
        /// Each glass's shape, made from its drawing and kept while it holds still in itself: what it's made for, how big
        /// in pixels, and where it was within its first pixel when made.
        private var shapes:
            [Identity: (key: GlassMap.Key, size: (Int, Int), phase: (x: Double, y: Double), shape: Glazing.Shape)] = [:]
        private let device: any MTLDevice
        private let scale: Double
        /// The scene's background.
        private let ground: CGColor
        /// Each picture file decoded once.
        private var pictures: [ImageAsset: CGImage] = [:]

        /// The layers an item is drawn with.
        private enum Drawn {
            case box(DrawnShape)
            /// A line of text as its glyphs' outlines, those that are pictures on layers in it, and the text they were made
            /// from.
            case text(CAShapeLayer, shown: Picture.Text)
            case shape(DrawnShape)
            /// A layer holding what a masked item holds, whose mask is a layer holding its mask's items.
            case masked(holder: CALayer, mask: CALayer)
            /// A layer holding what a filtered item holds, with the filter on it.
            case filtered(holder: CALayer)
            /// A layer showing glass's picture.
            case glass(CALayer)

            /// Its layers in the stage's own tree: hidden together when it isn't in a picture.
            var layers: [CALayer] {
                switch self {
                case .box(let box): box.layers
                case .text(let layer, _): [layer]
                case .shape(let shape): shape.layers
                case .masked(let holder, _): [holder]
                case .filtered(let holder): [holder]
                case .glass(let layer): [layer]
                }
            }
        }

        private struct DrawnShape {
            let shape: CAShapeLayer
            /// A gradient, as big as the shape it's shown through.
            let gradient: CAGradientLayer
            /// A picture, an image's or a video's frame, as big as it's drawn.
            let picture: CALayer

            var layers: [CALayer] { [shape, gradient, picture] }
        }

        init(
            scene: Blink.Scene, scale: Double, depth: VideoRenderer.Format.Depth, device: any MTLDevice,
            commands: any MTLCommandQueue
        ) throws {
            (self.commands, self.device, self.scale) = (commands, device, scale)
            width = Int((scene.size.width.points * scale).rounded())
            height = Int((scene.size.height.points * scale).rounded())
            (pixelFormat, colorSpace) =
                switch depth {
                case .sRGB8: (.bgra8Unorm, CGColorSpace(name: CGColorSpace.sRGB)!)
                case .displayP3TenBit: (.bgr10a2Unorm, CGColorSpace(name: CGColorSpace.displayP3)!)
                }

            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: pixelFormat, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared  // CARenderer leaves a private texture unpainted (pink)
            guard let target = device.makeTexture(descriptor: descriptor) else { throw VideoRenderer.Failure.noTexture }
            self.target = target

            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
            guard let cache else { throw VideoRenderer.Failure.noTexture }
            textureCache = cache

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

            renderer = CARenderer(
                mtlTexture: target,
                options: [kCARendererMetalCommandQueue: commands, kCARendererColorSpace: colorSpace])
            renderer.layer = root
            renderer.bounds = root.bounds
        }

        /// Draws a picture into the target texture. Each glass in it is drawn first, in
        /// order, in its own area only: what's drawn before it, then its shape alone, then its picture made from both
        /// on the GPU.
        func draw(_ picture: Picture, frames: [Identity: CGImage] = [:]) throws {
            self.frames = frames
            glazed = [:]
            for case .filtered(let filtered) in picture.everyItem {
                guard case .glass(let look) = filtered.filter, let area = Picture.area(of: filtered, look) else {
                    continue
                }
                guard let part = Picture.pixels(of: area, at: scale, in: (width, height)) else { continue }
                let phase = (x: area.origin.x * scale - Double(part.x), y: area.origin.y * scale - Double(part.y))
                let glazing = try self.glazing ?? Glazing(device: device, commands: commands)
                self.glazing = glazing
                // Its shape, kept while it holds still in itself; else made again from its drawing on black and on
                // white, where it is as opaque as the two are alike: Core Animation's offscreen frames are opaque, so its
                // own alpha can't say.
                let key = GlassMap.Key(filtered, look, in: area)
                let shape: Glazing.Shape
                let offset: (x: Double, y: Double)
                if let kept = shapes[filtered.identity], kept.key == key, kept.size == (part.width, part.height) {
                    (shape, offset) = (kept.shape, (phase.x - kept.phase.x, phase.y - kept.phase.y))
                } else {
                    render(filtered.items, on: CGColor(gray: 0, alpha: 1), in: part)
                    let onBlack = try glazing.copy(target, part)
                    render(filtered.items, on: CGColor(gray: 1, alpha: 1), in: part)
                    let onWhite = try glazing.copy(target, part)
                    guard let made = try glazing.shape(look, onBlack: onBlack, onWhite: onWhite, scale: scale) else {
                        continue
                    }
                    shapes[filtered.identity] = (key, (part.width, part.height), phase, made)
                    (shape, offset) = (made, (0, 0))
                }
                render(Picture.items(picture.items, before: filtered.identity), on: ground, in: part)
                let behind = try glazing.copy(target, part)
                let image = try glazing.glass(
                    look, behind: behind, shape: shape, offset: offset, scale: scale, colorSpace: colorSpace)
                glazed[filtered.identity] = (
                    image,
                    CGRect(
                        x: Double(part.x) / scale, y: Double(part.y) / scale, width: Double(part.width) / scale,
                        height: Double(part.height) / scale)
                )
            }
            render(picture.items, on: ground)
        }

        /// Draws items into the target texture, for whatever comes after it on the queue; nothing else drawn before shows. Only
        /// within a part of it, in pixels from its top left, when given one.
        private func render(
            _ items: [Picture.Item], on background: CGColor,
            in part: (x: Int, y: Int, width: Int, height: Int)? = nil
        ) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            renderer.layer?.backgroundColor = background
            show(items, in: content)
            // What glass holds is drawn only as its shape: its picture is the glass's.
            func shown(_ items: [Picture.Item]) -> [Identity] {
                items.flatMap { item -> [Identity] in
                    if case .filtered(let filtered) = item, case .glass = filtered.filter { return [item.identity] }
                    return [item.identity] + shown(item.subitems)
                }
            }
            let showing = Set(shown(items))
            for (identity, item) in drawn where !showing.contains(identity) {
                for layer in item.layers { layer.isHidden = true }
            }
            CATransaction.commit()
            CATransaction.flush()

            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(
                part.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) } ?? renderer.bounds)
            renderer.render()
            renderer.endFrame()
        }

        /// Waits until all that's been drawn is there, for the CPU to read. The renderer draws on our queue, so a buffer
        /// committed after it completes after it; what the GPU itself reads next needs no waiting for.
        private func finish() {
            let done = commands.makeCommandBuffer()!
            done.commit()
            done.waitUntilCompleted()
        }

        /// Copies the last drawn frame into a pixel buffer of the stage's format.
        func copy(into pixelBuffer: CVPixelBuffer) throws {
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
            buffer.commit()
            buffer.waitUntilCompleted()
        }

        /// The last drawn frame as an image tagged with its colour space. 8-bit stages only.
        func image() throws -> CGImage {
            guard pixelFormat == .bgra8Unorm else { throw VideoRenderer.Failure.image }
            finish()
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

        /// Items into a layer, those behind first.
        private func show(_ items: [Picture.Item], in parent: CALayer) {
            for (depth, item) in items.enumerated() {
                switch item {
                case .box(let box): show(box, depth: depth, in: parent)
                case .text(let text): show(text, depth: depth, in: parent)
                case .path(let painted): show(painted, depth: depth, in: parent)
                case .masked(let masked): show(masked, depth: depth, in: parent)
                case .filtered(let filtered): show(filtered, depth: depth, in: parent)
                }
            }
        }

        /// Filtered items in a layer of their own, which Core Animation blurs or shadows as one picture: a shadow is
        /// of all the layer holds, as the layer has no shadow path of its own.
        private func show(_ filtered: Picture.Filtered, depth: Int, in parent: CALayer) {
            if case .glass = filtered.filter { return show(glass: filtered, depth: depth, in: parent) }
            let holder: CALayer
            if case .filtered(let existing) = drawn[filtered.identity] {
                holder = existing
            } else {
                holder = CALayer()
                holder.frame = parent.bounds
                parent.addSublayer(holder)
                drawn[filtered.identity] = .filtered(holder: holder)
            }
            holder.zPosition = CGFloat(depth * 2 + 1)
            holder.isHidden = false
            switch filtered.filter {
            case .blur(let radius):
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
            show(filtered.items, in: holder)
        }

        /// Glass's picture, made before the picture was drawn, over its area.
        private func show(glass filtered: Picture.Filtered, depth: Int, in parent: CALayer) {
            let layer: CALayer
            if case .glass(let existing) = drawn[filtered.identity] {
                layer = existing
            } else {
                layer = CALayer()
                layer.contentsGravity = .resize
                parent.addSublayer(layer)
                drawn[filtered.identity] = .glass(layer)
            }
            layer.frame = glazed[filtered.identity]?.frame ?? .zero
            layer.contents = glazed[filtered.identity]?.image
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.isHidden = false
        }

        /// How much of Core Animation's shadow radius blurs as much as one standard deviation does.
        private static var shadowRadiusPerDeviation: Double { 1 }

        private func show(_ masked: Picture.Masked, depth: Int, in parent: CALayer) {
            let layers: (holder: CALayer, mask: CALayer)
            if case .masked(let holder, let mask) = drawn[masked.identity] {
                layers = (holder, mask)
            } else {
                layers = (CALayer(), CALayer())
                layers.holder.frame = parent.bounds
                layers.mask.frame = parent.bounds
                layers.holder.mask = layers.mask
                parent.addSublayer(layers.holder)
                drawn[masked.identity] = .masked(holder: layers.holder, mask: layers.mask)
            }
            layers.holder.zPosition = CGFloat(depth * 2 + 1)
            layers.holder.isHidden = false
            show(masked.items, in: layers.holder)
            show(masked.mask, in: layers.mask)
        }

        /// Takes away what an element was drawn with, when it's now drawn with something else: a shape on its way from a
        /// star to a circle is a path, then a box.
        private func forget(_ identity: Identity) {
            for layer in drawn.removeValue(forKey: identity)?.layers ?? [] { layer.removeFromSuperlayer() }
        }

        private func show(_ box: Picture.Box, depth: Int, in parent: CALayer) {
            let layers: DrawnShape
            if case .box(let existing) = drawn[box.identity] {
                layers = existing
            } else {
                forget(box.identity)
                layers = made(in: parent)
                drawn[box.identity] = .box(layers)
            }
            let whole = box.whole != nil
            let path = CGPath(
                roundedRect: CGRect(
                    x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                    width: box.size.width.points, height: box.size.height.points),
                cornerWidth: box.radius.points, cornerHeight: box.radius.points,
                transform: [Self.turning(around: box.center, by: box.rotation)])
            paint(
                layers, path, with: box.paint, frame: frames[box.identity], stroke: box.stroke, isWhole: whole,
                opacity: box.opacity, depth: depth)
        }

        private func made(in parent: CALayer) -> DrawnShape {
            let layers = DrawnShape(shape: CAShapeLayer(), gradient: CAGradientLayer(), picture: CALayer())
            layers.picture.contentsGravity = .resize
            for layer in layers.layers { parent.addSublayer(layer) }
            return layers
        }

        /// A path painted inside or along its edge: a colour is the shape layer's own, and a gradient or a picture shows
        /// through it, a picture that's whole as it is.
        private func paint(
            _ layers: DrawnShape, _ path: CGPath, with paint: Picture.Paint, frame: CGImage?, stroke: Picture.Stroke?,
            isWhole: Bool = false, opacity: Opacity, depth: Int
        ) {
            for layer in layers.layers {
                layer.opacity = Float(opacity.value)
                layer.zPosition = CGFloat(depth * 2 + 1)
                layer.isHidden = true
            }
            guard stroke?.shows ?? true else { return }
            switch paint {
            case .color(let color):
                layers.shape.isHidden = false
                draw(path, stroke: stroke, in: Self.cgColor(color), on: layers.shape)
            case .gradient(let gradient): show(gradient, through: path, stroke: stroke, on: layers.gradient)
            case .picture(let image):
                let picture: CGImage? = if case .image(let asset) = image.content { decoded(asset) } else { frame }
                show(image, picture, through: isWhole ? nil : path, stroke: stroke, on: layers.picture)
            }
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
            guard shown.width > 0, shown.height > 0 else { return }
            // Square, as Core Animation slants a gradient's colours with its layer's sides: only in a square do they stay
            // straight across the way it goes.
            let side = max(shown.width, shown.height)
            let frame = CGRect(origin: shown.origin, size: CGSize(width: side, height: side))
            func end(_ point: Point) -> CGPoint {
                CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
            }
            layer.isHidden = false
            layer.frame = frame
            layer.colors = gradient.stops.map { Self.cgColor($0.color) }
            layer.locations = gradient.stops.map { NSNumber(value: $0.location) }
            (layer.startPoint, layer.endPoint) = (end(gradient.start), end(gradient.end))
            let shape = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            var toLayer = CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
            draw(path.copy(using: &toLayer) ?? path, stroke: stroke, in: CGColor(gray: 0, alpha: 1), on: shape)
            layer.mask = shape
        }

        private func show(_ text: Picture.Text, depth: Int, in parent: CALayer) {
            let layer: CAShapeLayer
            var previous: Picture.Text?
            if case .text(let existing, let shown) = drawn[text.identity] {
                (layer, previous) = (existing, shown)
            } else {
                layer = CAShapeLayer()
                parent.addSublayer(layer)
            }
            if previous?.string != text.string || previous?.font != text.font || previous?.scale != text.scale {
                let drawn = Self.glyphs(of: text.string, in: text.font.coreText, scale: text.scale, pixels: scale)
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
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.isHidden = false
            drawn[text.identity] = .text(layer, shown: text)
        }

        private func show(_ shape: Picture.PaintedPath, depth: Int, in parent: CALayer) {
            let layers: DrawnShape
            if case .shape(let existing) = drawn[shape.identity] {
                layers = existing
            } else {
                forget(shape.identity)
                layers = made(in: parent)
                drawn[shape.identity] = .shape(layers)
            }
            // Cut already, not with the layer's own `strokeEnd`, which measures a curve otherwise.
            paint(
                layers, Self.cgPath(shape.shown), with: shape.paint, frame: frames[shape.identity],
                stroke: shape.stroke,
                opacity: shape.opacity, depth: depth)
        }

        /// A picture turned around its middle, shown through a path or its edge, both where they are in the scene; all of
        /// it through none.
        private func show(
            _ image: Picture.Image, _ picture: CGImage?, through path: CGPath?, stroke: Picture.Stroke?,
            on layer: CALayer
        ) {
            layer.isHidden = false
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

        private func decoded(_ asset: ImageAsset) -> CGImage? {
            if let picture = pictures[asset] { return picture }
            let picture = Pictures.decoded(asset)
            pictures[asset] = picture
            return picture
        }

        /// A line of text as the outlines of its glyphs, where Core Text sets them: the glyphs, kerning and ligatures
        /// layout measured, at the font's own size, then drawn `scale` times as big, as a scaled element's text is
        /// spaced as it is unscaled; from the line's top left, its baseline the font's ascent down. Outlines stay sharp
        /// at any size, where a text layer's bitmap can't grow past what Core Animation can make. A glyph in colours of its
        /// own, as an emoji is, has no outline: it's a picture, with so many `pixels` to a point of the scene.
        private static func glyphs(of string: String, in font: CTFont, scale: Double, pixels: Double) -> (
            outlines: CGPath, pictures: [(image: CGImage, frame: CGRect)]
        ) {
            let line = CTLineCreateWithAttributedString(
                CFAttributedStringCreate(nil, string as CFString, [kCTFontAttributeName: font] as CFDictionary))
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
