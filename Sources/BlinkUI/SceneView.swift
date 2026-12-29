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
        /// Its videos' frames, for one that's held complete from the start.
        private let ready: [Identity: CGImage]
        @State private var cut = SceneCut()
        /// When it began to play once.
        @State private var began: Date?

        /// Plays a composition, looping, or once from when it appears.
        public init(_ composition: Composition, playing: Playing = .loop, inputs: Inputs = .none) {
            (self.composition, showing, self.inputs) = (composition, .playing(playing), inputs)
            ready = [:]
        }
        /// Holds a composition at a frame.
        public init(_ composition: Composition, at frame: Frame, inputs: Inputs = .none) {
            self.init(composition, at: frame, inputs: inputs, frames: [:])
        }
        private init(_ composition: Composition, at frame: Frame, inputs: Inputs, frames: [Identity: CGImage]) {
            (self.composition, showing, self.inputs) = (composition, .held(frame), inputs)
            ready = frames
        }
        /// Holds a composition at a frame, its videos' frames decoded first: a view that's complete the moment it's
        /// drawn, for a still made with `ImageRenderer`.
        public static func ready(_ composition: Composition, at frame: Frame, inputs: Inputs = .none) async throws
            -> SceneView
        {
            let frames = try await VideoFrames().frames(of: composition.picture(at: frame, inputs))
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
            content
                .aspectRatio(
                    CGSize(width: scene.size.width.points, height: scene.size.height.points), contentMode: .fit)
        }

        @ViewBuilder private var content: some View {
            switch showing {
            case .held(let frame):
                PictureView(fitting: composition.picture(at: frame, inputs), ready: ready).equatable()
            case .playing(let playing):
                ScenePieces(
                    composition: composition, pieces: cut.pieces(of: composition),
                    clock: SceneClock(playing, scene, began: began), inputs: inputs
                )
                .onAppear { began = began ?? .now }
            }
        }
    }

    extension BlinkLayout.Picture {
        // Each kind of item drawn with SwiftUI, in the scene's points. Text uses the very Core Text font the video draws
        // with.

        static func draw(_ box: BlinkLayout.Picture.Rectangle, picture: CGImage?, in context: GraphicsContext) {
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

        static func draw(_ text: BlinkLayout.Picture.Text, in context: GraphicsContext) {
            var writing = context
            writing.opacity = text.opacity.value
            writing.concatenate(turning(around: text.center, by: text.rotation))
            // Set at its font's own size, as measured, then drawn as big as its scale: a scaled element's text is
            // spaced as it is unscaled.
            writing.translateBy(x: text.center.x, y: text.center.y)
            writing.scaleBy(x: text.scale, y: text.scale)
            // SwiftUI adds the font's tracking after the last character too, which the line's measure hasn't: its middle
            // is half of that further along.
            let tracking = text.font.tracking * text.font.size.points
            writing.draw(
                SwiftUI.Text(text.string).font(SwiftUI.Font(text.font.coreText)).tracking(tracking)
                    .foregroundStyle(swiftUI(text.color)),
                at: CGPoint(x: tracking / 2, y: 0), anchor: .center)
        }

        /// A shape that's no rounded rectangle.
        static func draw(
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
