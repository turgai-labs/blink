import Blink
@_spi(Reading) import BlinkLayout
import Testing

/// An element drawn as one picture is one thing in a picture: what it holds as it is by itself, and how opaque the whole
/// of it is, apart.
struct WholeTests {
    static func scene(@ElementBuilder _ elements: () -> Elements) -> Scene {
        Scene(size: Size(width: 400, height: 300), length: .seconds(2), elements)
    }
    static func items(_ scene: Scene, at moment: Moment = .start) -> [Picture.Item] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.all
    }

    @Test func whatIsOnePictureHoldsItsThingsAsOpaqueAsTheyAre() throws {
        let scene = Self.scene {
            Ground(size: Size(width: 400, height: 300)) {
                Rectangle().size(Size(width: 100, height: 100)).fill(.white).at(Point(x: 150, y: 150))
                Rectangle().size(Size(width: 100, height: 100)).fill(.white).opacity(0.8).at(Point(x: 200, y: 150))
            }
            .compositingGroup().opacity(Track<Opacity>(0.5).linear(to: 1, over: .seconds(1)))
        }
        let items = Self.items(scene)
        guard case .filtered(let whole) = try #require(items.first), items.count == 1 else {
            Issue.record("it isn't one thing: \(items)")
            return
        }
        #expect(whole.filter == .whole)
        #expect(whole.opacity == 0.5)
        // In the whole each is as opaque as it is by itself; faded each by itself, as the whole is too.
        func opacities(_ items: Picture.Items) -> [Opacity] {
            items.all.compactMap { if case .rectangle(let box) = $0 { box.opacity } else { nil } }
        }
        #expect(opacities(whole.shape) == [1, 0.8])
        #expect(opacities(whole.items) == [0.5, 0.4])
        // Fully opaque, it's still one picture.
        guard case .filtered(let later) = try #require(Self.items(scene, at: .seconds(1)).first) else {
            Issue.record("it's no longer one thing")
            return
        }
        #expect(later.opacity == 1)
    }

    /// Given before the opacity, it's the opacity that's on the whole; an opacity before it is each thing's own.
    @Test func anOpacityBeforeItIsEachThingsOwn() throws {
        let scene = Self.scene {
            Ground(size: Size(width: 400, height: 300)) {
                Rectangle().size(Size(width: 100, height: 100)).fill(.white).at(Point(x: 150, y: 150))
            }
            .opacity(0.5).compositingGroup()
        }
        guard case .filtered(let whole) = try #require(Self.items(scene).first) else {
            Issue.record("it isn't one thing")
            return
        }
        #expect(whole.opacity == 1)
        let inside = whole.shape.all.compactMap { if case .rectangle(let box) = $0 { box.opacity } else { nil } }
        #expect(inside == [0.5])
    }
}
