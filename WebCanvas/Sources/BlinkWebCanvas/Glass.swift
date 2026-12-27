internal import BlinkGlassMap
public import BlinkLayout
public import JavaScriptKit

/// Glass on the canvas, drawn with WebGL 2. Each glass's shape is made into textures once, from what its drawing
/// covers, read back from the GPU: its map, the same every output draws with, made in Swift, how much of each pixel it
/// covers, its outline and its shadow; kept while it holds still in itself. Each frame then takes what's drawn behind it
/// from its canvas, softens it, and draws the glass from it on a WebGL canvas of its own, which is drawn over what's
/// behind. Every pass works on the glass's area alone.
final class CanvasGlass {
    // What's done with it is asked through a token for glazing: nothing else here can be called from outside.

    private let canvas: CanvasElement
    private let gl: JSObject
    private let (width, height): (Int, Int)
    private var programs: [String: Program] = [:]
    private let framebuffer: JSObject
    /// The area of the frame the glass being drawn works on: its left, top, width and height in pixels.
    private var area = (x: 0, y: 0, width: 0, height: 0)

    /// What every glass is drawn with, there while a picture has glass: what's behind it, that softened by its
    /// core and by its halo, its tint's colours, and the drawing its shape is read from.
    private var behind: Texture?
    private var soft: Texture?
    private var softAcross: Texture?
    private var halo: Texture?
    private var haloAcross: Texture?
    private var tint: Texture?
    private var drawn: Texture?
    /// Those of them the picture being drawn has used.
    private var used: Set<Scratch> = []

    private enum Scratch { case behind, soft, halo, tint, drawn }

    /// A texture on the GPU. It's deleted when it's dropped, and there's never a second one of it.
    struct Texture: ~Copyable {
        private let gl: JSObject
        fileprivate let object: JSObject
        fileprivate let size: (Int, Int)

        /// A texture of a format and size, filtered smoothly.
        fileprivate init(_ gl: JSObject, format: Double, size: (Int, Int)) throws(JSException) {
            guard let object = gl.createTexture!().object else { throw JSException(message: "no texture") }
            (self.gl, self.object, self.size) = (gl, object, size)
            _ = gl.bindTexture!(GL.texture2D, object)
            _ = gl.texStorage2D!(GL.texture2D, 1, format, Double(size.0), Double(size.1))
            for (key, value) in [
                (GL.minFilter, GL.linear), (GL.magFilter, GL.linear), (GL.wrapS, GL.clampToEdge),
                (GL.wrapT, GL.clampToEdge),
            ] {
                _ = gl.texParameteri!(GL.texture2D, key, value)
            }
        }

        deinit { _ = gl.deleteTexture!(object) }
    }

    /// What one glass keeps while it's in the picture: its shape as textures of its area, its map, its outline and
    /// its shadow, and what they were made for. Dropped, it frees them.
    struct Kept: ~Copyable {
        fileprivate var shape: Shape?
        fileprivate var map: Texture?
        fileprivate var outline: Texture?
        fileprivate var shadow: Texture?

        init() {}
    }

    /// A glass's shape: how big in pixels, whether that's all of the glass or only what of it was on the canvas, where
    /// it was within its first pixel when made, and the radius in points of the biggest circle inside it.
    fileprivate struct Shape {
        let size: (Int, Int)
        let isWhole: Bool
        let phase: (x: Double, y: Double)
        let inner: Double
    }

    /// Glass for a canvas this big; none where the page has no WebGL 2 or can't draw to half floats.
    init?(width: Int, height: Int) throws(JSException) {
        (self.width, self.height) = (width, height)
        canvas = try pageDocument.createElement("canvas")
        try canvas.setWidth(Double(width))
        try canvas.setHeight(Double(height))
        guard let options = JSObject.global.Object.function?.new() else { return nil }
        options.premultipliedAlpha = .boolean(true)
        guard let gl = canvas.jsObject.getContext!("webgl2", options).object,
            gl.getExtension!("EXT_color_buffer_float").object != nil,
            let framebuffer = gl.createFramebuffer!().object
        else { return nil }
        (self.gl, self.framebuffer) = (gl, framebuffer)
    }

    /// Ends a picture: what none of its glass was drawn with goes, all of it when it had none.
    fileprivate func finish() {
        if !used.contains(.behind) { behind = nil }
        if !used.contains(.soft) {
            soft = nil
            softAcross = nil
        }
        if !used.contains(.halo) {
            halo = nil
            haloAcross = nil
        }
        if !used.contains(.tint) { tint = nil }
        if !used.contains(.drawn) { drawn = nil }
        used = []
    }

    /// Draws glass in the shape of what's drawn on `shape`, whose corner is at `corner` of the scene, over what's drawn
    /// on `behind`, the canvas `context` draws on: its shape's textures kept while the glass is the shape it was, every
    /// pass in the glass's area alone.
    fileprivate func draw(
        _ look: Picture.Glass, sameShape isSameShape: Bool, shape: CanvasElement, at corner: (x: Int, y: Int),
        behind: CanvasContext, in glassArea: Rect, shown opacity: Opacity, with kept: inout Kept
    ) throws(JSException) {
        let optics = GlassOptics(look.variant)
        let point = look.scale
        guard let area = Picture.pixels(of: glassArea, at: 1, in: (width, height)),
            let behindCanvas = behind.jsObject.canvas.object
        else { return }
        self.area = area
        let phase = (x: glassArea.origin.x - Double(area.x), y: glassArea.origin.y - Double(area.y))
        // Its shape, kept while it holds still in itself; else made again from what its drawing covers.
        let made: Shape
        // What's kept is the glass's shape as far as it was on the canvas. All of it there, then and now, it's the
        // shape wherever the glass has moved to; cut by the canvas's edge, it's only that piece, and a glass that's
        // moved needs another.
        let all = Picture.pixels(of: glassArea, at: 1)
        let isWhole = all.x == area.x && all.y == area.y && all.width == area.width && all.height == area.height
        if isSameShape, let known = kept.shape, known.size == (area.width, area.height),
            known.isWhole && isWhole || (known.phase.x == phase.x && known.phase.y == phase.y)
        {
            made = known
        } else {
            guard let inner = try makeShape(look, optics: optics, from: shape, at: corner, into: &kept) else { return }
            made = Shape(size: (area.width, area.height), isWhole: isWhole, phase: phase, inner: inner)
            kept.shape = made
        }
        try upload(behindCanvas, into: &self.behind)
        used.formUnion([.behind, .soft])
        // What's behind, softened by the glass's core, and wide by its halo, which lightens the core's as much as its
        // share.
        try blur(
            self.behind, into: &soft, across: &softAcross, sigma: optics.softness(inner: made.inner) * point)
        let halo = optics.halo(inner: made.inner)
        if halo.share > 0 {
            used.insert(.halo)
            try blur(self.behind, into: &self.halo, across: &haloAcross, sigma: halo.softness * point)
        }
        // Its tint as a row of colours, one a step, read between them smoothly; untinted, none read.
        let tinting = look.tint.map { GlassOptics.Tinting($0, in: .sRGB) }
        if let tinting {
            used.insert(.tint)
            try upload(
                tinting.table.flatMap { c in
                    [c.red, c.green, c.blue].map { UInt8(($0 * 255).rounded()) } + [255]
                }, into: &tint, size: (GlassOptics.Tinting.steps, 1))
        }
        // The glass, on this canvas, then drawn over what's behind.
        try show("glass") { inputs in
            inputs.bind("behind", self.soft)
            if halo.share > 0 { inputs.bind("halo", self.halo) } else { inputs.bind("halo", self.soft) }
            inputs.bind("map", kept.map)
            inputs.bind("outline", kept.outline)
            inputs.bind("shadow", kept.shadow)
            inputs.bind("tintTable", self.tint)
        } uniforms: { program in
            func uniform(_ name: String) -> JSValue { program.uniform(name, self.gl) }
            _ = self.gl.uniform2f!(uniform("offset"), phase.x - made.phase.x, phase.y - made.phase.y)
            _ = self.gl.uniform2f!(uniform("local"), Double(self.area.x), Double(self.area.y))
            _ = self.gl.uniform2f!(uniform("localSize"), Double(self.area.width), Double(self.area.height))
            _ = self.gl.uniform1f!(uniform("bend"), 2 * GlassMap.reach * point)
            _ = self.gl.uniform1f!(uniform("haloShare"), halo.share)
            let lift = optics.lift(inner: made.inner)
            _ = self.gl.uniform3f!(uniform("lines"), lift.base, lift.slope, optics.saturation)
            _ = self.gl.uniform4f!(uniform("castShadow"), optics.shadow.darkness, optics.shadow.drop * point, 0, 0)
            _ = self.gl.uniform2f!(
                uniform("tinting"), tinting?.amount ?? 0, tinting?.reads == .channels ? 0 : 1)
        }
        try behind.setTransform(1, 0, 0, 1, 0, 0)
        // How faded it is, is how much of the finished glass shows.
        try behind.setGlobalAlpha(opacity.value)
        try behind.setGlobalCompositeOperation("source-over")
        // Only its area, drawn back where it was taken from.
        let (ax, ay, aw, ah) = (Double(area.x), Double(area.y), Double(area.width), Double(area.height))
        try behind.drawCanvasPart(canvas, ax, ay, aw, ah, ax, ay, aw, ah)
    }

    /// A glass's shape as textures of its area: its map, red and green how far in to read, blue its light, opacity how
    /// much of each pixel its drawing covers; its outline; its shadow. Read back once from its drawing's opacity, made
    /// into its map in Swift. The radius in points of the biggest circle inside it; none when it covers nothing.
    private func makeShape(
        _ look: Picture.Glass, optics: GlassOptics, from shape: CanvasElement, at corner: (x: Int, y: Int),
        into kept: inout Kept
    ) throws(JSException) -> Double? {
        used.insert(.drawn)
        try upload(shape.jsObject, at: corner, into: &drawn)
        _ = gl.bindFramebuffer!(GL.framebuffer, framebuffer)
        attach(drawn)
        let (columns, rows) = (area.width, area.height)
        let read = JSTypedArray<UInt8>(length: columns * rows * 4)
        // More arguments than a call by name takes here: through the function itself.
        _ = gl.readPixels.function?(
            this: gl,
            arguments: [
                .number(Double(area.x)), .number(Double(area.y)), .number(Double(columns)), .number(Double(rows)),
                .number(GL.rgba), .number(GL.unsignedByte), read.jsValue,
            ])
        let opacity = read.withUnsafeBytes { bytes in (0..<(columns * rows)).map { bytes[$0 * 4 + 3] } }
        guard
            let map = GlassMap(
                Coverage(
                    origin: .zero, columns: columns, rows: rows, pixels: look.scale,
                    covered: opacity.map { $0 >= 128 }),
                optics: optics)
        else { return nil }
        var mapped = [UInt8](repeating: 0, count: columns * rows * 4)
        var outline = [UInt8](repeating: 0, count: columns * rows * 4)
        for index in 0..<(columns * rows) {
            (mapped[index * 4], mapped[index * 4 + 1], mapped[index * 4 + 2], mapped[index * 4 + 3]) = (
                map.bending[index * 3], map.bending[index * 3 + 1], map.bending[index * 3 + 2], opacity[index]
            )
            outline[index * 4] = map.outline[index]
        }
        try upload(mapped, into: &kept.map, size: (columns, rows))
        try upload(outline, into: &kept.outline, size: (columns, rows))
        // Only needed while the shadow is made: dropped as this returns.
        var across: Texture?
        try blur(
            kept.map, into: &kept.shadow, across: &across, sigma: optics.shadow.softness * look.scale, alpha: true,
            local: true)
        return map.inner
    }

    // MARK: WebGL

    /// The glass's area of a canvas into the same place of a texture as big as this one, top row first: the rest is
    /// never read, and for a small glass is most of the canvas.
    private func upload(_ source: JSObject, at corner: (x: Int, y: Int) = (0, 0), into texture: inout Texture?)
        throws(JSException)
    {
        try sized(&texture, format: GL.rgba8, size: (width, height))
        _ = gl.bindTexture!(GL.texture2D, object(of: texture))
        let (x, y) = (Double(area.x), Double(area.y))
        _ = gl.pixelStorei!(GL.unpackSkipPixels, x - Double(corner.x))
        _ = gl.pixelStorei!(GL.unpackSkipRows, y - Double(corner.y))
        _ = gl.texSubImage2D.function?(
            this: gl,
            arguments: [
                .number(GL.texture2D), .number(0), .number(x), .number(y), .number(Double(area.width)),
                .number(Double(area.height)), .number(GL.rgba), .number(GL.unsignedByte), source.jsValue,
            ])
        _ = gl.pixelStorei!(GL.unpackSkipPixels, 0)
        _ = gl.pixelStorei!(GL.unpackSkipRows, 0)
    }

    /// Bytes, four a pixel, into a texture of a size, top row first.
    private func upload(_ bytes: [UInt8], into texture: inout Texture?, size: (Int, Int)) throws(JSException) {
        try sized(&texture, format: GL.rgba8, size: size)
        _ = gl.bindTexture!(GL.texture2D, object(of: texture))
        _ = gl.texSubImage2D.function?(
            this: gl,
            arguments: [
                .number(GL.texture2D), .number(0), .number(0), .number(0), .number(Double(size.0)),
                .number(Double(size.1)),
                .number(GL.rgba), .number(GL.unsignedByte), JSTypedArray<UInt8>(bytes).jsValue,
            ])
    }

    /// Makes a texture the size it's needed, when it isn't: the one it was is dropped once the new one is there.
    private func sized(_ texture: inout Texture?, format: Double, size: (Int, Int)) throws(JSException) {
        if let has = self.size(of: texture), has == size { return }
        texture = try Texture(gl, format: format, size: size)
    }

    private func size(of texture: borrowing Texture?) -> (Int, Int)? {
        switch texture {
        case .some(let texture): texture.size
        case .none: nil
        }
    }

    private func object(of texture: borrowing Texture?) -> JSValue {
        switch texture {
        case .some(let texture): .object(texture.object)
        case .none: .null
        }
    }

    /// Has what's drawn next go into a texture.
    private func attach(_ texture: borrowing Texture?) {
        _ = gl.framebufferTexture2D!(GL.framebuffer, GL.colorAttachment0, GL.texture2D, object(of: texture), 0)
    }

    /// Softened as a Gaussian of a deviation in pixels, across then down; with `alpha`, its opacity only; with
    /// `local`, a texture of the glass's area alone, rather than one as big as this canvas.
    private func blur(
        _ source: borrowing Texture?, into target: inout Texture?, across: inout Texture?, sigma: Double,
        alpha: Bool = false, local: Bool = false
    ) throws(JSException) {
        func uniforms(_ direction: (Double, Double)) -> (Program) -> Void {
            { program in
                func uniform(_ name: String) -> JSValue { program.uniform(name, self.gl) }
                _ = self.gl.uniform2f!(uniform("direction"), direction.0, direction.1)
                _ = self.gl.uniform1f!(uniform("sigma"), sigma)
                _ = self.gl.uniform1i!(uniform("alphaOnly"), alpha ? 1 : 0)
            }
        }
        try pass("blur", into: &across, local: local, { $0.bind("source", source) }, uniforms: uniforms((1, 0)))
        try pass("blur", into: &target, local: local, { $0.bind("source", across) }, uniforms: uniforms((0, 1)))
    }

    /// One pass of a program over the glass's area into a half-float texture; with `local`, into one as big as the
    /// area alone.
    private func pass(
        _ name: String, into target: inout Texture?, local: Bool = false, _ inputs: (inout Inputs) -> Void,
        uniforms: (Program) -> Void
    ) throws(JSException) {
        let program = try self.program(name)
        try sized(&target, format: GL.rgba16f, size: local ? (area.width, area.height) : (width, height))
        _ = gl.bindFramebuffer!(GL.framebuffer, framebuffer)
        attach(target)
        run(program, at: local ? (x: 0, y: 0) : (x: area.x, y: area.y), local: local, inputs, uniforms)
    }

    /// One pass of a program over the glass's area onto this canvas, whose rows count from the bottom.
    private func show(_ name: String, _ inputs: (inout Inputs) -> Void, uniforms: (Program) -> Void)
        throws(JSException)
    {
        let program = try self.program(name)
        _ = gl.bindFramebuffer!(GL.framebuffer, JSValue.null)
        run(program, at: (x: area.x, y: height - area.y - area.height), local: false, inputs, uniforms)
    }

    private func run(
        _ program: Program, at corner: (x: Int, y: Int), local: Bool, _ inputs: (inout Inputs) -> Void,
        _ uniforms: (Program) -> Void
    ) {
        _ = gl.viewport!(Double(corner.x), Double(corner.y), Double(area.width), Double(area.height))
        _ = gl.useProgram!(program.object)
        let reach = local ? (x: 0, y: 0) : (x: area.x, y: area.y)
        _ = gl.uniform4i!(
            program.uniform("area", gl), Double(reach.x), Double(reach.y),
            Double(reach.x + area.width - 1), Double(reach.y + area.height - 1))
        var bound = Inputs(gl: gl, program: program)
        inputs(&bound)
        uniforms(program)
        _ = gl.drawArrays!(GL.triangles, 0, 3)
    }

    /// The textures a pass reads, each lent only for as long as it takes to say which it is.
    private struct Inputs {
        let gl: JSObject
        let program: Program
        var unit = 0

        mutating func bind(_ uniform: String, _ texture: borrowing Texture?) {
            _ = gl.activeTexture!(GL.texture0 + Double(unit))
            let object: JSValue =
                switch texture {
                case .some(let texture): .object(texture.object)
                case .none: .null
                }
            _ = gl.bindTexture!(GL.texture2D, object)
            _ = gl.uniform1i!(program.uniform(uniform, gl), Double(unit))
            unit += 1
        }
    }

    /// A linked program, and where its uniforms are: asked for once each, as they never move.
    private final class Program {
        let object: JSObject
        private var uniforms: [String: JSValue] = [:]

        init(_ object: JSObject) { self.object = object }

        func uniform(_ name: String, _ gl: JSObject) -> JSValue {
            if let known = uniforms[name] { return known }
            let found = gl.getUniformLocation!(object, name)
            uniforms[name] = found
            return found
        }
    }

    private func program(_ name: String) throws(JSException) -> Program {
        if let made = programs[name] { return made }
        func shader(_ kind: Double, _ source: String) throws(JSException) -> JSObject {
            guard let shader = gl.createShader!(kind).object else { throw JSException(message: "no shader") }
            _ = gl.shaderSource!(shader, source)
            _ = gl.compileShader!(shader)
            guard gl.getShaderParameter!(shader, GL.compileStatus).boolean == true else {
                throw JSException(message: gl.getShaderInfoLog!(shader).string ?? "a shader didn't compile")
            }
            return shader
        }
        guard let program = gl.createProgram!().object, let body = Self.fragments[name] else {
            throw JSException(message: "no program \(name)")
        }
        _ = gl.attachShader!(program, try shader(GL.vertexShader, Self.vertex))
        _ = gl.attachShader!(program, try shader(GL.fragmentShader, Self.header + body))
        _ = gl.linkProgram!(program)
        guard gl.getProgramParameter!(program, GL.linkStatus).boolean == true else {
            throw JSException(message: gl.getProgramInfoLog!(program).string ?? "a program didn't link")
        }
        let made = Program(program)
        programs[name] = made
        return made
    }

    // MARK: Shaders

    /// A triangle over the whole target, with no buffers.
    private static let vertex = """
        #version 300 es
        void main() {
            vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
            gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
        }
        """

    /// What every fragment program starts with: its output, and the area it works on.
    private static let header = """
        #version 300 es
        precision highp float;
        precision highp int;
        out vec4 result;
        // The glass's area: what's outside it is from earlier glass, never read.
        uniform ivec4 area;

        """

    /// A row of weights as GLSL writes three numbers.
    private static func row(_ weights: ColorSpace.Weights) -> String {
        "vec3(" + literal(weights[0]) + ", " + literal(weights[1]) + ", " + literal(weights[2]) + ")"
    }

    /// A number as GLSL writes one: always with a point.
    private static func literal(_ value: Double) -> String {
        let text = "\(value)"
        return text.contains(".") || text.contains("e") ? text : text + ".0"
    }

    private static let fragments: [String: String] = [
        // A Gaussian along one direction, of a deviation in pixels, held at the area's edges.
        "blur": """
        uniform sampler2D source;
        uniform vec2 direction;
        uniform float sigma;
        uniform int alphaOnly;
        vec4 read(ivec2 at) { return texelFetch(source, at, 0); }
        void main() {
            ivec2 at = ivec2(gl_FragCoord.xy);
            if (sigma < 0.3) {
                vec4 kept = read(at);
                result = alphaOnly == 1 ? vec4(kept.a) : kept;
                return;
            }
            int reach = int(ceil(3.0 * sigma));
            vec4 sum = vec4(0.0);
            float total = 0.0;
            for (int i = -reach; i <= reach; i++) {
                float offset = float(i);
                float weight = exp(-offset * offset / (2.0 * sigma * sigma));
                vec4 value = read(clamp(at + ivec2(direction * offset), area.xy, area.zw));
                sum += weight * (alphaOnly == 1 ? vec4(value.a) : value);
                total += weight;
            }
            result = sum / total;
        }
        """,
        // The glass, from what's behind it softened and its shape's map, read where the glass was when its shape was
        // made: what's behind read from further in near its edges, its colour as Apple's glass makes it, tinted, its
        // light added. Outside it, its shadow and the dark line along its edge. On this canvas, whose rows count from
        // the bottom.
        "glass": """
        uniform sampler2D behind;
        // What's behind softened by the halo, and how much of the difference it lightens by.
        uniform sampler2D halo;
        uniform float haloShare;
        uniform sampler2D map;
        uniform sampler2D outline;
        uniform sampler2D shadow;
        uniform vec2 offset;
        uniform vec2 local;
        uniform vec2 localSize;
        uniform float bend;
        // The lightness out, a base and a slope in P3's lightness in, then the saturation.
        uniform vec3 lines;
        // sRGB's stored values to linear and back, and linear sRGB into P3 and back.
        vec3 decode(vec3 c) {
            vec3 a = abs(c);
            return sign(c) * mix(pow((a + 0.055) / 1.055, vec3(2.4)), a / 12.92, lessThanEqual(a, vec3(0.04045)));
        }
        vec3 encode(vec3 c) {
            vec3 a = abs(c);
            return sign(c) * mix(1.055 * pow(a, vec3(1.0 / 2.4)) - 0.055, a * 12.92, lessThanEqual(a, vec3(0.0031308)));
        }
        vec3 toP3(vec3 c) {
            return vec3(dot(\(row(ColorSpace.sRGBToP3[0])), c), dot(\(row(ColorSpace.sRGBToP3[1])), c),
                dot(\(row(ColorSpace.sRGBToP3[2])), c));
        }
        vec3 fromP3(vec3 c) {
            return vec3(dot(\(row(ColorSpace.p3ToSRGB[0])), c), dot(\(row(ColorSpace.p3ToSRGB[1])), c),
                dot(\(row(ColorSpace.p3ToSRGB[2])), c));
        }
        uniform vec4 castShadow;
        // The tint's table, a colour at each evenly spaced step of what it reads behind; how much it's tinted, and
        // whether its tint reads the lightness behind (1) or each channel (0).
        uniform sampler2D tintTable;
        uniform vec2 tinting;
        void main() {
            vec2 frame = vec2(textureSize(behind, 0));
            vec2 here = vec2(gl_FragCoord.x, frame.y - gl_FragCoord.y);
            vec2 there = here - local - offset;
            vec4 shape = texture(map, there / localSize);
            float covered = shape.a;
            float under = texture(shadow, (there - vec2(0.0, castShadow.y)) / localSize).r * castShadow.x
                * (1.0 - covered);
            if (covered <= 0.0) {
                float line = texture(outline, there / localSize).r;
                result = vec4(0.0, 0.0, 0.0, 1.0 - (1.0 - under) * (1.0 - line));
                return;
            }
            vec2 from = (here + (shape.rg - 0.5) * bend) / frame;
            vec3 core = texture(behind, from).rgb;
            vec3 seen = core + haloShare * max(texture(halo, from).rgb - core, 0.0);
            float luma = dot(seen, vec3(0.2126, 0.7152, 0.0722));
            // Its colour worked out in P3's stored values, as Apple's glass works it, then back in sRGB.
            vec3 p3 = encode(toP3(decode(seen)));
            float lightness = dot(p3, \(row(ColorSpace.p3Lightness)));
            vec3 shown = clamp(lines.x + lines.y * lightness + lines.z * (p3 - lightness), 0.0, 1.0);
            vec3 colour = clamp(encode(fromP3(decode(shown))), 0.0, 1.0);
            if (tinting.x > 0.0) {
                vec3 read = clamp(mix(seen, vec3(luma), tinting.y), 0.0, 1.0);
                float steps = float(textureSize(tintTable, 0).x);
                vec3 at = (read * (steps - 1.0) + 0.5) / steps;
                vec3 tinted = vec3(texture(tintTable, vec2(at.r, 0.5)).r, texture(tintTable, vec2(at.g, 0.5)).g,
                    texture(tintTable, vec2(at.b, 0.5)).b);
                colour = mix(colour, tinted, tinting.x);
            }
            colour = clamp(colour + shape.b * 0.5, 0.0, 1.0);
            result = vec4(colour * covered, covered + under);
        }
        """,
    ]
}

/// Drawing glass in a page with WebGL: done outside. Asked for through a token, in a scope around a page's glass.
struct Glazing: Outside {
    typealias Performer = CanvasGlass
}

extension Token where Effect == Glazing {
    /// Draws glass in the shape of what's drawn on `shape`, whose corner is at `corner` of the scene, over what's
    /// drawn on `behind`.
    func draw(
        _ look: Picture.Glass, sameShape: Bool, shape: CanvasElement, at corner: (x: Int, y: Int),
        behind: CanvasContext, in area: Rect, shown opacity: Opacity, with kept: inout CanvasGlass.Kept
    ) throws(JSException) {
        try performer.draw(
            look, sameShape: sameShape, shape: shape, at: corner, behind: behind, in: area, shown: opacity,
            with: &kept)
    }

    /// Ends a picture: what none of its glass was drawn with goes, all of it when it had none.
    func finish() { performer.finish() }
}
