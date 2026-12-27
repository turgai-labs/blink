#if canImport(Metal)
    public import BlinkGlassMap
    public import BlinkLayout
    public import CoreGraphics
    internal import Foundation
    public import Metal
    internal import MetalPerformanceShaders

    /// Glass drawn on the GPU, as Liquid Glass is: from a picture of what's behind it and its shape. Its shape is made
    /// into textures once, from its drawing on black and on white, and kept while it holds still in itself: its map, the
    /// same every output draws with, how much of each pixel it covers, its outline and its shadow. Each frame then only
    /// softens what's behind and draws the glass from it: bent near its edges as at the rim of a lens, its colours lifted
    /// and tinted as Apple's are, lit along its edges.
    public final class Glazing {
        /// What can go wrong making glass: the GPU giving no texture or shader, or the picture no image.
        public enum Failure: Error {
            case noTexture, noShader, image
        }

        private let device: any MTLDevice
        private let commands: any MTLCommandQueue
        private let cover: any MTLComputePipelineState
        private let glass: any MTLComputePipelineState

        /// Glass drawn at any size: as big as the area each glass is drawn in, which its pictures are.
        public init(device: any MTLDevice, commands: any MTLCommandQueue) throws {
            (self.device, self.commands) = (device, commands)
            let library = try device.makeLibrary(source: Self.source, options: nil)
            func pipeline(_ name: String) throws -> any MTLComputePipelineState {
                guard let function = library.makeFunction(name: name) else { throw Failure.noShader }
                return try device.makeComputePipelineState(function: function)
            }
            (cover, glass) = (try pipeline("cover"), try pipeline("glass"))
        }

        /// A texture this big, to read and write on the GPU and the CPU.
        func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int) throws -> any MTLTexture {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: format, width: width, height: height, mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite]
            descriptor.storageMode = .shared
            guard let texture = device.makeTexture(descriptor: descriptor) else { throw Failure.noTexture }
            return texture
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
            return copy
        }

        /// A blank surface like another, of a size of its own: what a drawing bigger than the frame is gathered on.
        public func surface(like drawn: any MTLTexture, width: Int, height: Int) throws -> any MTLTexture {
            try texture(drawn.pixelFormat, width, height)
        }

        /// Copies a part of what's drawn onto a surface, at a place on it.
        public func copy(
            _ drawn: any MTLTexture, _ part: (x: Int, y: Int, width: Int, height: Int), onto whole: any MTLTexture,
            at place: (x: Int, y: Int)
        ) {
            let buffer = commands.makeCommandBuffer()!
            let blit = buffer.makeBlitCommandEncoder()!
            blit.copy(
                from: drawn, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: part.x, y: part.y, z: 0),
                sourceSize: MTLSize(width: part.width, height: part.height, depth: 1), to: whole, destinationSlice: 0,
                destinationLevel: 0, destinationOrigin: MTLOrigin(x: place.x, y: place.y, z: 0))
            blit.endEncoding()
            buffer.commit()
        }

        /// A glass's shape as textures: its map, red and green how far in to read, blue its light, opacity how much of
        /// each pixel it covers; how dark its outline is; its shadow; and the radius in points of the biggest circle
        /// inside it, which its softening goes by.
        public final class Shape {
            let map: any MTLTexture
            let outline: any MTLTexture
            let shadow: any MTLTexture
            let inner: Double

            init(map: any MTLTexture, outline: any MTLTexture, shadow: any MTLTexture, inner: Double) {
                (self.map, self.outline, self.shadow, self.inner) = (map, outline, shadow, inner)
            }
        }

        /// A glass's shape, from its drawing on black and on white, where it's as opaque as the two are alike: Core
        /// Animation's offscreen frames are opaque, so its own alpha can't say. None when it covers nothing.
        public func shape(
            _ look: Picture.Glass, onBlack: any MTLTexture, onWhite: any MTLTexture, scale: Double
        ) throws -> Shape? {
            let (width, height) = (onBlack.width, onBlack.height)
            let points = look.scale * scale
            let covered = try texture(.r32Float, width, height)
            let shadow = try texture(.r16Float, width, height)
            let buffer = commands.makeCommandBuffer()!
            let encoder = buffer.makeComputeCommandEncoder()!
            encoder.setComputePipelineState(cover)
            encoder.setTexture(onBlack, index: 0)
            encoder.setTexture(onWhite, index: 1)
            encoder.setTexture(covered, index: 2)
            encoder.dispatchThreadgroups(
                MTLSize(width: (width + 15) / 16, height: (height + 15) / 16, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            encoder.endEncoding()
            // Its shadow: how much of it is over each pixel, softened.
            let optics = GlassOptics(look.variant)
            let spread = MPSImageGaussianBlur(device: device, sigma: Float(max(0.01, optics.shadow.softness * points)))
            spread.edgeMode = .zero
            spread.encode(commandBuffer: buffer, sourceTexture: covered, destinationTexture: shadow)
            buffer.commit()
            buffer.waitUntilCompleted()
            var coverage = [Float](repeating: 0, count: width * height)
            covered.getBytes(
                &coverage, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            // Its map, in its own points, which its scale makes bigger or smaller than the frame's.
            guard
                let map = GlassMap(
                    Coverage(
                        origin: .zero, columns: width, rows: height, pixels: points, covered: coverage.map { $0 >= 0.5 }
                    ),
                    optics: optics)
            else { return nil }
            var mapped = [UInt8](repeating: 0, count: width * height * 4)
            for index in 0..<(width * height) {
                (mapped[index * 4], mapped[index * 4 + 1], mapped[index * 4 + 2]) = (
                    map.bending[index * 3], map.bending[index * 3 + 1], map.bending[index * 3 + 2]
                )
                mapped[index * 4 + 3] = UInt8(max(0, min(255, (coverage[index] * 255).rounded())))
            }
            let (mapTexture, outline) = (try texture(.rgba8Unorm, width, height), try texture(.r8Unorm, width, height))
            mapTexture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: mapped, bytesPerRow: width * 4)
            outline.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: map.outline, bytesPerRow: width
            )
            return Shape(map: mapTexture, outline: outline, shadow: shadow, inner: map.inner)
        }

        /// The glass's picture, clear outside its shape and its shadow: from what's behind it, of the area it's drawn
        /// in, and its shape, made where the glass was `offset` pixels from where it is now.
        public func glass(
            _ look: Picture.Glass, behind backdrop: any MTLTexture, shape: Shape, offset: (x: Double, y: Double),
            scale: Double, colorSpace: CGColorSpace
        ) throws -> CGImage {
            let points = look.scale * scale
            let optics = GlassOptics(look.variant)
            // The tint in the frame's own space, its table as the shader reads it; none, untinted.
            let space: GlassOptics.Space = colorSpace.name == CGColorSpace.displayP3 ? .displayP3 : .sRGB
            let tinting = look.tint.map { GlassOptics.Tinting($0, in: space) }
            var settings = Settings(
                look, optics: optics, pixelsPerPoint: points, offset: offset, tinting: tinting, space: space,
                inner: shape.inner)
            var table =
                tinting?.table.map { SIMD4(Float($0.red), Float($0.green), Float($0.blue), 0) }
                ?? [SIMD4<Float>](repeating: .zero, count: GlassOptics.Tinting.steps)
            let (width, height) = (backdrop.width, backdrop.height)
            let (core, picture) = (try texture(.rgba16Float, width, height), try texture(.rgba16Float, width, height))
            let buffer = commands.makeCommandBuffer()!
            // What's behind, softened as much as glass this big is: by its core, and wide by its halo, which lightens
            // the core's as much as its share.
            func soften(into soft: any MTLTexture, by sigma: Double) {
                let blur = MPSImageGaussianBlur(device: device, sigma: Float(max(0.01, sigma * points)))
                blur.edgeMode = .clamp
                blur.encode(commandBuffer: buffer, sourceTexture: backdrop, destinationTexture: soft)
            }
            soften(into: core, by: optics.softness(inner: shape.inner))
            let halo = optics.halo(inner: shape.inner)
            var spread = core
            if halo.share > 0 {
                spread = try texture(.rgba16Float, width, height)
                soften(into: spread, by: halo.softness)
            }
            let encoder = buffer.makeComputeCommandEncoder()!
            encoder.setComputePipelineState(glass)
            for (index, texture) in [core, shape.map, shape.outline, shape.shadow, picture, spread].enumerated() {
                encoder.setTexture(texture, index: index)
            }
            encoder.setBytes(&settings, length: MemoryLayout<Settings>.stride, index: 0)
            encoder.setBytes(&table, length: MemoryLayout<SIMD4<Float>>.stride * table.count, index: 1)
            encoder.dispatchThreadgroups(
                MTLSize(width: (width + 15) / 16, height: (height + 15) / 16, depth: 1),
                threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1))
            encoder.endEncoding()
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

        /// A kind of glass, in the frame's pixels, as the shader reads it.
        struct Settings {
            /// How far, in pixels, the glass has moved since its shape was made.
            var offset: SIMD2<Float>
            /// How far, in pixels, the map's red and green reach from one end to the other.
            var bend: Float
            /// Its colour, as `GlassOptics` has it: a lightness lifted on a line, its saturation; and whether the frame
            /// is in sRGB (1), so the colour is worked out in P3 and back, or already in P3 (0).
            var lift: SIMD2<Float>
            var saturation: Float
            var convert: Float
            /// How much of it is tinted, and whether its tint reads the lightness behind (1) or each channel (0).
            var tintAmount: Float
            var tintReadsLightness: Float
            /// Its shadow: how dark, how far down in pixels.
            var shadowDarkness: Float
            var shadowDrop: Float
            /// How much its halo lightens what's behind, of the difference where it's lighter.
            var haloShare: Float

            init(
                _ look: Picture.Glass, optics: GlassOptics, pixelsPerPoint points: Double,
                offset: (x: Double, y: Double), tinting: GlassOptics.Tinting?, space: GlassOptics.Space, inner: Double
            ) {
                self.offset = SIMD2(Float(offset.x), Float(offset.y))
                bend = Float(2 * GlassMap.reach * points)
                let line = optics.lift(inner: inner)
                (lift, saturation) = (SIMD2(Float(line.base), Float(line.slope)), Float(optics.saturation))
                convert = space == .sRGB ? 1 : 0
                tintAmount = Float(tinting?.amount ?? 0)
                tintReadsLightness = tinting?.reads == .channels ? 0 : 1
                (shadowDarkness, shadowDrop) = (Float(optics.shadow.darkness), Float(optics.shadow.drop * points))
                haloShare = Float(optics.halo(inner: inner).share)
            }
        }

        private static let last = GlassOptics.Tinting.steps - 1
        /// A row of weights as Metal writes three numbers.
        private static func row(_ weights: ColorSpace.Weights) -> String {
            "float3(\(Float(weights[0])), \(Float(weights[1])), \(Float(weights[2])))"
        }
        private static let source = """
            #include <metal_stdlib>
            using namespace metal;

            struct Settings {
                float2 offset;
                float bend;
                float2 lift;
                float saturation, convert;
                float tintAmount, tintReadsLightness;
                float shadowDarkness, shadowDrop;
                float haloShare;
            };

            // sRGB's and P3's stored values to linear and back: one curve for both.
            float3 decode(float3 c) {
                float3 a = abs(c);
                return sign(c) * select(pow((a + 0.055) / 1.055, 2.4), a / 12.92, a <= 0.04045);
            }
            float3 encode(float3 c) {
                float3 a = abs(c);
                return sign(c) * select(1.055 * pow(a, 1.0 / 2.4) - 0.055, a * 12.92, a <= 0.0031308);
            }
            float3 toP3(float3 c) {
                return float3(dot(\(row(ColorSpace.sRGBToP3[0])), c), dot(\(row(ColorSpace.sRGBToP3[1])), c),
                    dot(\(row(ColorSpace.sRGBToP3[2])), c));
            }
            float3 fromP3(float3 c) {
                return float3(dot(\(row(ColorSpace.p3ToSRGB[0])), c), dot(\(row(ColorSpace.p3ToSRGB[1])), c),
                    dot(\(row(ColorSpace.p3ToSRGB[2])), c));
            }

            // What's behind as the glass shows it, worked out in P3's stored values as Apple's glass works it: lifted
            // to a lightness on a line in its own, each channel's distance from it kept times a saturation. Read from
            // the frame's space, written back to it.
            float3 glassColour(float3 behind, constant Settings &look) {
                float3 p3 = look.convert > 0.5 ? encode(toP3(decode(behind))) : behind;
                float lightness = dot(p3, \(row(ColorSpace.p3Lightness)));
                float3 shown = clamp(look.lift.x + look.lift.y * lightness + look.saturation * (p3 - lightness), 0.0, 1.0);
                return look.convert > 0.5 ? clamp(encode(fromP3(decode(shown))), 0.0, 1.0) : shown;
            }

            // How much of each pixel the shape covers: drawn on black and on white, the two differ by what it doesn't.
            kernel void cover(texture2d<float, access::read> onBlack [[texture(0)]],
                              texture2d<float, access::read> onWhite [[texture(1)]],
                              texture2d<float, access::write> covered [[texture(2)]],
                              uint2 at [[thread_position_in_grid]]) {
                if (at.x >= covered.get_width() || at.y >= covered.get_height()) return;
                float3 apart = onWhite.read(at).rgb - onBlack.read(at).rgb;
                covered.write(float4(clamp(1.0 - (apart.r + apart.g + apart.b) / 3.0, 0.0, 1.0)), at);
            }

            // The glass, from what's behind it softened and its shape's map, read where the glass was when its shape
            // was made: what's behind read from further in near its edges, its colour as Apple's glass makes it, tinted,
            // its light added. Outside it, its shadow and the dark line along its edge.
            kernel void glass(texture2d<float, access::sample> soft [[texture(0)]],
                              texture2d<float, access::sample> map [[texture(1)]],
                              texture2d<float, access::sample> outline [[texture(2)]],
                              texture2d<float, access::sample> shadow [[texture(3)]],
                              texture2d<float, access::write> picture [[texture(4)]],
                              texture2d<float, access::sample> halo [[texture(5)]],
                              constant Settings &look [[buffer(0)]],
                              constant float4 *tint [[buffer(1)]],
                              uint2 at [[thread_position_in_grid]]) {
                if (at.x >= picture.get_width() || at.y >= picture.get_height()) return;
                constexpr sampler kept(filter::linear, address::clamp_to_zero, coord::pixel);
                constexpr sampler edge(filter::linear, address::clamp_to_edge, coord::pixel);
                float2 here = float2(at) + 0.5;
                float2 there = here - look.offset;
                float4 shape = map.sample(kept, there);
                float covered = shape.a;
                float under = shadow.sample(kept, there - float2(0, look.shadowDrop)).r * look.shadowDarkness
                    * (1.0 - covered);
                if (covered <= 0.0) {
                    float line = outline.sample(kept, there).r;
                    picture.write(float4(0, 0, 0, 1.0 - (1.0 - under) * (1.0 - line)), at);
                    return;
                }
                float2 from = here + (shape.rg - 0.5) * look.bend;
                float3 core = soft.sample(edge, from).rgb;
                float3 behind = core + look.haloShare * max(halo.sample(edge, from).rgb - core, 0.0);
                float luma = dot(behind, float3(0.2126, 0.7152, 0.0722));
                float3 colour = glassColour(behind, look);
                // Tinted: the tint's table at the lightness behind, or at each channel behind, mixed in as much as
                // it's opaque.
                if (look.tintAmount > 0.0) {
                    float3 read = clamp(mix(behind, float3(luma), look.tintReadsLightness), 0.0, 1.0) * \(last).0;
                    float3 tinted;
                    for (int c = 0; c < 3; c++) {
                        int step = min(int(read[c]), \(last - 1));
                        tinted[c] = mix(tint[step][c], tint[step + 1][c], read[c] - float(step));
                    }
                    colour = mix(colour, tinted, look.tintAmount);
                }
                colour = clamp(colour + shape.b * 0.5, 0.0, 1.0);
                picture.write(float4(colour * covered, covered + under), at);
            }
            """
    }
#endif
