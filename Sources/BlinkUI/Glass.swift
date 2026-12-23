#if canImport(SwiftUI)
    internal import BlinkGlassMap
    public import BlinkLayout
    public import SwiftUI

    extension BlinkLayout.Picture {
        /// What a picture's glass needs to be drawn: every item, as each glass sees what's drawn before it, the
        /// picture's background, which is behind everything, and each glass's map.
        struct Glazed {
            let all: [Item]
            let background: Blink.Color
            let maps: [Identity: GlassMaps.Made]

            static var none: Glazed { Glazed(all: [], background: .black, maps: [:]) }
        }

        /// Glass drawn with SwiftUI: what's drawn before it, drawn again in its area, softened by SwiftUI's blur and
        /// bent, coloured and lit by Blink's glass shader with its map, then clipped to the glass's own drawing; its
        /// shadow under it, its outline around it.
        static func draw(
            glass filtered: Filtered, _ look: BlinkLayout.Picture.Glass, in context: GraphicsContext,
            frames: (BlinkLayout.Picture.Video) -> CGImage?, glass glazed: Glazed
        ) {
            guard let made = glazed.maps[filtered.identity] else { return }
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
                shadowed.drawLayer { layer in draw(filtered.items, in: layer, frames: frames, glass: glazed) }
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
            glass.clipToLayer { mask in draw(filtered.items, in: mask, frames: frames, glass: glazed) }
            glass.addFilter(
                .layerShader(
                    shader, maxSampleOffset: CGSize(width: GlassMap.reach * scale, height: GlassMap.reach * scale)))
            // What's behind, softened by the glass's core, then lightened towards its halo, softened wide, as much as
            // its share of the difference where the halo's lighter.
            let halo = optics.halo(inner: made.inner)
            let under = under(made.rect, BlinkLayout.Picture.items(glazed.all, before: filtered.identity))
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
                        copy.fill(SwiftUI.Path(made.rect), with: .color(swiftUI(glazed.background)))
                        draw(under, in: copy, frames: frames, glass: glazed)
                    }
                }
            }
            context.draw(made.outline, in: made.rect)
        }
    }

    extension BlinkLayout.Picture {
        /// The items that reach into a rectangle, the rest left out: what a glass needs drawn behind it. Earlier glass
        /// that doesn't reach it isn't drawn again, nor what's behind that.
        static func under(_ rect: CGRect, _ items: [Item]) -> [Item] {
            items.filter { item in
                let reach: Rect? =
                    if case .filtered(let filtered) = item, case .glass(let look) = filtered.filter {
                        area(of: filtered, look)
                    } else {
                        bounds(of: [item])
                    }
                guard let reach else { return false }
                return CGRect(
                    x: reach.origin.x, y: reach.origin.y, width: reach.size.width.points,
                    height: reach.size.height.points
                ).intersects(rect)
            }
        }
    }

    /// The maps a view's glass is drawn with, each made from its glass's own drawing and kept while that holds still in
    /// itself: a glass that only moves keeps its map. Each view has its own, as two can show glass known the same, and
    /// they go when it does. On the main actor, as SwiftUI is.
    final class GlassMaps {
        /// A glass's map, as images SwiftUI draws with, where it lies in the scene, and how big the glass is.
        struct Made {
            let key: GlassMap.Key
            let bending: SwiftUI.Image
            let outline: SwiftUI.Image
            let rect: CGRect
            let inner: Double

            func moved(to rect: CGRect) -> Made {
                Made(key: key, bending: bending, outline: outline, rect: rect, inner: inner)
            }
        }

        private var made: [Identity: Made] = [:]
        /// Pixels a point its maps are made at.
        private static let pixels = 2.0

        /// Every glass's map in a picture: kept, moved with it, or made again where its drawing changed. What isn't in
        /// the picture isn't kept.
        func maps(
            for picture: BlinkLayout.Picture, frames: @escaping (BlinkLayout.Picture.Video) -> CGImage?
        ) -> [Identity: Made] {
            var maps: [Identity: Made] = [:]
            picture.visit { item in
                guard case .filtered(let filtered) = item, case .glass(let look) = filtered.filter,
                    let area = BlinkLayout.Picture.area(of: filtered, look)
                else { return }
                let rect = CGRect(
                    x: area.origin.x, y: area.origin.y, width: area.size.width.points, height: area.size.height.points)
                let key = GlassMap.Key(filtered, look, in: area)
                if let kept = made[filtered.identity], kept.key == key {
                    maps[filtered.identity] = kept.moved(to: rect)
                } else if let new = Self.make(filtered, look, in: rect, key: key, frames: frames) {
                    maps[filtered.identity] = new
                }
            }
            made = maps
            return maps
        }

        /// A glass's map, from its own drawing's opacity in its area.
        private static func make(
            _ filtered: BlinkLayout.Picture.Filtered, _ look: BlinkLayout.Picture.Glass, in rect: CGRect,
            key: GlassMap.Key, frames: @escaping (BlinkLayout.Picture.Video) -> CGImage?
        ) -> Made? {
            let renderer = ImageRenderer(
                content: Canvas { context, _ in
                    var context = context
                    context.translateBy(x: -rect.minX, y: -rect.minY)
                    BlinkLayout.Picture.draw(filtered.items, in: context, frames: frames, glass: .none)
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
            return Made(key: key, bending: bent, outline: lined, rect: rect, inner: map.inner)
        }
    }
#endif
