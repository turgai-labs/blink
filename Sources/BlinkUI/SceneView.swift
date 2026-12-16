#if canImport(SwiftUI)
    @_exported public import Blink
    internal import BlinkCoreText
    internal import BlinkLayout
    public import SwiftUI

    /// A scene drawn live by SwiftUI, sharp at any size: playing in a loop, or held at one frame.
    public struct SceneView: View {
        private enum Showing {
            case playing
            case held(Frame)
        }

        private let composition: Composition
        private let showing: Showing
        private let inputs: Inputs

        /// Plays the scene, looping.
        public init(_ scene: Blink.Scene, inputs: Inputs = .none) {
            (composition, showing, self.inputs) = (Composition(scene, measure: .coreText), .playing, inputs)
        }
        /// Holds the scene at a frame.
        public init(_ scene: Blink.Scene, at frame: Frame, inputs: Inputs = .none) {
            (composition, showing, self.inputs) = (Composition(scene, measure: .coreText), .held(frame), inputs)
        }

        private var scene: Blink.Scene { composition.scene }

        public var body: some View {
            TimelineView(.animation(paused: isHeld)) { timeline in
                Canvas { context, size in picture(at: timeline.date).draw(in: &context, fitting: size) }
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
                    at: Moment(seconds: date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: loop))
                        ?? .start, inputs)
            }
        }
    }

    extension BlinkLayout.Picture {
        /// Draws the picture with SwiftUI, scaled to fit and centred. Text uses the very Core Text font the video draws with.
        func draw(in context: inout GraphicsContext, fitting space: CGSize) {
            let (width, height) = (size.width.points, size.height.points)
            let scale = min(space.width / max(width, 1), space.height / max(height, 1))
            context.translateBy(x: (space.width - width * scale) / 2, y: (space.height - height * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            context.fill(Path(CGRect(x: 0, y: 0, width: width, height: height)), with: .color(Self.swiftUI(background)))
            for item in items {
                switch item {
                case .box(let box): Self.draw(box, in: context)
                case .text(let text): Self.draw(text, in: context)
                }
            }
        }

        private static func draw(_ box: BlinkLayout.Picture.Box, in context: GraphicsContext) {
            let rect = CGRect(
                x: box.center.x - box.size.width.points / 2, y: box.center.y - box.size.height.points / 2,
                width: box.size.width.points, height: box.size.height.points)
            let path = Path(roundedRect: rect, cornerRadius: box.radius.points, style: .circular)
            if let glow = box.glow {
                var light = context
                light.opacity = (glow.opacity * box.opacity).value
                light.drawLayer { layer in
                    layer.addFilter(.blur(radius: glow.radius.points))
                    layer.fill(path, with: .color(swiftUI(glow.color)))
                }
            }
            var shape = context
            shape.opacity = box.opacity.value
            switch box.paint {
            case .fill(let color): shape.fill(path, with: .color(swiftUI(color)))
            case .stroke(let color, let width):
                shape.stroke(path, with: .color(swiftUI(color)), lineWidth: width.points)
            }
        }

        private static func draw(_ text: BlinkLayout.Picture.Text, in context: GraphicsContext) {
            var writing = context
            writing.opacity = text.opacity.value
            writing.draw(
                SwiftUI.Text(text.string).font(SwiftUI.Font(text.font.coreText)).foregroundStyle(swiftUI(text.color)),
                at: CGPoint(x: text.center.x, y: text.center.y), anchor: .center)
        }

        private static func swiftUI(_ color: Blink.Color) -> SwiftUI.Color {
            SwiftUI.Color(.displayP3, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha.value)
        }
    }
#endif
