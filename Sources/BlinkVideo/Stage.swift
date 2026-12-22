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
        private var decoded: [ImageAsset: CGImage] = [:]

        /// The layers an item is drawn with.
        private enum Drawn {
            case box(DrawnShape)
            /// A line of text as its glyphs' outlines, and the text they were made from.
            case text(CAShapeLayer, shown: Picture.Text)
            case line(DrawnLine)
            case shape(DrawnShape)
            /// A layer showing a picture: an image's, or a video's frame.
            case contents(CALayer)
            /// A layer holding what a masked item holds, whose mask is a layer holding its mask's items.
            case masked(holder: CALayer, mask: CALayer)
            /// A layer holding what a filtered item holds, with the filter on it.
            case filtered(holder: CALayer)
            /// A layer showing glass's picture.
            case glass(CALayer)

            /// Its layers in the stage's own tree: hidden together when it isn't in a picture.
            var layers: [CALayer] {
                switch self {
                case .box(let box): [box.shape, box.gradient]
                case .text(let layer, _): [layer]
                case .line(let line): [line.stroke, line.arrowheads]
                case .shape(let shape): [shape.shape, shape.gradient]
                case .contents(let layer): [layer]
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
        }
        private struct DrawnLine {
            let stroke: CAShapeLayer
            let arrowheads: CAShapeLayer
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

        /// Draws a picture into the target texture, and waits until it's there. Each glass in it is drawn first, in
        /// order, in its own area only: what's drawn before it, then its shape alone, then its picture made from both
        /// on the GPU.
        func draw(_ picture: Picture, frames: [Identity: CGImage] = [:]) throws {
            self.frames = frames
            glazed = [:]
            for case .filtered(let filtered) in picture.everyItem {
                guard case .glass(let look) = filtered.filter, let area = Picture.area(of: filtered, look) else {
                    continue
                }
                // Its area in the frame's pixels: from the pixel its corner is in, as many as it spans and one more, so a
                // glass that moves keeps its size; within the frame.
                let (left, top) = (area.origin.x * scale, area.origin.y * scale)
                let (x0, y0) = (max(0, Int(left.rounded(.down))), max(0, Int(top.rounded(.down))))
                let (x1, y1) = (
                    min(width, Int(left.rounded(.down)) + Int((area.size.width.points * scale).rounded(.up)) + 1),
                    min(height, Int(top.rounded(.down)) + Int((area.size.height.points * scale).rounded(.up)) + 1)
                )
                guard x1 > x0, y1 > y0 else { continue }
                let part = (x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                let phase = (x: left - Double(x0), y: top - Double(y0))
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

        /// Draws items into the target texture, and waits until they're there; nothing else drawn before shows. Only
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
            // The renderer draws on our queue, so a buffer committed after it completes after it.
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
                case .line(let line): show(line, depth: depth, in: parent)
                case .path(let painted): show(painted, depth: depth, in: parent)
                case .image(let image): show(image, depth: depth, in: parent)
                case .video(let video): show(video, depth: depth, in: parent)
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
            let path = CGPath(
                roundedRect: CGRect(
                    x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                    width: box.size.width.points, height: box.size.height.points),
                cornerWidth: box.radius.points, cornerHeight: box.radius.points,
                transform: [Self.turning(around: box.center, by: box.rotation)])
            layers.shape.isHidden = false
            layers.shape.path = path
            layers.shape.opacity = Float(box.opacity.value)
            layers.shape.zPosition = CGFloat(depth * 2 + 1)
            layers.gradient.isHidden = true
            switch box.paint {
            case .fill(let color):
                (layers.shape.fillColor, layers.shape.strokeColor) = (Self.cgColor(color), nil)
            case .gradient(let gradient):
                (layers.shape.fillColor, layers.shape.strokeColor) = (nil, nil)
                fill(layers.gradient, path, with: gradient, opacity: box.opacity, depth: depth)
            case .stroke(let color, let width):
                (layers.shape.fillColor, layers.shape.strokeColor, layers.shape.lineWidth) = (
                    nil, Self.cgColor(color), width.points
                )
            }
        }

        private func made(in parent: CALayer) -> DrawnShape {
            let layers = DrawnShape(shape: CAShapeLayer(), gradient: CAGradientLayer())
            parent.addSublayer(layers.shape)
            parent.addSublayer(layers.gradient)
            return layers
        }

        /// A gradient shown through a path, both where they are in the scene: a layer as big as the path, whose ends
        /// Core Animation takes as fractions of it.
        private func fill(
            _ layer: CAGradientLayer, _ path: CGPath, with gradient: Picture.Gradient, opacity: Opacity, depth: Int
        ) {
            let frame = path.boundingBoxOfPath
            guard frame.width > 0, frame.height > 0 else { return }
            func end(_ point: Point) -> CGPoint {
                CGPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height)
            }
            layer.isHidden = false
            layer.frame = frame
            layer.opacity = Float(opacity.value)
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.colors = gradient.stops.map { Self.cgColor($0.color) }
            layer.locations = gradient.stops.map { NSNumber(value: $0.location) }
            (layer.startPoint, layer.endPoint) = (end(gradient.start), end(gradient.end))
            let shape = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            var toLayer = CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
            shape.path = path.copy(using: &toLayer)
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
                layer.path = Self.outlines(of: text.string, in: text.font.coreText, scale: text.scale)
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

        /// A line: its stroke trimmed as Core Animation trims, with `strokeStart` and `strokeEnd`, and its arrowheads.
        private func show(_ line: Picture.Line, depth: Int, in parent: CALayer) {
            let layers: DrawnLine
            if case .line(let existing) = drawn[line.identity] {
                layers = existing
            } else {
                layers = DrawnLine(stroke: CAShapeLayer(), arrowheads: CAShapeLayer())
                layers.stroke.fillColor = nil
                layers.stroke.lineJoin = .round
                parent.addSublayer(layers.stroke)
                parent.addSublayer(layers.arrowheads)
                drawn[line.identity] = .line(layers)
            }
            let drawing = line.drawing
            layers.stroke.path = Self.cgPath(drawing.path)
            layers.stroke.strokeStart = drawing.from
            layers.stroke.strokeEnd = drawing.to
            layers.stroke.strokeColor = Self.cgColor(line.color)
            layers.stroke.lineWidth = line.width.points
            layers.stroke.lineCap = Self.lineCap(line.cap)
            let heads = CGMutablePath()
            for head in drawing.arrowheads {
                heads.addLines(between: head.map { CGPoint(x: $0.x, y: $0.y) })
                heads.closeSubpath()
            }
            layers.arrowheads.path = heads
            layers.arrowheads.fillColor = Self.cgColor(line.color)
            for layer in [layers.stroke, layers.arrowheads] {
                layer.opacity = Float(line.opacity.value)
                layer.zPosition = CGFloat(depth * 2 + 1)
                layer.isHidden = false
            }
        }

        private func show(_ shape: Picture.PaintedPath, depth: Int, in parent: CALayer) {
            let layers: DrawnShape
            if case .shape(let existing) = drawn[shape.identity] {
                layers = existing
            } else {
                forget(shape.identity)
                layers = made(in: parent)
                layers.shape.lineJoin = .round
                drawn[shape.identity] = .shape(layers)
            }
            let (layer, path) = (layers.shape, Self.cgPath(shape.path))
            layer.path = path
            layers.gradient.isHidden = true
            switch shape.paint {
            case .fill(let color):
                (layer.fillColor, layer.strokeColor, layer.strokeStart, layer.strokeEnd) = (
                    Self.cgColor(color), nil, 0, 1
                )
                layer.isHidden = false
            case .gradient(let gradient):
                layer.isHidden = true
                fill(layers.gradient, path, with: gradient, opacity: shape.opacity, depth: depth)
            case .stroke(let color, let width, let cap, let from, let to):
                (layer.fillColor, layer.strokeColor, layer.lineWidth, layer.lineCap) = (
                    nil, Self.cgColor(color), width.points, Self.lineCap(cap)
                )
                (layer.strokeStart, layer.strokeEnd) = (from, to)
                // A stroke of nothing still draws its caps: none shows instead.
                layer.isHidden = to - from <= 0.00001
            }
            layer.opacity = Float(shape.opacity.value)
            layer.zPosition = CGFloat(depth * 2 + 1)
        }

        private func show(_ image: Picture.Image, depth: Int, in parent: CALayer) {
            let layer = contentsLayer(for: image.identity, in: parent)
            let picture =
                decoded[image.asset]
                ?? {
                    let made = Pictures.decoded(image.asset)
                    decoded[image.asset] = made
                    return made
                }()
            layer.contents = picture
            layer.bounds = CGRect(x: 0, y: 0, width: image.size.width.points, height: image.size.height.points)
            layer.position = CGPoint(x: image.center.x, y: image.center.y)
            layer.setAffineTransform(CGAffineTransform(rotationAngle: image.rotation.radians))
            layer.opacity = Float(image.opacity.value)
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.isHidden = false
        }

        /// A line of text as the outlines of its glyphs, where Core Text sets them: the glyphs, kerning and ligatures
        /// layout measured, at the font's own size, then drawn `scale` times as big, as a scaled element's text is
        /// spaced as it is unscaled; from the line's top left, its baseline the font's ascent down. Outlines stay sharp
        /// at any size, where a text layer's bitmap can't grow past what Core Animation can make.
        private static func outlines(of string: String, in font: CTFont, scale: Double) -> CGPath {
            let line = CTLineCreateWithAttributedString(
                CFAttributedStringCreate(nil, string as CFString, [kCTFontAttributeName: font] as CFDictionary))
            let path = CGMutablePath()
            let baseline = CTFontGetAscent(font)
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
                CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                let attributes = CTRunGetAttributes(run) as NSDictionary
                let runFont = attributes[kCTFontAttributeName] as! CTFont
                for (glyph, position) in zip(glyphs, positions) {
                    // Glyphs are drawn upwards from their baseline; the stage counts down from the top.
                    var place = CGAffineTransform(scaleX: scale, y: scale).translatedBy(
                        x: position.x, y: baseline - position.y
                    ).scaledBy(x: 1, y: -1)
                    if let outline = CTFontCreatePathForGlyph(runFont, glyph, &place) { path.addPath(outline) }
                }
            }
            return path
        }

        /// The layer showing an image's or a video's picture, made the first time.
        private func contentsLayer(for identity: Identity, in parent: CALayer) -> CALayer {
            if case .contents(let layer) = drawn[identity] { return layer }
            let layer = CALayer()
            layer.contentsGravity = .resize
            parent.addSublayer(layer)
            drawn[identity] = .contents(layer)
            return layer
        }

        /// A video's frame, turned around its middle.
        private func show(_ video: Picture.Video, depth: Int, in parent: CALayer) {
            let layer = contentsLayer(for: video.identity, in: parent)
            layer.contents = frames[video.identity]
            layer.bounds = CGRect(x: 0, y: 0, width: video.size.width.points, height: video.size.height.points)
            layer.position = CGPoint(x: video.center.x, y: video.center.y)
            layer.setAffineTransform(CGAffineTransform(rotationAngle: video.rotation.radians))
            layer.opacity = Float(video.opacity.value)
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.isHidden = false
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
