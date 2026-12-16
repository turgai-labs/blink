#if canImport(AVFoundation)
    internal import Blink
    internal import CoreImage
    internal import CoreText
    internal import CoreVideo
    internal import Foundation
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
        private var boxes: [MarkPath: BoxLayers] = [:]
        private var texts: [MarkPath: TextLayer] = [:]

        private struct BoxLayers {
            let shape: CAShapeLayer
            let glow: CAShapeLayer
        }
        private struct TextLayer {
            let layer: CATextLayer
            let shown: Picture.Text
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
            for (depth, item) in picture.items.enumerated() {
                switch item {
                case .box(let box): show(box, depth: depth)
                case .text(let text): show(text, depth: depth)
                }
            }
            let shown = Set(picture.items.map(\.path))
            for (path, layers) in boxes where !shown.contains(path) {
                layers.shape.isHidden = true
                layers.glow.isHidden = true
            }
            for (path, text) in texts where !shown.contains(path) { text.layer.isHidden = true }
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

        private func show(_ box: Picture.Box, depth: Int) {
            let layers = boxes[box.path] ?? made(for: box.path)
            let path = CGPath(
                roundedRect: CGRect(
                    x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                    width: box.size.width.points, height: box.size.height.points),
                cornerWidth: box.radius.points, cornerHeight: box.radius.points, transform: nil)
            layers.shape.isHidden = false
            layers.shape.path = path
            layers.shape.opacity = Float(box.opacity.value)
            layers.shape.zPosition = CGFloat(depth * 2 + 1)
            switch box.paint {
            case .fill(let color):
                (layers.shape.fillColor, layers.shape.strokeColor) = (Self.cgColor(color), nil)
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

        private func made(for path: MarkPath) -> BoxLayers {
            let layers = BoxLayers(shape: CAShapeLayer(), glow: CAShapeLayer())
            content.addSublayer(layers.glow)
            content.addSublayer(layers.shape)
            boxes[path] = layers
            return layers
        }

        private func show(_ text: Picture.Text, depth: Int) {
            let layer =
                texts[text.path]?.layer
                ?? {
                    let made = CATextLayer()
                    made.contentsScale = 1
                    content.addSublayer(made)
                    return made
                }()
            let previous = texts[text.path]?.shown
            if previous?.string != text.string || previous?.font != text.font || previous?.color != text.color {
                layer.string = CFAttributedStringCreate(
                    nil, text.string as CFString,
                    [
                        kCTFontAttributeName: text.font.coreText,
                        kCTForegroundColorAttributeName: Self.cgColor(text.color),
                    ] as CFDictionary)
                layer.bounds = CGRect(
                    x: 0, y: 0, width: ceil(text.font.width(of: text.string).points) + 2,
                    height: ceil(text.font.lineHeight.points))
            }
            layer.anchorPoint =
                switch text.anchor {
                case .leading: CGPoint(x: 0, y: 0.5)
                case .center: CGPoint(x: 0.5, y: 0.5)
                case .trailing: CGPoint(x: 1, y: 0.5)
                }
            layer.position = CGPoint(x: text.position.x, y: text.position.y)
            layer.opacity = Float(text.opacity.value)
            layer.zPosition = CGFloat(depth * 2 + 1)
            layer.isHidden = false
            texts[text.path] = TextLayer(layer: layer, shown: text)
        }

        private static func cgColor(_ color: Blink.Color) -> CGColor {
            CGColor(
                colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
                components: [color.red, color.green, color.blue, color.alpha.value])!
        }
    }
#endif
