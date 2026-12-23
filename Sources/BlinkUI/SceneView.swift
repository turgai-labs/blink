#if canImport(SwiftUI)
    @_exported public import Blink
    internal import BlinkCoreText
    internal import BlinkAVFoundation
    public import BlinkLayout
    public import SwiftUI
    internal import ImageIO

    /// A scene drawn live by SwiftUI, sharp at any size: playing in a loop, or held at one frame. It draws a composition
    /// made once, as SwiftUI's `VideoPlayer` plays a player made once: laying a scene out measures all its text, which
    /// a view, made again whenever what holds it is, shouldn't do each time.
    public struct SceneView: View {
        private enum Showing {
            case playing(Playing)
            case held(Frame)
        }

        private let composition: Composition
        private let showing: Showing
        private let inputs: Inputs
        @State private var frames: DecodedFrames
        @State private var glass = GlassMaps()
        /// When it began to play once, and whether it's done.
        @State private var began: Date?
        @State private var isDone = false

        /// Plays a composition, looping, or once from when it appears.
        public init(_ composition: Composition, playing: Playing = .loop, inputs: Inputs = .none) {
            (self.composition, showing, self.inputs) = (composition, .playing(playing), inputs)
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
            for video in composition.picture(at: frame, inputs).videos {
                frames[video.identity] = try await decoder.frame(of: video.asset, at: video.moment)
            }
            return SceneView(composition, at: frame, inputs: inputs, frames: frames)
        }
        /// Plays a scene, looping, or once from when it appears, laid out with Core Text each time the view is made: for
        /// previews and one-off use.
        public init(_ scene: Blink.Scene, playing: Playing = .loop, inputs: Inputs = .none) {
            self.init(Composition(scene, measure: .coreText), playing: playing, inputs: inputs)
        }
        /// Holds a scene at a frame, laid out with Core Text each time the view is made: for previews and one-off use.
        public init(_ scene: Blink.Scene, at frame: Frame, inputs: Inputs = .none) {
            self.init(Composition(scene, measure: .coreText), at: frame, inputs: inputs)
        }

        private var scene: Blink.Scene { composition.scene }

        public var body: some View {
            TimelineView(.animation(paused: isHeld || isDone)) { timeline in
                Canvas { context, size in
                    picture(at: timeline.date).draw(
                        in: &context, fitting: size, frames: frames.frame(for:), glass: glass)
                }
            }
            .aspectRatio(CGSize(width: scene.size.width.points, height: scene.size.height.points), contentMode: .fit)
            .task { await playOnce() }
        }

        /// Starts it the first time it appears, and stops asking for pictures once it's over.
        private func playOnce() async {
            guard case .playing(.once) = showing else { return }
            let start = began ?? .now
            began = start
            do {
                try await Task.sleep(for: .seconds(scene.length.seconds + start.timeIntervalSinceNow))
                isDone = true
            } catch {
                // It went away while it played: it's over when it's back, or plays on.
            }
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
            case .playing(.once):
                let played = max(0, date.timeIntervalSince(began ?? date))
                let last = scene.rate.moment(of: scene.frames[scene.frames.count - 1])
                return composition.picture(at: isDone ? last : min(.seconds(played), last), inputs)
            case .playing(.loop):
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
            frames: @escaping (BlinkLayout.Picture.Video) -> CGImage?, glass: GlassMaps
        ) {
            let (width, height) = (size.width.points, size.height.points)
            let scale = min(space.width / max(width, 1), space.height / max(height, 1))
            context.translateBy(x: (space.width - width * scale) / 2, y: (space.height - height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.fill(
                SwiftUI.Path(CGRect(x: 0, y: 0, width: width, height: height)), with: .color(Self.swiftUI(background)))
            Self.draw(
                items, in: context, frames: frames,
                glass: Glazed(all: items, background: background, maps: glass.maps(for: self, frames: frames)))
        }

        static func draw(
            _ items: [Item], in context: GraphicsContext, frames: (BlinkLayout.Picture.Video) -> CGImage?,
            glass: Glazed
        ) {
            for item in items {
                switch item {
                case .box(let box): draw(box, picture: shown(by: item, frames: frames), in: context)
                case .text(let text): draw(text, in: context)
                case .path(let painted): draw(painted, picture: shown(by: item, frames: frames), in: context)
                case .masked(let masked):
                    var through = context
                    through.clipToLayer { mask in draw(masked.mask, in: mask, frames: frames, glass: glass) }
                    draw(masked.items, in: through, frames: frames, glass: glass)
                case .filtered(let filtered):
                    if case .glass(let look) = filtered.filter {
                        draw(glass: filtered, look, in: context, frames: frames, glass: glass)
                        continue
                    }
                    // Its items as one picture, which SwiftUI blurs or shadows: the filter goes on the context the layer
                    // is drawn into, as on the layer's own it would work on each item alone.
                    var filtering = context
                    switch filtered.filter {
                    case .blur(let radius): filtering.addFilter(.blur(radius: radius.points))
                    case .shadow(let color, let radius, let offset):
                        filtering.addFilter(
                            .shadow(color: swiftUI(color), radius: radius.points, x: offset.x, y: offset.y))
                    case .glass: break
                    }
                    filtering.drawLayer { layer in draw(filtered.items, in: layer, frames: frames, glass: glass) }
                }
            }
        }

        /// The picture an item is painted with: an image's, or the frame its video shows; none while there's none.
        private static func shown(by item: Item, frames: (BlinkLayout.Picture.Video) -> CGImage?) -> CGImage? {
            if let video = item.video { return frames(video) }
            guard case .picture(let image) = item.paint, case .image(let asset) = image.content else { return nil }
            return decoded(asset)
        }

        private static func draw(_ box: BlinkLayout.Picture.Box, picture: CGImage?, in context: GraphicsContext) {
            let rect = CGRect(
                x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                width: box.size.width.points, height: box.size.height.points)
            let path = SwiftUI.Path(roundedRect: rect, cornerRadius: box.radius.points, style: .circular)
                .applying(turning(around: box.center, by: box.rotation))
            var shape = context
            shape.opacity = box.opacity.value
            if let whole = box.whole { return draw(whole, picture, in: shape) }
            paint(path, with: box.paint, picture: picture, stroke: box.stroke, in: shape)
        }

        /// A path painted inside, or along its edge.
        private static func paint(
            _ path: SwiftUI.Path, with paint: BlinkLayout.Picture.Paint, picture: CGImage?,
            stroke: BlinkLayout.Picture.Stroke?, in context: GraphicsContext
        ) {
            let shading: GraphicsContext.Shading
            switch paint {
            case .color(let color): shading = .color(swiftUI(color))
            case .gradient(let gradient): shading = Self.shading(gradient)
            case .picture(let image):
                // Shown through what's painted: the inside, or the edge as an outline of its own.
                guard stroke?.shows ?? true else { return }
                var through = context
                through.clip(to: stroke.map { path.strokedPath(style($0)) } ?? path)
                return draw(image, picture, in: through)
            }
            guard let stroke else { return context.fill(path, with: shading) }
            guard stroke.shows else { return }
            context.stroke(path, with: shading, style: style(stroke))
        }

        private static func style(_ stroke: BlinkLayout.Picture.Stroke) -> StrokeStyle {
            StrokeStyle(lineWidth: stroke.width.points, lineCap: lineCap(stroke.cap), lineJoin: .round)
        }

        private static func shading(_ gradient: BlinkLayout.Picture.Gradient) -> GraphicsContext.Shading {
            .linearGradient(
                SwiftUI.Gradient(
                    stops: gradient.stops.map {
                        SwiftUI.Gradient.Stop(color: swiftUI($0.color), location: $0.location)
                    }),
                startPoint: CGPoint(x: gradient.start.x, y: gradient.start.y),
                endPoint: CGPoint(x: gradient.end.x, y: gradient.end.y))
        }

        private static func draw(_ text: BlinkLayout.Picture.Text, in context: GraphicsContext) {
            var writing = context
            writing.opacity = text.opacity.value
            writing.concatenate(turning(around: text.center, by: text.rotation))
            // Set at its font's own size, as measured, then drawn as big as its scale: a scaled element's text is
            // spaced as it is unscaled.
            writing.translateBy(x: text.center.x, y: text.center.y)
            writing.scaleBy(x: text.scale, y: text.scale)
            writing.draw(
                SwiftUI.Text(text.string).font(SwiftUI.Font(text.font.coreText)).foregroundStyle(swiftUI(text.color)),
                at: .zero, anchor: .center)
        }

        /// A shape that's no rounded rectangle.
        private static func draw(
            _ shape: BlinkLayout.Picture.PaintedPath, picture: CGImage?, in context: GraphicsContext
        ) {
            var drawing = context
            drawing.opacity = shape.opacity.value
            paint(swiftUIPath(shape.shown), with: shape.paint, picture: picture, stroke: shape.stroke, in: drawing)
        }

        /// A picture, turned around its middle.
        private static func draw(
            _ image: BlinkLayout.Picture.Image, _ picture: CGImage?, in context: GraphicsContext
        ) {
            guard let picture else { return }
            var drawing = context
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

        static func swiftUI(_ color: Blink.Color) -> SwiftUI.Color {
            SwiftUI.Color(.displayP3, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha.value)
        }
    }

#endif
