#if canImport(SwiftUI)
    @_exported public import Blink
    internal import BlinkCoreText
    internal import BlinkAVFoundation
    public import BlinkLayout
    internal import BlinkMetal
    internal import Metal
    internal import os
    public import SwiftUI
    internal import ImageIO

    /// A scene drawn live by SwiftUI, sharp at any size: playing in a loop, or held at one frame. It draws a composition
    /// made once, as SwiftUI's `VideoPlayer` plays a player made once: laying a scene out measures all its text, which
    /// a view, made again whenever what holds it is, shouldn't do each time.
    public struct SceneView: View {
        private enum Showing {
            case playing
            case held(Frame)
        }

        private let composition: Composition
        private let showing: Showing
        private let inputs: Inputs
        @State private var frames: DecodedFrames

        /// Plays a composition, looping.
        public init(_ composition: Composition, inputs: Inputs = .none) {
            (self.composition, showing, self.inputs) = (composition, .playing, inputs)
            _frames = State(initialValue: DecodedFrames())
        }
        /// Holds a composition at a frame.
        public init(_ composition: Composition, at frame: Frame, inputs: Inputs = .none) {
            self.init(composition, at: frame, inputs: inputs, frames: [:])
        }
        private init(_ composition: Composition, at frame: Frame, inputs: Inputs, frames: [Identity: CGImage]) {
            (self.composition, showing, self.inputs) = (composition, .held(frame), inputs)
            _frames = State(initialValue: DecodedFrames(ready: frames))
        }
        /// Holds a composition at a frame, its videos' frames decoded first: a view that's complete the moment it's
        /// drawn, for a still made with `ImageRenderer`.
        public static func ready(_ composition: Composition, at frame: Frame, inputs: Inputs = .none) async throws
            -> SceneView
        {
            let decoder = VideoFrames()
            var frames: [Identity: CGImage] = [:]
            for case .video(let video) in composition.picture(at: frame, inputs).everyItem {
                frames[video.identity] = try await decoder.frame(of: video.asset, at: video.moment)
            }
            return SceneView(composition, at: frame, inputs: inputs, frames: frames)
        }
        /// Plays a scene, looping, laid out with Core Text each time the view is made: for previews and one-off use.
        public init(_ scene: Blink.Scene, inputs: Inputs = .none) {
            self.init(Composition(scene, measure: .coreText), inputs: inputs)
        }
        /// Holds a scene at a frame, laid out with Core Text each time the view is made: for previews and one-off use.
        public init(_ scene: Blink.Scene, at frame: Frame, inputs: Inputs = .none) {
            self.init(Composition(scene, measure: .coreText), at: frame, inputs: inputs)
        }

        private var scene: Blink.Scene { composition.scene }

        public var body: some View {
            TimelineView(.animation(paused: isHeld)) { timeline in
                Canvas { context, size in
                    picture(at: timeline.date).draw(in: &context, fitting: size, frames: frames.frame(for:))
                }
            }
            .aspectRatio(CGSize(width: scene.size.width.points, height: scene.size.height.points), contentMode: .fit)
        }

        private var isHeld: Bool {
            switch showing {
            case .playing: false
            case .held: true
            }
        }

        private func picture(at date: Date) -> BlinkLayout.Picture {
            switch showing {
            case .held(let frame): return composition.picture(at: frame, inputs)
            case .playing:
                let loop = max(scene.length.seconds, 1 / Double(scene.rate.perSecond))
                return composition.picture(
                    at: .seconds(date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: loop)), inputs)
            }
        }
    }

    extension BlinkLayout.Picture {
        /// Draws the picture with SwiftUI, scaled to fit and centred. Text uses the very Core Text font the video draws with.
        func draw(
            in context: inout GraphicsContext, fitting space: CGSize,
            frames: @escaping (BlinkLayout.Picture.Video) -> CGImage?
        ) {
            let (width, height) = (size.width.points, size.height.points)
            let scale = min(space.width / max(width, 1), space.height / max(height, 1))
            context.translateBy(x: (space.width - width * scale) / 2, y: (space.height - height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.fill(
                SwiftUI.Path(CGRect(x: 0, y: 0, width: width, height: height)), with: .color(Self.swiftUI(background)))
            Self.draw(items, in: context, frames: frames, glass: glassed(frames: frames))
        }

        /// Each glass in the picture, drawn: what's drawn before it and its shape rendered offscreen in its area only,
        /// where SwiftUI draws no glass of its own, and the glass made from them by the very Metal glass the video
        /// output draws with. In order, so glass over glass sees the glass behind it.
        private func glassed(frames: @escaping (BlinkLayout.Picture.Video) -> CGImage?) -> [Identity: Glassed] {
            var glassed: [Identity: Glassed] = [:]
            let (width, height) = (Int(size.width.points.rounded()), Int(size.height.points.rounded()))
            for case .filtered(let filtered) in everyItem {
                guard case .glass(let look) = filtered.filter, let area = Picture.area(of: filtered, look),
                    let glazing = GlassDrawing.glazing(), let space = CGColorSpace(name: CGColorSpace.sRGB)
                else { continue }
                // Its area in whole points, within the frame.
                let (x0, y0) = (max(0, Int(area.origin.x.rounded(.down))), max(0, Int(area.origin.y.rounded(.down))))
                let (x1, y1) = (
                    min(width, Int((area.origin.x + area.size.width.points).rounded(.up))),
                    min(height, Int((area.origin.y + area.size.height.points).rounded(.up)))
                )
                guard x1 > x0, y1 > y0 else { continue }
                let part = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
                func render(_ items: [Item], on ground: Blink.Color) -> CGImage? {
                    Self.rendered(items, on: ground, part, frames: frames, glass: glassed)
                }
                do {
                    guard let behind = render(Picture.items(items, before: filtered.identity), on: background),
                        let onBlack = render(filtered.items, on: .black),
                        let onWhite = render(filtered.items, on: .white)
                    else { continue }
                    let image = try glazing.glass(
                        look, behind: try glazing.texture(of: behind),
                        shape: (try glazing.texture(of: onBlack), try glazing.texture(of: onWhite)), scale: 1,
                        colorSpace: space)
                    glassed[filtered.identity] = Glassed(image: image, rect: part)
                } catch {
                    GlassDrawing.log.error("Glass couldn't be drawn: \(error)")
                }
            }
            return glassed
        }

        /// Glass drawn: a picture of its area, clear but for the glass, and where it goes.
        struct Glassed {
            let image: CGImage
            let rect: CGRect
        }

        /// The part of the items in a rectangle of the scene, drawn offscreen at one pixel a point, on a colour.
        private static func rendered(
            _ items: [Item], on background: Blink.Color, _ part: CGRect,
            frames: @escaping (BlinkLayout.Picture.Video) -> CGImage?, glass: [Identity: Glassed]
        ) -> CGImage? {
            let renderer = ImageRenderer(
                content: Canvas { context, _ in
                    var context = context
                    context.translateBy(x: -part.minX, y: -part.minY)
                    context.fill(SwiftUI.Path(part), with: .color(swiftUI(background)))
                    draw(items, in: context, frames: frames, glass: glass)
                }
                .frame(width: part.width, height: part.height))
            renderer.scale = 1
            return renderer.cgImage
        }

        private static func draw(
            _ items: [Item], in context: GraphicsContext, frames: (BlinkLayout.Picture.Video) -> CGImage?,
            glass: [Identity: Glassed]
        ) {
            for item in items {
                switch item {
                case .box(let box): draw(box, in: context)
                case .text(let text): draw(text, in: context)
                case .line(let line): draw(line, in: context)
                case .path(let painted): draw(painted, in: context)
                case .image(let image): draw(image, in: context)
                case .video(let video):
                    frames(video).map { draw(video, frame: $0, in: context) }
                case .masked(let masked):
                    var through = context
                    through.clipToLayer { mask in draw(masked.mask, in: mask, frames: frames, glass: glass) }
                    draw(masked.items, in: through, frames: frames, glass: glass)
                case .filtered(let filtered):
                    // Glass: its picture, made before.
                    if case .glass = filtered.filter {
                        if let drawn = glass[filtered.identity] {
                            context.draw(SwiftUI.Image(decorative: drawn.image, scale: 1), in: drawn.rect)
                        }
                        continue
                    }
                    // Its items as one picture, which SwiftUI blurs or shadows.
                    context.drawLayer { layer in
                        switch filtered.filter {
                        case .blur(let radius): layer.addFilter(.blur(radius: radius.points))
                        case .shadow(let color, let radius, let offset):
                            layer.addFilter(
                                .shadow(color: swiftUI(color), radius: radius.points, x: offset.x, y: offset.y))
                        case .glass: break
                        }
                        draw(filtered.items, in: layer, frames: frames, glass: glass)
                    }
                }
            }
        }

        /// A video's frame, turned around its middle.
        private static func draw(_ video: BlinkLayout.Picture.Video, frame: CGImage, in context: GraphicsContext) {
            var drawing = context
            drawing.opacity = video.opacity.value
            drawing.concatenate(turning(around: video.center, by: video.rotation))
            drawing.draw(
                SwiftUI.Image(decorative: frame, scale: 1),
                in: CGRect(
                    x: video.center.x - video.size.width.points / 2, y: video.center.y - video.size.height.points / 2,
                    width: video.size.width.points, height: video.size.height.points))
        }

        private static func draw(_ box: BlinkLayout.Picture.Box, in context: GraphicsContext) {
            let rect = CGRect(
                x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                width: box.size.width.points, height: box.size.height.points)
            let path = SwiftUI.Path(roundedRect: rect, cornerRadius: box.radius.points, style: .circular)
                .applying(turning(around: box.center, by: box.rotation))
            var shape = context
            shape.opacity = box.opacity.value
            switch box.paint {
            case .fill(let color): shape.fill(path, with: .color(swiftUI(color)))
            case .gradient(let gradient):
                // Its ends are points of the box, turned with it.
                let turn = turning(around: box.center, by: box.rotation)
                func point(_ anchor: Blink.Anchor) -> CGPoint {
                    CGPoint(x: rect.minX + anchor.x * rect.width, y: rect.minY + anchor.y * rect.height).applying(turn)
                }
                shape.fill(
                    path,
                    with: .linearGradient(
                        SwiftUI.Gradient(
                            stops: gradient.stops.map {
                                SwiftUI.Gradient.Stop(color: swiftUI($0.color), location: $0.location)
                            }),
                        startPoint: point(gradient.start), endPoint: point(gradient.end)))
            case .stroke(let color, let width):
                shape.stroke(path, with: .color(swiftUI(color)), lineWidth: width.points)
            }
        }

        private static func draw(_ text: BlinkLayout.Picture.Text, in context: GraphicsContext) {
            var writing = context
            writing.opacity = text.opacity.value
            writing.concatenate(turning(around: text.center, by: text.rotation))
            writing.draw(
                SwiftUI.Text(text.string).font(SwiftUI.Font(text.font.coreText)).foregroundStyle(swiftUI(text.color)),
                at: CGPoint(x: text.center.x, y: text.center.y), anchor: .center)
        }

        /// A line: its path trimmed as SwiftUI trims, and its arrowheads.
        private static func draw(_ line: BlinkLayout.Picture.Line, in context: GraphicsContext) {
            let drawing = line.drawing
            let path = swiftUIPath(drawing.path)
            let cap = lineCap(line.cap)
            var stroke = context
            stroke.opacity = line.opacity.value
            stroke.stroke(
                path.trimmedPath(from: drawing.from, to: drawing.to), with: .color(swiftUI(line.color)),
                style: StrokeStyle(lineWidth: line.width.points, lineCap: cap, lineJoin: .round))
            var heads = SwiftUI.Path()
            for head in drawing.arrowheads {
                heads.addLines(head.map { CGPoint(x: $0.x, y: $0.y) })
                heads.closeSubpath()
            }
            stroke.fill(heads, with: .color(swiftUI(line.color)))
        }

        /// A shape: filled, or its outline trimmed as SwiftUI trims.
        private static func draw(_ shape: BlinkLayout.Picture.PaintedPath, in context: GraphicsContext) {
            var drawing = context
            drawing.opacity = shape.opacity.value
            let path = swiftUIPath(shape.path)
            switch shape.paint {
            case .fill(let color): drawing.fill(path, with: .color(swiftUI(color)))
            case .stroke(let color, let width, let cap, let from, let to):
                // A stroke of nothing still draws its caps: none shows instead.
                guard to - from > 0.00001 else { return }
                drawing.stroke(
                    path.trimmedPath(from: from, to: to), with: .color(swiftUI(color)),
                    style: StrokeStyle(lineWidth: width.points, lineCap: lineCap(cap), lineJoin: .round))
            }
        }

        /// A picture, turned around its middle.
        private static func draw(_ image: BlinkLayout.Picture.Image, in context: GraphicsContext) {
            guard let picture = decoded(image.asset) else { return }
            var drawing = context
            drawing.opacity = image.opacity.value
            drawing.concatenate(turning(around: image.center, by: image.rotation))
            drawing.draw(
                SwiftUI.Image(decorative: picture, scale: 1),
                in: CGRect(
                    x: image.center.x - image.size.width.points / 2, y: image.center.y - image.size.height.points / 2,
                    width: image.size.width.points, height: image.size.height.points))
        }

        /// Each picture file decoded once, as views are drawn every frame on the main actor.
        private static var pictures: [ImageAsset: CGImage] = [:]

        private static func decoded(_ asset: ImageAsset) -> CGImage? {
            if let picture = pictures[asset] { return picture }
            let picture = Pictures.decoded(asset)
            pictures[asset] = picture
            return picture
        }

        /// A path as SwiftUI draws it.
        private static func swiftUIPath(_ path: BlinkLayout.Layer.Path) -> SwiftUI.Path {
            func cg(_ point: Blink.Point) -> CGPoint { CGPoint(x: point.x, y: point.y) }
            var drawn = SwiftUI.Path()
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

        private static func lineCap(_ cap: Blink.Line.Cap) -> CGLineCap {
            switch cap {
            case .butt: .butt
            case .round: .round
            case .square: .square
            }
        }

        /// A turn around a point, as a transform of what's drawn in the scene's space.
        private static func turning(around center: Blink.Point, by angle: Blink.Angle) -> CGAffineTransform {
            CGAffineTransform(translationX: center.x, y: center.y).rotated(by: angle.radians)
                .translatedBy(x: -center.x, y: -center.y)
        }

        private static func swiftUI(_ color: Blink.Color) -> SwiftUI.Color {
            SwiftUI.Color(.displayP3, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha.value)
        }
    }

    /// The Metal glass the SwiftUI player draws with, made the first time glass is drawn. On the main actor, as
    /// SwiftUI is.
    enum GlassDrawing {
        private static var made: Glazing?
        static let log = Logger(subsystem: "Blink", category: "glass")

        static func glazing() -> Glazing? {
            if let made { return made }
            guard let device = MTLCreateSystemDefaultDevice(), let commands = device.makeCommandQueue() else {
                return nil
            }
            do {
                let glazing = try Glazing(device: device, commands: commands)
                made = glazing
                return glazing
            } catch {
                log.error("No Metal glass: \(error)")
                return nil
            }
        }
    }
#endif
