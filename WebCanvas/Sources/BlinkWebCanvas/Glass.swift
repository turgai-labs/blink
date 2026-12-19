public import BlinkLayout
public import JavaScriptKit

/// Glass on the canvas, drawn with WebGL 2: the same steps as the video output's Metal glass, written for WebGL, with
/// the same measured numbers, `GlassOptics`', its tables made from them. What's drawn behind the glass and its shape
/// are taken from their canvases as textures, the glass drawn on a WebGL canvas of its own, and that drawn over what's
/// behind. Its size, the radius of its biggest inner circle, is found on the GPU too, so nothing is read back.
final class CanvasGlass {
    private let canvas: CanvasElement
    private let gl: JSObject
    private let (width, height): (Int, Int)
    private var programs: [String: JSObject] = [:]
    private var textures: [String: JSObject] = [:]
    private let framebuffer: JSObject
    /// The area of the frame the glass being drawn works on: its left, top, width and height in pixels.
    private var area = (x: 0, y: 0, width: 0, height: 0)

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

    /// Draws glass in the shape of what's drawn on `shape`, over what's drawn on `behind`, the canvas `context` draws
    /// on: every pass in the glass's area alone.
    func draw(_ look: Picture.Glass, shape: CanvasElement, behind: CanvasContext, in glassArea: Rect)
        throws(JSException)
    {
        let optics = GlassOptics(look.variant)
        let point = look.scale
        let x0 = max(0, Int(glassArea.origin.x.rounded(.down)))
        let y0 = max(0, Int(glassArea.origin.y.rounded(.down)))
        let x1 = min(width, Int((glassArea.origin.x + glassArea.size.width.points).rounded(.up)))
        let y1 = min(height, Int((glassArea.origin.y + glassArea.size.height.points).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return }
        area = (x0, y0, x1 - x0, y1 - y0)
        try upload(shape.jsObject, into: "shape", filter: GL.nearest)
        guard let behindCanvas = behind.jsObject.canvas.object else { return }
        try upload(behindCanvas, into: "behind", filter: GL.linear)
        // Each pixel's nearest pixel outside the shape, by jumps halving from the largest power of two.
        try pass("seed", into: "seedsA", format: GL.rg32f, ["shape": "shape"])
        var (from, to) = ("seedsA", "seedsB")
        var step = 1
        while step * 2 <= max(area.width, area.height) { step *= 2 }
        while step >= 1 {
            try pass("jump", into: to, format: GL.rg32f, ["from": from]) { program in
                _ = self.gl.uniform1i!(self.gl.getUniformLocation!(program, "step"), Double(step))
            }
            (from, to) = (to, from)
            step /= 2
        }
        // Distances from the edge, smoothed; the largest, halved down to one pixel; what's behind softened by the
        // glass's size; its shadow.
        try pass("measure", into: "distances", ["seeds": from])
        try blur("distances", into: "field", sigma: 2 * point)
        var (size, source, level) = ((width, height), "distances", 0)
        while size.0 > 1 || size.1 > 1 {
            size = ((size.0 + 1) / 2, (size.1 + 1) / 2)
            let target = "largest\(level)"
            try pass("largest", into: target, size: size, whole: true, ["source": source]) { program in
                _ = self.gl.uniform1i!(self.gl.getUniformLocation!(program, "first"), level == 0 ? 1 : 0)
            }
            (source, level) = (target, level + 1)
        }
        try blur("behind", into: "soft", sigma: 0, bySize: source, look: look)
        try blur("shape", into: "shadow", sigma: optics.shadow.softness * point, alpha: true)
        // The glass, on this canvas, then drawn over what's behind.
        try pass(
            "glass", into: nil,
            [
                "behind": "soft", "shape": "shape", "field": "field", "distances": "distances", "shadow": "shadow",
                "largest": source,
            ]
        ) { program in
            func uniform(_ name: String) -> JSValue { self.gl.getUniformLocation!(program, name) }
            _ = self.gl.uniform1f!(uniform("point"), point)
            _ = self.gl.uniform2f!(uniform("brighten"), optics.brighten.base, optics.brighten.slope)
            _ = self.gl.uniform2f!(uniform("colourful"), optics.colourful.base, optics.colourful.slope)
            _ = self.gl.uniform1i!(uniform("regular"), look.variant == .regular ? 1 : 0)
            _ = self.gl.uniform4f!(
                uniform("castShadow"), optics.shadow.darkness, optics.shadow.drop * point, 0, 0)
            let tint = look.tint
            _ = self.gl.uniform4f!(
                uniform("tint"), tint?.red ?? 0, tint?.green ?? 0, tint?.blue ?? 0, tint?.alpha.value ?? 0)
        }
        try behind.setTransform(1, 0, 0, 1, 0, 0)
        try behind.setGlobalAlpha(1)
        try behind.setGlobalCompositeOperation("source-over")
        // Only its area, drawn back where it was taken from.
        let (ax, ay, aw, ah) = (Double(area.x), Double(area.y), Double(area.width), Double(area.height))
        try behind.drawCanvasPart(canvas, ax, ay, aw, ah, ax, ay, aw, ah)
    }

    // MARK: WebGL

    /// A canvas's pixels into a texture of their own, top row first.
    private func upload(_ source: JSObject, into name: String, filter: Double) throws(JSException) {
        let texture = try self.texture(name, format: GL.rgba8, size: (width, height), filter: filter)
        _ = gl.bindTexture!(GL.texture2D, texture)
        _ = gl.texSubImage2D!(GL.texture2D, 0, 0, 0, GL.rgba, GL.unsignedByte, source)
    }

    /// A texture by name, made the first time, of a format and size, filtered as given.
    private func texture(_ name: String, format: Double, size: (Int, Int), filter: Double) throws(JSException)
        -> JSObject
    {
        if let made = textures[name] { return made }
        guard let texture = gl.createTexture!().object else { throw JSException(message: "no texture") }
        _ = gl.bindTexture!(GL.texture2D, texture)
        _ = gl.texStorage2D!(GL.texture2D, 1, format, Double(size.0), Double(size.1))
        for (key, value) in [
            (GL.minFilter, filter), (GL.magFilter, filter), (GL.wrapS, GL.clampToEdge), (GL.wrapT, GL.clampToEdge),
        ] {
            _ = gl.texParameteri!(GL.texture2D, key, value)
        }
        textures[name] = texture
        return texture
    }

    /// Softened as a Gaussian of a deviation in pixels, across then down; with `bySize`, as much as the glass whose
    /// largest inner radius is in that one-pixel texture is softened; with `alpha`, its opacity only.
    private func blur(
        _ source: String, into target: String, sigma: Double, bySize: String? = nil, look: Picture.Glass? = nil,
        alpha: Bool = false
    ) throws(JSException) {
        for (direction, from, to) in [((1.0, 0.0), source, target + "Across"), ((0.0, 1.0), target + "Across", target)]
        {
            try pass("blur", into: to, ["source": from, "largest": bySize ?? source]) { program in
                func uniform(_ name: String) -> JSValue { self.gl.getUniformLocation!(program, name) }
                _ = self.gl.uniform2f!(uniform("direction"), direction.0, direction.1)
                _ = self.gl.uniform1f!(uniform("sigma"), sigma)
                _ = self.gl.uniform1i!(uniform("bySize"), bySize == nil ? 0 : 1)
                _ = self.gl.uniform1i!(uniform("regular"), look?.variant == .regular ? 1 : 0)
                _ = self.gl.uniform1f!(uniform("point"), look?.scale ?? 1)
                _ = self.gl.uniform1i!(uniform("alphaOnly"), alpha ? 1 : 0)
            }
        }
    }

    /// One pass of a program over a target, half floats unless said, or over this canvas when there's none.
    private func pass(
        _ name: String, into target: String?, format: Double = GL.rgba16f, size: (Int, Int)? = nil, whole: Bool = false,
        _ inputs: [String: String], uniforms: (JSObject) -> Void = { _ in }
    ) throws(JSException) {
        let program = try self.program(name)
        let full = size ?? (width, height)
        if let target {
            let texture = try self.texture(
                target, format: format, size: full, filter: format == GL.rg32f ? GL.nearest : GL.linear)
            _ = gl.bindFramebuffer!(GL.framebuffer, framebuffer)
            _ = gl.framebufferTexture2D!(GL.framebuffer, GL.colorAttachment0, GL.texture2D, texture, 0)
        } else {
            _ = gl.bindFramebuffer!(GL.framebuffer, JSValue.null)
        }
        // The glass's area, rows counted from the top in textures, from the bottom on this canvas.
        if whole {
            _ = gl.viewport!(0, 0, Double(full.0), Double(full.1))
        } else if target == nil {
            _ = gl.viewport!(
                Double(area.x), Double(height - area.y - area.height), Double(area.width), Double(area.height))
        } else {
            _ = gl.viewport!(Double(area.x), Double(area.y), Double(area.width), Double(area.height))
        }
        _ = gl.useProgram!(program)
        _ = gl.uniform4i!(
            gl.getUniformLocation!(program, "area"), Double(area.x), Double(area.y), Double(area.x + area.width - 1),
            Double(area.y + area.height - 1))
        for (unit, (uniform, texture)) in inputs.sorted(by: { $0.key < $1.key }).enumerated() {
            _ = gl.activeTexture!(GL.texture0 + Double(unit))
            _ = gl.bindTexture!(GL.texture2D, textures[texture].map(JSValue.object) ?? .null)
            _ = gl.uniform1i!(gl.getUniformLocation!(program, uniform), Double(unit))
        }
        uniforms(program)
        _ = gl.drawArrays!(GL.triangles, 0, 3)
    }

    private func program(_ name: String) throws(JSException) -> JSObject {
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
        programs[name] = program
        return program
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

    /// What every fragment program starts with: its output, and the measured tables as functions.
    private static var header: String {
        func table(_ name: String, _ rows: [(Double, Double)]) -> String {
            var body = "float \(name)(float x) {\n    if (x <= \(literal(rows[0].0))) return \(literal(rows[0].1));\n"
            for index in 1..<rows.count {
                let (a, b) = (rows[index - 1], rows[index])
                body +=
                    "    if (x <= \(literal(b.0))) return mix(\(literal(a.1)), \(literal(b.1)), (x - \(literal(a.0))) / \(literal(b.0 - a.0)));\n"
            }
            return body + "    return \(literal(rows[rows.count - 1].1));\n}\n"
        }
        let (o0, top, bottom) = (
            GlassOptics.outline(facing: 0), GlassOptics.outline(facing: -1), GlassOptics.outline(facing: 1)
        )
        return """
            #version 300 es
            precision highp float;
            precision highp int;
            out vec4 result;
            // The glass's area: what's outside it is from earlier glass, never read.
            uniform ivec4 area;
            \(table("rimShift", GlassOptics.rimShift))
            \(table("rimLightClear", GlassOptics(.clear).rimLightTable))
            \(table("rimLightRegular", GlassOptics(.regular).rimLightTable))
            \(table("regularSoftness", GlassOptics(.regular).softnessTable))
            \(table("clearSoftness", GlassOptics(.clear).softnessTable))
            float outline(float y) {
                return \(literal(o0)) - \(literal((2 * o0 - top - bottom) / 2)) * y * y - \(literal((top - bottom) / 2)) * y;
            }
            float strength(float inner) {
                return \(literal(GlassOptics.strengthAtSmallest)) + (1.0 - \(literal(GlassOptics.strengthAtSmallest)))
                    * clamp((inner - \(literal(GlassOptics.smallest))) / \(literal(GlassOptics.largest - GlassOptics.smallest)), 0.0, 1.0);
            }

            """
    }

    /// A number as GLSL writes one: always with a point.
    private static func literal(_ value: Double) -> String {
        let text = "\(value)"
        return text.contains(".") || text.contains("e") ? text : text + ".0"
    }

    private static let fragments: [String: String] = [
        // Outside the shape a pixel is its own nearest outside pixel; inside, not yet found.
        "seed": """
        uniform sampler2D shape;
        void main() {
            ivec2 at = ivec2(gl_FragCoord.xy);
            float covered = texelFetch(shape, at, 0).a;
            result = vec4(covered >= 0.5 ? vec2(-1e6) : vec2(at), 0.0, 1.0);
        }
        """,
        "jump": """
        uniform sampler2D from;
        uniform int step;
        void main() {
            ivec2 at = ivec2(gl_FragCoord.xy), size = textureSize(from, 0);
            vec2 here = vec2(at);
            vec2 best = texelFetch(from, at, 0).xy;
            float bestDistance = best.x > -1e5 ? distance(best, here) : 1e9;
            for (int dy = -1; dy <= 1; dy++) {
                for (int dx = -1; dx <= 1; dx++) {
                    ivec2 there = at + ivec2(dx, dy) * step;
                    if (there.x < area.x || there.y < area.y || there.x > area.z || there.y > area.w) continue;
                    vec2 candidate = texelFetch(from, there, 0).xy;
                    float d = distance(candidate, here);
                    if (candidate.x > -1e5 && d < bestDistance) { best = candidate; bestDistance = d; }
                }
            }
            result = vec4(best, 0.0, 1.0);
        }
        """,
        "measure": """
        uniform sampler2D seeds;
        void main() {
            ivec2 at = ivec2(gl_FragCoord.xy);
            vec2 nearest = texelFetch(seeds, at, 0).xy;
            result = vec4(nearest.x > -1e5 ? distance(nearest, vec2(at)) : 0.0);
        }
        """,
        // The largest of each two by two, halving toward one pixel.
        "largest": """
        uniform sampler2D source;
        uniform int first;
            // On the first halving only the glass's area counts; after it, everything halved from it.
            bool inside(ivec2 p) {
                return first == 0 || (p.x >= area.x && p.y >= area.y && p.x <= area.z && p.y <= area.w);
            }
            void main() {
            ivec2 at = ivec2(gl_FragCoord.xy) * 2, size = textureSize(source, 0) - 1;
            float a = inside(at) ? texelFetch(source, min(at, size), 0).r : 0.0;
            float b = inside(at + ivec2(1, 0)) ? texelFetch(source, min(at + ivec2(1, 0), size), 0).r : 0.0;
            float c = inside(at + ivec2(0, 1)) ? texelFetch(source, min(at + ivec2(0, 1), size), 0).r : 0.0;
            float d = inside(at + ivec2(1, 1)) ? texelFetch(source, min(at + ivec2(1, 1), size), 0).r : 0.0;
            result = vec4(max(max(a, b), max(c, d)));
        }
        """,
        // A Gaussian along one direction, of a given deviation in pixels, or of the deviation glass of the size in
        // `largest` is softened by.
        "blur": """
        uniform sampler2D source;
        uniform sampler2D largest;
        uniform vec2 direction;
        uniform float sigma;
        uniform float point;
        uniform int bySize;
        uniform int regular;
        uniform int alphaOnly;
        void main() {
            ivec2 at = ivec2(gl_FragCoord.xy), size = textureSize(source, 0) - 1;
            float deviation = sigma;
            if (bySize == 1) {
                float inner = texelFetch(largest, ivec2(0), 0).r / point;
                deviation = (regular == 1 ? regularSoftness(inner) : clearSoftness(inner)) * point;
            }
            if (deviation < 0.3) {
                vec4 kept = texelFetch(source, at, 0);
                result = alphaOnly == 1 ? vec4(kept.a) : kept;
                return;
            }
            int reach = int(ceil(3.0 * deviation));
            vec4 sum = vec4(0.0);
            float total = 0.0;
            for (int i = -reach; i <= reach; i++) {
                float offset = float(i);
                float weight = exp(-offset * offset / (2.0 * deviation * deviation));
                ivec2 there = clamp(at + ivec2(direction * offset), area.xy, area.zw);
                vec4 value = texelFetch(source, there, 0);
                sum += weight * (alphaOnly == 1 ? vec4(value.a) : value);
                total += weight;
            }
            result = sum / total;
        }
        """,
        // The glass: what's behind softened, read from further in near the edge, its colour as Apple's glass makes
        // it, tinted, lit along its top and bottom edges; outside it, its shadow and the dark line along its edge. On
        // the canvas, whose rows count from the bottom.
        "glass": """
        uniform sampler2D behind;
        uniform sampler2D shape;
        uniform sampler2D field;
        uniform sampler2D distances;
        uniform sampler2D shadow;
        uniform sampler2D largest;
        uniform float point;
        uniform vec2 brighten;
        uniform vec2 colourful;
        uniform int regular;
        uniform vec4 castShadow;
        uniform vec4 tint;
        void main() {
            ivec2 size = textureSize(shape, 0);
            ivec2 at = ivec2(int(gl_FragCoord.x), size.y - 1 - int(gl_FragCoord.y));
            vec2 here = vec2(at) + 0.5, frame = vec2(size);
            float covered = texelFetch(shape, at, 0).a;
            float shade = texture(shadow, (here - vec2(0.0, castShadow.y)) / frame).r * castShadow.x;
            float under = shade * (1.0 - covered);
            if (covered <= 0.0) {
                vec2 inward = vec2(0.0);
                for (int dy = -1; dy <= 1; dy++) {
                    for (int dx = -1; dx <= 1; dx++) {
                        ivec2 near = clamp(at + ivec2(dx, dy), area.xy, area.zw);
                        inward += vec2(float(dx), float(dy)) * texelFetch(shape, near, 0).a;
                    }
                }
                float line = length(inward) > 0.01 ? outline(-normalize(inward).y) * min(1.0, 0.5 * point) : 0.0;
                result = vec4(0.0, 0.0, 0.0, 1.0 - (1.0 - under) * (1.0 - line));
                return;
            }
            vec2 rising = vec2(
                texture(field, (here + vec2(1.0, 0.0)) / frame).r - texture(field, (here - vec2(1.0, 0.0)) / frame).r,
                texture(field, (here + vec2(0.0, 1.0)) / frame).r - texture(field, (here - vec2(0.0, 1.0)) / frame).r);
            vec2 outward = length(rising) > 1e-4 ? -normalize(rising) : vec2(0.0);
            float inner = texelFetch(largest, ivec2(0), 0).r / point;
            // How deep it is: from the pixel's middle to the edge, exactly, as the measured tables are; the smoothed
            // distance only says which way the edge faces.
            float depth = max(texelFetch(distances, at, 0).r - 0.5, 0.0) / point;
            float shift = min(strength(inner) * rimShift(depth), max(inner - depth, 0.0));
            vec3 colour = texture(behind, (here - outward * shift * point) / frame).rgb;
            float luma = dot(colour, vec3(0.2126, 0.7152, 0.0722));
            float lifted = brighten.x + brighten.y * luma;
            colour = clamp(lifted + (colourful.x + colourful.y * luma) * (colour - luma), 0.0, 1.0);
            colour = mix(colour, tint.rgb, tint.a * 0.5);
            colour += (regular == 1 ? rimLightRegular(depth) : rimLightClear(depth)) * outward.y * outward.y;
            colour = clamp(colour, 0.0, 1.0);
            result = vec4(colour * covered, covered + under);
        }
        """,
    ]
}
