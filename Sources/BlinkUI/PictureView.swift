#if canImport(SwiftUI)
    internal import Blink
    internal import BlinkLayout
    internal import SwiftUI

    /// A picture drawn with SwiftUI, on a stage of the view's own. What it takes to draw it, its images, its videos'
    /// frames and what the stage keeps, lasts as long as the picture shows it, and no longer than the view.
    struct PictureView: View, Equatable {
        /// The same picture is the same view: SwiftUI then draws nothing again.
        nonisolated static func == (one: PictureView, other: PictureView) -> Bool { one.picture == other.picture }

        private let picture: BlinkLayout.Picture
        /// Puts the scene's points where they go in the view.
        private let place: (inout GraphicsContext, CGSize) -> Void
        @State private var decoded: Decoded
        @State private var staged: Staged

        init(
            _ picture: BlinkLayout.Picture, ready: [Identity: CGImage] = [:],
            place: @escaping (inout GraphicsContext, CGSize) -> Void
        ) {
            (self.picture, self.place) = (picture, place)
            let decoded = Decoded(ready: ready)
            _decoded = State(initialValue: decoded)
            _staged = State(initialValue: Staged(decoded))
        }

        /// All of the scene, scaled to fit and centred, on its background.
        init(fitting picture: BlinkLayout.Picture, ready: [Identity: CGImage] = [:]) {
            self.init(picture, ready: ready) { context, room in
                let fit = Fit(picture.size, in: room)
                context.translateBy(x: fit.origin.x, y: fit.origin.y)
                context.scaleBy(x: fit.scale, y: fit.scale)
                context.fill(
                    SwiftUI.Path(
                        CGRect(x: 0, y: 0, width: picture.size.width.points, height: picture.size.height.points)),
                    with: .color(BlinkLayout.Picture.swiftUI(picture.background)))
            }
        }

        var body: some View {
            Canvas { context, room in
                place(&context, room)
                staged.draw(picture, in: context)
            }
            .onChange(of: pictures) { decoded.keep(only: picture) }
        }

        /// What in the picture is painted with an image or a video.
        private var pictures: [Identity] {
            var pictures: [Identity] = []
            picture.visit { if case .picture = $0.paint { pictures.append($0.identity) } }
            return pictures
        }
    }

    /// A view's stage, which draws on whatever SwiftUI hands the view to draw on each time. On the main actor, as
    /// SwiftUI is.
    final class Staged {
        private var stage: Stage<ContextOutput>

        init(_ decoded: Decoded) { stage = Stage(ContextOutput(decoded: decoded)) }

        func draw(_ picture: BlinkLayout.Picture, in context: GraphicsContext) {
            withEffect(Showing(), by: &stage) { showing in
                showing.output { $0.context = context }
                showing.show(picture)
                showing.output { $0.context = nil }
            }
        }
    }
#endif
