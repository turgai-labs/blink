#if canImport(AVFoundation)
    internal import Blink
    internal import BlinkCoreText
    internal import BlinkLayout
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
        private var boxes: [Identity: DrawnBox] = [:]
        private var texts: [Identity: DrawnText] = [:]
        private var lines: [Identity: DrawnLine] = [:]
        private var shapes: [Identity: CAShapeLayer] = [:]
        private var images: [Identity: CALayer] = [:]
        /// For each masked item, a layer holding what it holds, whose mask is a layer holding its mask's items.
        private var masks: [Identity: (holder: CALayer, mask: CALayer)] = [:]
        /// Each picture file decoded once.
        private var decoded: [ImageAsset: CGImage] = [:]

        private struct DrawnBox {
            let shape: CAShapeLayer
            let glow: CAShapeLayer
            /// A gradient filling the box, in the box's own space, shown through its shape.
            let gradient: CAGradientLayer
        }
        private struct DrawnText {
            let layer: CAShapeLayer
            let shown: Picture.Text
        }
        private struct DrawnLine {
            let stroke: CAShapeLayer
            let arrowheads: CAShapeLayer
        }

        init(
            scene: Blink.Scene, scale: Double, depth: Video.Format.Depth, device: any MTLDevice,
            commands: any MTLCommandQueue
        ) throws {
            self.commands = commands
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
            guard let target = device.makeTexture(descriptor: descriptor) else { throw Video.Failure.noTexture }
            self.target = target

            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
            guard let cache else { throw Video.Failure.noTexture }
            textureCache = cache

            let root = CALayer()
            root.frame = CGRect(x: 0, y: 0, width: width, height: height)
            root.isGeometryFlipped = true
            root.backgroundColor = Self.cgColor(scene.background)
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

        /// Draws a picture into the target texture, and waits until it's there.
        func draw(_ picture: Picture) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            show(picture.items, in: content)
            let shown = Self.identities(of: picture.items)
            for (identity, layers) in boxes where !shown.contains(identity) {
                layers.shape.isHidden = true
                layers.glow.isHidden = true
                layers.gradient.isHidden = true
            }
            for (identity, text) in texts where !shown.contains(identity) { text.layer.isHidden = true }
            for (identity, line) in lines where !shown.contains(identity) {
                line.stroke.isHidden = true
                line.arrowheads.isHidden = true
            }
            for (identity, shape) in shapes where !shown.contains(identity) { shape.isHidden = true }
            for (identity, image) in images where !shown.contains(identity) { image.isHidden = true }
            for (identity, masked) in masks where !shown.contains(identity) { masked.holder.isHidden = true }
            CATransaction.commit()
            CATransaction.flush()

            renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
            renderer.addUpdate(renderer.bounds)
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
                throw Video.Failure.noTexture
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
            guard pixelFormat == .bgra8Unorm else { throw Video.Failure.image }
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            let info = CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                let image = CGImage(
                    width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { throw Video.Failure.image }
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
                case .shape(let shape): show(shape, depth: depth, in: parent)
                case .image(let image): show(image, depth: depth, in: parent)
                case .masked(let masked): show(masked, depth: depth, in: parent)
                }
            }
        }

        /// Every item a picture shows, those in masked ones and their masks too.
        private static func identities(of items: [Picture.Item]) -> Set<Identity> {
            items.reduce(into: Set<Identity>()) { shown, item in
                shown.insert(item.identity)
                if case .masked(let masked) = item {
                    shown.formUnion(identities(of: masked.items))
                    shown.formUnion(identities(of: masked.mask))
                }
            }
        }

        private func show(_ masked: Picture.Masked, depth: Int, in parent: CALayer) {
            let layers =
                masks[masked.identity]
                ?? {
                    let made = (holder: CALayer(), mask: CALayer())
                    made.holder.frame = parent.bounds
                    made.mask.frame = parent.bounds
                    made.holder.mask = made.mask
                    parent.addSublayer(made.holder)
                    masks[masked.identity] = made
                    return made
                }()
            layers.holder.zPosition = CGFloat(depth * 2 + 1)
            layers.holder.isHidden = false
            show(masked.items, in: layers.holder)
            show(masked.mask, in: layers.mask)
        }

        private func show(_ box: Picture.Box, depth: Int, in parent: CALayer) {
            let layers = boxes[box.identity] ?? made(for: box.identity, in: parent)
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
                let fill = layers.gradient
                let bounds = CGRect(x: 0, y: 0, width: box.size.width.points, height: box.size.height.points)
                fill.isHidden = false
                fill.bounds = bounds
                fill.position = CGPoint(x: box.center.x, y: box.center.y)
                fill.setAffineTransform(CGAffineTransform(rotationAngle: box.rotation.radians))
                fill.opacity = Float(box.opacity.value)
                fill.zPosition = CGFloat(depth * 2 + 1)
                fill.colors = gradient.stops.map { Self.cgColor($0.color) }
                fill.locations = gradient.stops.map { NSNumber(value: $0.location) }
                fill.startPoint = CGPoint(x: gradient.start.x, y: gradient.start.y)
                fill.endPoint = CGPoint(x: gradient.end.x, y: gradient.end.y)
                let shape = (fill.mask as? CAShapeLayer) ?? CAShapeLayer()
                shape.path = CGPath(
                    roundedRect: bounds, cornerWidth: box.radius.points, cornerHeight: box.radius.points,
                    transform: nil)
                fill.mask = shape
            case .stroke(let color, let width):
                (layers.shape.fillColor, layers.shape.strokeColor, layers.shape.lineWidth) = (
                    nil, Self.cgColor(color), width.points
                )
            }
            switch box.glow {
            case .some(let glow):
                layers.glow.isHidden = false
                layers.glow.path = path
                layers.glow.fillColor = Self.cgColor(glow.color)
                layers.glow.opacity = Float((glow.opacity * box.opacity).value)
                layers.glow.zPosition = CGFloat(depth * 2)
                let blur = (layers.glow.filters?.first as? CIFilter)?.value(forKey: kCIInputRadiusKey) as? Double
                if blur != glow.radius.points {
                    layers.glow.filters = [
                        CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: glow.radius.points])!
                    ]
                }
            case .none:
                layers.glow.isHidden = true
            }
        }

        private func made(for identity: Identity, in parent: CALayer) -> DrawnBox {
            let layers = DrawnBox(shape: CAShapeLayer(), glow: CAShapeLayer(), gradient: CAGradientLayer())
            parent.addSublayer(layers.glow)
            parent.addSublayer(layers.shape)
            parent.addSublayer(layers.gradient)
            boxes[identity] = layers
            return layers
        }

        private func show(_ text: Picture.Text, depth: Int, in parent: CALayer) {
            let layer =
                texts[text.identity]?.layer
                ?? {
                    let made = CAShapeLayer()
                    parent.addSublayer(made)
                    return made
                }()
            let previous = texts[text.identity]?.shown
            if previous?.string != text.string || previous?.font != text.font {
                layer.path = Self.outlines(of: text.string, in: text.font.coreText)
            }
            layer.fillColor = Self.cgColor(text.color)
            layer.bounds = CGRect(x: 0, y: 0, width: text.size.width.points, height: text.size.height.points)
            layer.position = CGPoint(x: text.center.x, y: text.center.y)
            layer.setAffineTransform(CGAffineTransform(rotationAngle: text.rotation.radians))
            layer.opacity = Float(text.opacity.value)
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.isHidden = false
            texts[text.identity] = DrawnText(layer: layer, shown: text)
        }

        /// A line: its stroke trimmed as Core Animation trims, with `strokeStart` and `strokeEnd`, and its arrowheads.
        private func show(_ line: Picture.Line, depth: Int, in parent: CALayer) {
            let drawn =
                lines[line.identity]
                ?? {
                    let made = DrawnLine(stroke: CAShapeLayer(), arrowheads: CAShapeLayer())
                    made.stroke.fillColor = nil
                    made.stroke.lineJoin = .round
                    parent.addSublayer(made.stroke)
                    parent.addSublayer(made.arrowheads)
                    lines[line.identity] = made
                    return made
                }()
            let drawing = line.drawing
            drawn.stroke.path = Self.cgPath(drawing.path)
            drawn.stroke.strokeStart = drawing.from
            drawn.stroke.strokeEnd = drawing.to
            drawn.stroke.strokeColor = Self.cgColor(line.color)
            drawn.stroke.lineWidth = line.width.points
            drawn.stroke.lineCap = Self.lineCap(line.cap)
            let heads = CGMutablePath()
            for head in drawing.arrowheads {
                heads.addLines(between: head.map { CGPoint(x: $0.x, y: $0.y) })
                heads.closeSubpath()
            }
            drawn.arrowheads.path = heads
            drawn.arrowheads.fillColor = Self.cgColor(line.color)
            for layer in [drawn.stroke, drawn.arrowheads] {
                layer.opacity = Float(line.opacity.value)
                layer.zPosition = CGFloat(depth * 2 + 1)
                layer.isHidden = false
            }
        }

        private func show(_ shape: Picture.Shape, depth: Int, in parent: CALayer) {
            let layer =
                shapes[shape.identity]
                ?? {
                    let made = CAShapeLayer()
                    made.lineJoin = .round
                    parent.addSublayer(made)
                    shapes[shape.identity] = made
                    return made
                }()
            layer.path = Self.cgPath(shape.path)
            switch shape.paint {
            case .fill(let color):
                (layer.fillColor, layer.strokeColor, layer.strokeStart, layer.strokeEnd) = (
                    Self.cgColor(color), nil, 0, 1
                )
                layer.isHidden = false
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
            let layer =
                images[image.identity]
                ?? {
                    let made = CALayer()
                    made.contentsGravity = .resize
                    parent.addSublayer(made)
                    images[image.identity] = made
                    return made
                }()
            let picture =
                decoded[image.asset]
                ?? {
                    let made = CGImageSourceCreateWithData(Data(image.asset.bytes) as CFData, nil).flatMap {
                        CGImageSourceCreateImageAtIndex($0, 0, nil)
                    }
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
        /// layout measured, from the line's top left, its baseline the font's ascent down. Outlines stay sharp at any
        /// size, where a text layer's bitmap can't grow past what Core Animation can make.
        private static func outlines(of string: String, in font: CTFont) -> CGPath {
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
                    var place = CGAffineTransform(translationX: position.x, y: baseline - position.y).scaledBy(
                        x: 1, y: -1)
                    if let outline = CTFontCreatePathForGlyph(runFont, glyph, &place) { path.addPath(outline) }
                }
            }
            return path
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
