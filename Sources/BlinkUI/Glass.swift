#if canImport(SwiftUI)
    internal import BlinkGlassMap
    internal import BlinkLayout
    internal import SwiftUI

    /// SwiftUI as what a stage draws on: whatever it hands a view to draw on, which the view sets before each picture.
    /// Of a picture's items only glass keeps anything, its map. On the main actor, as SwiftUI is.
    struct ContextOutput: ~Copyable, Output {
        typealias Kept = GlassMade
        typealias Failure = Never

        /// Where items are drawn now: what SwiftUI handed the view, or the layer of what holds them.
        var context: GraphicsContext?
        private let decoded: Decoded
        /// Whether what's made from what's behind it is drawn: not in a glass's own shape, which is drawn alone.
        private let drawsGlass: Bool
        /// The picture being drawn.
        private var picture: BlinkLayout.Picture?

        init(decoded: Decoded, drawsGlass: Bool = true) { (self.decoded, self.drawsGlass) = (decoded, drawsGlass) }

        mutating func start(_ picture: BlinkLayout.Picture) { self.picture = picture }
        mutating func finish() {}

        /// SwiftUI hands the view something new to draw on each time.
        var stillShowsLast: Bool { false }

        mutating func draw(
            _ box: BlinkLayout.Picture.Rectangle, _ difference: BlinkLayout.Picture.Difference,
            with kept: inout GlassMade?
        ) {
            guard let context else { return }
            BlinkLayout.Picture.draw(box, picture: decoded.picture(of: .rectangle(box)), in: context)
        }

        mutating func draw(
            _ text: BlinkLayout.Picture.Text, _ difference: BlinkLayout.Picture.Difference, with kept: inout GlassMade?
        ) {
            guard let context else { return }
            BlinkLayout.Picture.draw(text, in: context)
        }

        mutating func draw(
            _ path: BlinkLayout.Picture.PaintedPath, _ difference: BlinkLayout.Picture.Difference,
            with kept: inout GlassMade?
        ) {
            guard let context else { return }
            BlinkLayout.Picture.draw(path, picture: decoded.picture(of: .path(path)), in: context)
        }

        mutating func draw(
            _ masked: BlinkLayout.Picture.Masked, _ difference: BlinkLayout.Picture.Difference,
            with kept: inout GlassMade?, on stage: inout Stage<ContextOutput>.Held
        ) {
            guard var through = context else { return }
            through.clipToLayer { mask in inside(mask) { stage.draw(masked.mask, on: &$0) } }
            inside(through) { stage.draw(masked.items, on: &$0) }
        }

        mutating func draw(
            _ filtered: BlinkLayout.Picture.Filtered, _ difference: BlinkLayout.Picture.Difference,
            with kept: inout GlassMade?,
            on stage: inout Stage<ContextOutput>.Held
        ) {
            guard var filtering = context else { return }
            // Its items as one picture, which SwiftUI blurs or shadows: the filter goes on the context the layer is
            // drawn into, as on the layer's own it would work on each item alone.
            switch filtered.filter {
            case .glass(let look): return draw(glass: filtered, look, difference, with: &kept, on: &stage)
            // One picture, as opaque as the whole is: what it holds is drawn as opaque as it is by itself.
            case .whole:
                filtering.opacity = filtered.opacity.value
                filtering.drawLayer { layer in inside(layer) { stage.draw(filtered.shape, on: &$0) } }
                return
            case .blur(let radius): filtering.addFilter(.blur(radius: radius.points))
            case .shadow(let color, let radius, let offset):
                filtering.addFilter(
                    .shadow(
                        color: BlinkLayout.Picture.swiftUI(color), radius: radius.points, x: offset.x, y: offset.y))
            }
            filtering.drawLayer { layer in inside(layer) { stage.draw(filtered.items, on: &$0) } }
        }

        /// Draws on a layer what a body draws, then goes on where it was.
        private mutating func inside(_ layer: GraphicsContext, _ body: (inout ContextOutput) -> Void) {
            let outer = context
            context = layer
            body(&self)
            context = outer
        }

        /// Glass drawn with SwiftUI: what's drawn before it, drawn again in its area, softened by SwiftUI's blur and
        /// bent, coloured and lit by Blink's glass shader with its map, then clipped to the glass's own drawing; its
        /// shadow under it, its outline around it. Its map is made from its own drawing and kept while that holds still
        /// in itself: a glass that only moves keeps its map.
        private mutating func draw(
            glass filtered: BlinkLayout.Picture.Filtered, _ look: BlinkLayout.Picture.Glass,
            _ difference: BlinkLayout.Picture.Difference, with kept: inout GlassMade?,
            on stage: inout Stage<ContextOutput>.Held
        ) {
            guard drawsGlass, let context, let picture, let area = BlinkLayout.Picture.area(of: filtered, look) else {
                return
            }
            let rect = CGRect(
                x: area.origin.x, y: area.origin.y, width: area.size.width.points, height: area.size.height.points)
            // Its map is what it was while the glass is the same thing by itself, as big and turned the same way,
            // wherever it is. The stage says the first; the rest is where it is.
            let isSameShape: Bool =
                switch difference {
                case .same: true
                case .moved(.filtered(let was)):
                    was.placement.scale == filtered.placement.scale
                        && was.placement.rotation == filtered.placement.rotation
                case .new, .changed, .moved: false
                }
            if isSameShape, let known = kept {
                kept = known.moved(to: rect)
            } else {
                kept = Self.map(of: picture.only(filtered.shape), look, in: rect, decoded: decoded)
            }
            guard let made = kept else { return }
            let background = picture.background
            let optics = GlassOptics(look.variant)
            let scale = look.scale
            // Filters go on the context a layer is drawn into, so they work on the layer as one picture: on a layer's
            // own context they'd work on each thing drawn into it alone.
            if optics.shadow.darkness > 0 {
                var shadowed = context
                shadowed.addFilter(
                    .shadow(
                        color: .black.opacity(optics.shadow.darkness), radius: optics.shadow.softness * scale, x: 0,
                        y: optics.shadow.drop * scale, options: .shadowOnly))
                shadowed.drawLayer { layer in inside(layer) { stage.draw(filtered.items, on: &$0) } }
            }
            // Its tint as a table of sRGB colours, the shader's space; untinted, a table of black that isn't read.
            let tinting = look.tint.map { GlassOptics.Tinting($0, in: .sRGB) }
            let table =
                (tinting?.table
                ?? [ColorSpace.Components](
                    repeating: ColorSpace.Components(red: 0, green: 0, blue: 0), count: GlassOptics.Tinting.steps))
                .flatMap { [Float($0.red), Float($0.green), Float($0.blue)] }
            let lift = optics.lift(inner: made.inner)
            let shader = ShaderLibrary.bundle(.module).blinkGlass(
                .image(made.bending), .float4(made.rect.minX, made.rect.minY, made.rect.width, made.rect.height),
                .float(2 * GlassMap.reach * scale),
                .float4(lift.base, lift.slope, optics.saturation, 0),
                .floatArray(
                    [
                        ColorSpace.sRGBToP3[0], ColorSpace.sRGBToP3[1], ColorSpace.sRGBToP3[2],
                        ColorSpace.p3ToSRGB[0], ColorSpace.p3ToSRGB[1], ColorSpace.p3ToSRGB[2],
                        ColorSpace.p3Lightness,
                    ].flatMap { [Float($0[0]), Float($0[1]), Float($0[2])] }),
                .floatArray(table), .float2(tinting?.amount ?? 0, tinting?.reads == .channels ? 0 : 1))
            // Clipped to the glass's own drawing: what's behind, softened, then bent, coloured and lit.
            var glass = context
            glass.clipToLayer { mask in inside(mask) { stage.draw(filtered.items, on: &$0) } }
            glass.addFilter(
                .layerShader(
                    shader, maxSampleOffset: CGSize(width: GlassMap.reach * scale, height: GlassMap.reach * scale)))
            // What's behind, softened by the glass's core, then lightened towards its halo, softened wide, as much as
            // its share of the difference where the halo's lighter.
            let halo = optics.halo(inner: made.inner)
            glass.drawLayer { behind in
                behind.clip(to: SwiftUI.Path(made.rect))
                for (softness, share, blend) in [
                    (optics.softness(inner: made.inner), 1.0, GraphicsContext.BlendMode.normal),
                    (halo.softness, halo.share, .lighten),
                ] where share > 0 {
                    var soft = behind
                    (soft.opacity, soft.blendMode) = (share, blend)
                    soft.addFilter(.blur(radius: softness * scale))
                    soft.drawLayer { copy in
                        copy.fill(SwiftUI.Path(made.rect), with: .color(BlinkLayout.Picture.swiftUI(background)))
                        // What the picture has before it, drawn again: SwiftUI can't be asked what it's drawn.
                        inside(copy) { stage.draw(behind: filtered.identity, on: &$0) }
                    }
                }
            }
            context.draw(made.outline, in: made.rect)
        }

        /// Pixels a point a glass's map is made at.
        private static var pixels: Double { 2 }

        /// A glass's map, from its own drawing's opacity in its area.
        private static func map(
            of shape: BlinkLayout.Picture, _ look: BlinkLayout.Picture.Glass, in rect: CGRect,
            decoded: Decoded
        ) -> GlassMade? {
            let renderer = ImageRenderer(
                content: Canvas { context, _ in
                    var context = context
                    context.translateBy(x: -rect.minX, y: -rect.minY)
                    // On a stage of its own, where glass isn't drawn.
                    var stage = Stage(ContextOutput(decoded: decoded, drawsGlass: false))
                    withEffect(Showing(), by: &stage) { showing in
                        showing.output { $0.context = context }
                        showing.show(shape)
                    }
                }
                .frame(width: rect.width, height: rect.height))
            renderer.scale = pixels
            guard let drawn = renderer.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            let (columns, rows) = (drawn.width, drawn.height)
            var opacity = [UInt8](repeating: 0, count: columns * rows * 4)
            guard
                let reading = CGContext(
                    data: &opacity, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            reading.draw(drawn, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            // Its maths in the glass's own points, which its scale makes bigger or smaller than the scene's.
            let coverage = Coverage(
                origin: Point(x: rect.minX, y: rect.minY), columns: columns, rows: rows,
                pixels: pixels * look.scale, covered: (0..<(columns * rows)).map { opacity[$0 * 4 + 3] >= 128 })
            guard let map = GlassMap(coverage, optics: GlassOptics(look.variant)) else { return nil }
            var bending = [UInt8](repeating: 255, count: columns * rows * 4)
            var outline = [UInt8](repeating: 0, count: columns * rows * 4)
            for index in 0..<(columns * rows) {
                (bending[index * 4], bending[index * 4 + 1], bending[index * 4 + 2]) = (
                    map.bending[index * 3], map.bending[index * 3 + 1], map.bending[index * 3 + 2]
                )
                outline[index * 4 + 3] = map.outline[index]
            }
            func image(_ bytes: [UInt8], _ alpha: CGImageAlphaInfo) -> SwiftUI.Image? {
                guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                    let image = CGImage(
                        width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: columns * 4,
                        space: space, bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue), provider: provider,
                        decode: nil,
                        shouldInterpolate: true, intent: .defaultIntent)
                else { return nil }
                return SwiftUI.Image(decorative: image, scale: pixels)
            }
            guard let bent = image(bending, .noneSkipLast), let lined = image(outline, .premultipliedLast) else {
                return nil
            }
            return GlassMade(bending: bent, outline: lined, rect: rect, inner: map.inner)
        }
    }

    /// A glass's map, as images SwiftUI draws with, where it lies in the scene, and how big the glass is.
    struct GlassMade {
        let bending: SwiftUI.Image
        let outline: SwiftUI.Image
        let rect: CGRect
        let inner: Double

        func moved(to rect: CGRect) -> GlassMade {
            GlassMade(bending: bending, outline: outline, rect: rect, inner: inner)
        }
    }
#endif
