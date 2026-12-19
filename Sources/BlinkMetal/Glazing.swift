#if canImport(Metal)
    public import BlinkLayout
    public import CoreGraphics
    internal import Foundation
    public import Metal
    internal import MetalPerformanceShaders

    /// Glass drawn on the GPU, as Liquid Glass is: from a picture of what's behind it and a picture of its shape. Its
    /// shape's distance from its edge, and the way its edge faces, are found from the shape's pixels by jump flooding,
    /// so any shape bends at its edges: letters, outlines, boxes. What's behind is softened, bent towards the middle
    /// near the edges as at the rim of a lens, its colours lifted, tinted, and lit along the edges, and the rim shows a
    /// little of what's just outside it, as glass reflects. The same steps as Kyant's Liquid Glass for Android.
    public final class Glazing {
        /// What can go wrong making glass: the GPU giving no texture or shader, or the picture no image.
        public enum Failure: Error {
            case noTexture, noShader, image
        }

        private let device: any MTLDevice
        private let commands: any MTLCommandQueue
        private let seed: any MTLComputePipelineState
        private let jump: any MTLComputePipelineState
        private let glass: any MTLComputePipelineState
        private let cover: any MTLComputePipelineState
        private let measure: any MTLComputePipelineState

        /// Glass drawn at any size: as big as the area each glass is drawn in, which its pictures are.
        public init(device: any MTLDevice, commands: any MTLCommandQueue) throws {
            (self.device, self.commands) = (device, commands)
            let library = try device.makeLibrary(source: Self.source, options: nil)
            func pipeline(_ name: String) throws -> any MTLComputePipelineState {
                guard let function = library.makeFunction(name: name) else { throw Failure.noShader }
                return try device.makeComputePipelineState(function: function)
            }
            (seed, jump, glass, cover, measure) = (
                try pipeline("seed"), try pipeline("jump"), try pipeline("glass"), try pipeline("cover"),
                try pipeline("measure")
            )
        }

        /// A texture this big, to read and write on the GPU.
        func texture(_ format: MTLPixelFormat = .rgba16Float, _ width: Int, _ height: Int) throws -> any MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else {
                throw Failure.noTexture
            }
            return texture
        }

        /// Two pixels to hold a texture's smallest and largest values, read back on the CPU.
        private func statistics() throws -> any MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba32Float, width: 2, height: 1, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else {
                throw Failure.noTexture
            }
            return texture
        }

        /// An image as a texture as big as it, in sRGB: what's drawn behind glass, or its shape, when it was drawn by
        /// something other than Metal.
        public func texture(of image: CGImage) throws -> any MTLTexture {
            let (width, height) = (image.width, image.height)
            let made = try texture(.bgra8Unorm, width, height)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drew = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                    let context = CGContext(
                        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: width * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                            | CGBitmapInfo.byteOrder32Little.rawValue)
                else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drew else { throw Failure.image }
            made.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * 4)
            return made
        }

        /// A copy of a part of what's drawn, in pixels from its top left, kept while the stage draws something else.
        public func copy(_ drawn: any MTLTexture, _ part: (x: Int, y: Int, width: Int, height: Int)) throws
            -> any MTLTexture
        {
            let copy = try texture(drawn.pixelFormat, part.width, part.height)
            let buffer = commands.makeCommandBuffer()!
            let blit = buffer.makeBlitCommandEncoder()!
            blit.copy(
                from: drawn, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: part.x, y: part.y, z: 0),
                sourceSize: MTLSize(width: part.width, height: part.height, depth: 1), to: copy, destinationSlice: 0,
                destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
            blit.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
            return copy
        }

        /// The glass's picture, clear outside its shape and its shadow: from what's behind it and its shape, both of the
        /// area it's drawn in, and as big as them.
        public func glass(
            _ look: Picture.Glass, behind backdrop: any MTLTexture,
            shape silhouette: (onBlack: any MTLTexture, onWhite: any MTLTexture), scale: Double,
            colorSpace: CGColorSpace
        ) throws -> CGImage {
            let points = look.scale * scale
            var settings = Settings(look, pixelsPerPoint: Float(points))
            let (width, height) = (backdrop.width, backdrop.height)
            let (soft, seeds, other, picture) = (
                try texture(.rgba16Float, width, height), try texture(.rg32Float, width, height),
                try texture(.rg32Float, width, height), try texture(.rgba16Float, width, height)
            )
            let (covered, shadow, distances, field) = (
                try texture(.rgba16Float, width, height), try texture(.rgba16Float, width, height),
                try texture(.rgba16Float, width, height), try texture(.rgba16Float, width, height)
            )
            var buffer = commands.makeCommandBuffer()!
            // Each pixel's nearest pixel outside the shape: outside, itself; inside, found in halving jumps.
            let groups = MTLSize(width: (width + 15) / 16, height: (height + 15) / 16, depth: 1)
            let threads = MTLSize(width: 16, height: 16, depth: 1)
            // Its shadow: how much of it is over each pixel, softened.
            var encoder = buffer.makeComputeCommandEncoder()!
            encoder.setComputePipelineState(cover)
            encoder.setTexture(silhouette.onBlack, index: 0)
            encoder.setTexture(silhouette.onWhite, index: 1)
            encoder.setTexture(covered, index: 2)
            encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
            encoder.endEncoding()
            let spread = MPSImageGaussianBlur(device: device, sigma: max(0.01, settings.shadowSoftness))
            spread.edgeMode = .zero
            spread.encode(commandBuffer: buffer, sourceTexture: covered, destinationTexture: shadow)
            encoder = buffer.makeComputeCommandEncoder()!
            encoder.setComputePipelineState(seed)
            encoder.setTexture(silhouette.onBlack, index: 0)
            encoder.setTexture(silhouette.onWhite, index: 1)
            encoder.setTexture(seeds, index: 2)
            encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
            var (from, to) = (seeds, other)
            var step = Int32(1 << Int(log2(Double(max(width, height)))))
            while step >= 1 {
                encoder.setComputePipelineState(jump)
                encoder.setTexture(from, index: 0)
                encoder.setTexture(to, index: 1)
                encoder.setBytes(&step, length: MemoryLayout<Int32>.size, index: 0)
                encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
                (from, to) = (to, from)
                step /= 2
            }
            // How far each pixel is from the edge, smoothed, so its slope turns as smoothly as the shape does.
            encoder.setComputePipelineState(measure)
            encoder.setTexture(from, index: 0)
            encoder.setTexture(distances, index: 1)
            encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
            encoder.endEncoding()
            // Its largest distance from its edge: the radius of the biggest circle inside it, which says how big it is.
            let extremes = try statistics()
            MPSImageStatisticsMinAndMax(device: device).encode(
                commandBuffer: buffer, sourceTexture: distances, destinationTexture: extremes)
            let smoothing = MPSImageGaussianBlur(device: device, sigma: settings.smoothing)
            smoothing.edgeMode = .clamp
            smoothing.encode(commandBuffer: buffer, sourceTexture: distances, destinationTexture: field)
            buffer.commit()
            buffer.waitUntilCompleted()
            var largest = [Float](repeating: 0, count: 8)
            extremes.getBytes(&largest, bytesPerRow: 32, from: MTLRegionMake2D(0, 0, 2, 1), mipmapLevel: 0)
            settings.inner = largest[4] / Float(points)
            settings.softness = Float(GlassOptics(look.variant).softness(inner: Double(settings.inner))) * Float(points)
            // What's behind, softened as much as glass this big is.
            buffer = commands.makeCommandBuffer()!
            let blur = MPSImageGaussianBlur(device: device, sigma: max(0.01, settings.softness))
            blur.edgeMode = .clamp
            blur.encode(commandBuffer: buffer, sourceTexture: backdrop, destinationTexture: soft)
            let encoder2 = buffer.makeComputeCommandEncoder()!
            encoder2.setComputePipelineState(glass)
            for (index, texture) in [
                backdrop, soft, silhouette.onBlack, silhouette.onWhite, field, shadow, picture, distances,
            ]
            .enumerated() {
                encoder2.setTexture(texture, index: index)
            }
            encoder2.setBytes(&settings, length: MemoryLayout<Settings>.stride, index: 0)
            encoder2.dispatchThreadgroups(groups, threadsPerThreadgroup: threads)
            encoder2.endEncoding()
            buffer.commit()
            buffer.waitUntilCompleted()
            return try Self.image(of: picture, width: width, height: height, colorSpace: colorSpace)
        }

        /// A half-float texture as an image in a colour space.
        private static func image(of texture: any MTLTexture, width: Int, height: Int, colorSpace: CGColorSpace) throws
            -> CGImage
        {
            let bytesPerRow = width * 8
            var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
            texture.getBytes(
                &bytes, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            let info = CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue
                    | CGBitmapInfo.byteOrder16Little.rawValue)
            guard let provider = CGDataProvider(data: Data(bytes) as CFData),
                let image = CGImage(
                    width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: bytesPerRow,
                    space: colorSpace, bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false,
                    intent: .defaultIntent)
            else { throw Failure.image }
            return image
        }

        /// How a kind of glass looks, in the frame's pixels: as the shader reads it.
        struct Settings {
            /// How far in from its edge the glass rounds down to it, and how far what's behind is moved where it's
            /// steepest.
            var bevel: Float
            var bend: Float
            /// How soft what's behind is: a Gaussian blur's standard deviation.
            var softness: Float
            /// Its brightness out, a line in its brightness in, and how much of a colour's distance from its
            /// brightness it keeps, a line in its brightness: as Apple's glass does it, measured.
            var brighten: SIMD2<Float>
            var colourful: SIMD2<Float>
            /// How much of the measured light along its edges it has, and how wide its edge is.
            /// 1 for regular glass, 0 for clear: which measured light it has.
            var regular: Float
            var rim: Float
            /// Its shadow: how soft, how far down, how dark.
            var shadowSoftness: Float
            var shadowDrop: Float
            var shadowDarkness: Float
            /// How much the distance from the edge is smoothed, so the surface's slope turns smoothly.
            var smoothing: Float
            /// How much of what's behind is seen softened rather than sharp.
            var frost: Float
            /// How many pixels a point is.
            var point: Float
            /// The radius in points of the biggest circle inside it: how big it is.
            var inner: Float = 0
            /// The tint, its opacity how much.
            var tint: SIMD4<Float>

            init(_ look: Picture.Glass, pixelsPerPoint points: Float) {
                let optics = GlassOptics(look.variant)
                (brighten, colourful) = (
                    SIMD2(Float(optics.brighten.base), Float(optics.brighten.slope)),
                    SIMD2(Float(optics.colourful.base), Float(optics.colourful.slope))
                )
                (softness, frost, regular) = (
                    Float(optics.softness(inner: 150)) * points, 1, look.variant == .regular ? 1 : 0
                )
                (shadowDarkness, shadowSoftness, shadowDrop) = (
                    Float(optics.shadow.darkness), Float(optics.shadow.softness) * points,
                    Float(optics.shadow.drop) * points
                )
                (bevel, bend, smoothing, point) = (20 * points, 0, 2 * points, points)
                rim = 1.3 * points
                tint =
                    look.tint.map { SIMD4(Float($0.red), Float($0.green), Float($0.blue), Float($0.alpha.value)) }
                    ?? .zero
            }
        }

        /// The measured tables and the outline as Metal functions, from `GlassOptics`, where they're written once.
        private static var tables: String {
            func table(_ name: String, _ rows: [(Double, Double)]) -> String {
                let (at, by) = (
                    rows.map { "\($0.0)" }.joined(separator: ", "), rows.map { "\($0.1)" }.joined(separator: ", ")
                )
                return """
                    float \(name)(float distance) {
                        const float at[\(rows.count)] = {\(at)};
                        const float by[\(rows.count)] = {\(by)};
                        if (distance <= at[0]) return by[0];
                        for (int i = 1; i < \(rows.count); i++) {
                            if (distance <= at[i]) return mix(by[i - 1], by[i], (distance - at[i - 1]) / (at[i] - at[i - 1]));
                        }
                        return by[\(rows.count - 1)];
                    }
                    """
            }
            let (o0, o1, o2) = (
                GlassOptics.outline(facing: 0), GlassOptics.outline(facing: 0) - GlassOptics.outline(facing: 1),
                GlassOptics.outline(facing: 0) - GlassOptics.outline(facing: -1)
            )
            return table("rimShift", GlassOptics.rimShift) + "\n"
                + table("rimLightClear", GlassOptics(.clear).rimLightTable) + "\n"
                + table("rimLightRegular", GlassOptics(.regular).rimLightTable)
                + "\nfloat outline(float y) { return \(o0) - \((o1 + o2) / 2) * y * y - \((o1 - o2) / 2) * y; }\n"
        }

        private static let source = """
            #include <metal_stdlib>
            using namespace metal;

            struct Settings {
                float bevel, bend, softness;
                float2 brighten, colourful;
                float regular, rim, shadowSoftness, shadowDrop, shadowDarkness;
                float smoothing, frost, point, inner;
                float4 tint;
            };

            \(Glazing.tables)
            // How much of a pixel the shape covers: drawn on black and on white, the two differ by what it doesn't.
            float coverage(texture2d<float, access::read> onBlack, texture2d<float, access::read> onWhite, uint2 at) {
                float3 apart = onWhite.read(at).rgb - onBlack.read(at).rgb;
                return clamp(1.0 - (apart.r + apart.g + apart.b) / 3.0, 0.0, 1.0);
            }

            // How far each pixel is from the shape's edge: inside, to its nearest outside pixel; outside, none.
            kernel void measure(texture2d<float, access::read> seeds [[texture(0)]],
                                texture2d<float, access::write> distances [[texture(1)]],
                                uint2 at [[thread_position_in_grid]]) {
                if (at.x >= distances.get_width() || at.y >= distances.get_height()) return;
                float2 nearest = seeds.read(at).xy;
                distances.write(float4(nearest.x > -1e5 ? distance(nearest, float2(at)) : 0.0), at);
            }

            // How much of each pixel the shape covers, to soften into its shadow.
            kernel void cover(texture2d<float, access::read> onBlack [[texture(0)]],
                              texture2d<float, access::read> onWhite [[texture(1)]],
                              texture2d<float, access::write> covered [[texture(2)]],
                              uint2 at [[thread_position_in_grid]]) {
                if (at.x >= covered.get_width() || at.y >= covered.get_height()) return;
                covered.write(float4(coverage(onBlack, onWhite, at)), at);
            }

            // Each pixel outside the shape is its own nearest outside pixel; inside, not yet found.
            kernel void seed(texture2d<float, access::read> onBlack [[texture(0)]],
                             texture2d<float, access::read> onWhite [[texture(1)]],
                             texture2d<float, access::write> seeds [[texture(2)]],
                             uint2 at [[thread_position_in_grid]]) {
                if (at.x >= seeds.get_width() || at.y >= seeds.get_height()) return;
                bool inside = coverage(onBlack, onWhite, at) >= 0.5;
                seeds.write(float4(inside ? float2(-1e6) : float2(at), 0, 0), at);
            }

            // Jump flooding: the nearest of the neighbours' nearest outside pixels, `step` apart.
            kernel void jump(texture2d<float, access::read> from [[texture(0)]],
                             texture2d<float, access::write> to [[texture(1)]],
                             constant int &step [[buffer(0)]],
                             uint2 at [[thread_position_in_grid]]) {
                int2 size = int2(from.get_width(), from.get_height());
                if (int(at.x) >= size.x || int(at.y) >= size.y) return;
                float2 here = float2(at);
                float2 best = from.read(at).xy;
                float bestDistance = distance(best, here);
                for (int dy = -1; dy <= 1; dy++) {
                    for (int dx = -1; dx <= 1; dx++) {
                        int2 there = int2(at) + int2(dx, dy) * step;
                        if (there.x < 0 || there.y < 0 || there.x >= size.x || there.y >= size.y) continue;
                        float2 candidate = from.read(uint2(there)).xy;
                        float d = distance(candidate, here);
                        if (candidate.x > -1e5 && d < bestDistance) { best = candidate; bestDistance = d; }
                    }
                }
                to.write(float4(best, 0, 0), at);
            }

            // The glass, a slab whose edges round down to the shape's edge. Where it slopes, what's behind is bent
            // towards the middle, as a lens's rim bends it, and it catches the light: brightest where it faces a light
            // above at the top left, and a dimmer one at the bottom right, and more at grazing edges, as glass
            // reflects. Across it what's behind is a little softened, its colours lifted, tinted. Outside it, its
            // shadow, a little below.
            kernel void glass(texture2d<float, access::sample> behind [[texture(0)]],
                              texture2d<float, access::sample> soft [[texture(1)]],
                              texture2d<float, access::read> onBlack [[texture(2)]],
                              texture2d<float, access::read> onWhite [[texture(3)]],
                              texture2d<float, access::sample> field [[texture(4)]],
                              texture2d<float, access::sample> shadow [[texture(5)]],
                              texture2d<float, access::write> picture [[texture(6)]],
                              texture2d<float, access::read> distances [[texture(7)]],
                              constant Settings &look [[buffer(0)]],
                              uint2 at [[thread_position_in_grid]]) {
                uint2 size = uint2(picture.get_width(), picture.get_height());
                if (at.x >= size.x || at.y >= size.y) return;
                constexpr sampler linear(filter::linear, address::clamp_to_edge, coord::pixel);
                float2 here = float2(at) + 0.5;
                float covered = coverage(onBlack, onWhite, at);
                float shade = shadow.sample(linear, here - float2(0, look.shadowDrop)).r * look.shadowDarkness;
                float under = shade * (1.0 - covered);
                if (covered <= 0) {
                    // A dark line half a point wide just outside its edge, as Apple's glass has: measured over white
                    // and grey, darkest at its sides, lighter at its top and bottom.
                    float2 inward = float2(0);
                    for (int dy = -1; dy <= 1; dy++) {
                        for (int dx = -1; dx <= 1; dx++) {
                            int2 near = int2(at) + int2(dx, dy);
                            if (near.x < 0 || near.y < 0 || near.x >= int(size.x) || near.y >= int(size.y)) continue;
                            inward += float2(dx, dy) * coverage(onBlack, onWhite, uint2(near));
                        }
                    }
                    float line = 0;
                    if (length(inward) > 0.01) {
                        float2 out = -normalize(inward);
                        line = outline(out.y) * min(1.0, 0.5 * look.point);
                    }
                    float dark = 1.0 - (1.0 - under) * (1.0 - line);
                    picture.write(float4(0, 0, 0, dark), at);
                    return;
                }
                // How far the edge is, smoothed, and which way: down the distance's slope.
                float toEdge = field.sample(linear, here).r;
                float2 rising = float2(
                    field.sample(linear, here + float2(1, 0)).r - field.sample(linear, here - float2(1, 0)).r,
                    field.sample(linear, here + float2(0, 1)).r - field.sample(linear, here - float2(0, 1)).r);
                float2 out = length(rising) > 1e-4 ? -normalize(rising) : float2(0);
                // The slab rounds down to its edge as a quarter circle over the bevel, flat past it.
                float t = clamp(toEdge / look.bevel, 0.0, 1.0);
                float height = sqrt(max(t * (2.0 - t), 0.0));
                // What's behind, read from further in near the edge, as Apple's glass does it: measured on a Mac.
                // Weaker for smaller glass, and never past its middle, as Apple's: measured on circles of 300 and 80
                // points and a capsule 74 points tall, whose rim reads in as far as its middle and no further.
                float strength = \(GlassOptics.strengthAtSmallest) + (1.0 - \(GlassOptics.strengthAtSmallest))
                    * clamp((look.inner - \(GlassOptics.smallest)) / (\(GlassOptics.largest - GlassOptics.smallest)), 0.0, 1.0);
                // How deep it is: from the pixel's middle to the edge, exactly, as the measured tables are; the smoothed
                // distance only says which way the edge faces.
                float depth = max(distances.read(at).r - 0.5, 0.0) / look.point;
                float shift = min(strength * rimShift(depth), max(look.inner - depth, 0.0));
                float2 seen = here - out * shift * look.point;
                float3 sharp = behind.sample(linear, seen).rgb;
                float3 frosted = soft.sample(linear, seen).rgb;
                float3 colour = mix(sharp, frosted, look.frost);
                // Its colour, as Apple's glass makes it, measured over 32 plain colours: brightness lifted along a line,
                // and how far each channel is from that brightness kept, by more the brighter it is.
                float luma = dot(colour, float3(0.2126, 0.7152, 0.0722));
                float lifted = look.brighten.x + look.brighten.y * luma;
                colour = clamp(lifted + (look.colourful.x + look.colourful.y * luma) * (colour - luma), 0.0, 1.0);
                colour = mix(colour, look.tint.rgb, look.tint.a * 0.5);
                // Light along its top and bottom edges, none at its sides: as Apple's glass adds it, measured over plain
                // colours.
                colour += (look.regular > 0.5 ? rimLightRegular(depth) : rimLightClear(depth)) * out.y * out.y;
                colour = clamp(colour, 0.0, 1.0);
                // Over its shadow where it doesn't cover the whole pixel.
                picture.write(float4(colour * covered, covered + under), at);
            }
            """
    }
#endif
