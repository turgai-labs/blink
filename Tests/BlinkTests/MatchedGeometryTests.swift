import Blink
import BlinkLayout
import Testing

/// Elements of one id in one namespace take each other's frames as one run gives way to another, as SwiftUI's
/// `matchedGeometryEffect` has them.
struct MatchedGeometryTests {
    static var hero: Namespace { Namespace("hero") }
    static var small: Box { Box(size: Size(width: 40, height: 20)).fill(.white) }
    static var large: Box { Box(size: Size(width: 200, height: 100)).fill(.white) }

    /// One thing until a second in, another from then, each change straight and a second long.
    static func scene(
        @ElementBuilder _ before: () -> Elements, @ElementBuilder then after: () -> Elements
    ) -> Scene {
        let change = Cue("change", at: .seconds(1))
        return Scene(size: Size(width: 800, height: 600), length: .seconds(4)) {
            Run(from: Cue("start", at: .start), until: change) { before() }.animation(.linear, over: .seconds(1))
            Run(from: change) { after() }.animation(.linear, over: .seconds(1))
        }
    }
    static func boxes(_ scene: Scene, at seconds: Double) -> [Picture.Box] {
        TransitionTests.boxes(scene, at: .seconds(seconds))
    }

    @Test func aBoxStartsInTheOthersFrameAndEndsInItsOwn() {
        let scene = Self.scene {
            Self.small.at(Placement.scene(x: 100, y: 100)).matchedGeometryEffect(id: "card", in: Self.hero)
        } then: {
            Self.large.at(Placement.scene(x: 500, y: 300)).matchedGeometryEffect(id: "card", in: Self.hero)
        }
        // One box at every moment: the first is gone as the second takes its place.
        let frames = [0.5, 1, 1.5, 2, 3].map { Self.boxes(scene, at: $0) }
        #expect(
            frames.map { $0.map(\.center) } == [
                [Point(x: 100, y: 100)], [Point(x: 100, y: 100)], [Point(x: 300, y: 200)], [Point(x: 500, y: 300)],
                [Point(x: 500, y: 300)],
            ])
        #expect(
            frames.map { $0.map(\.size) } == [
                [Size(width: 40, height: 20)], [Size(width: 40, height: 20)], [Size(width: 120, height: 60)],
                [Size(width: 200, height: 100)], [Size(width: 200, height: 100)],
            ])
    }

    /// With a transition the first goes to the second's frame as it fades, the two together all the way.
    @Test func whatGoesOutGoesToTheOthersFrame() {
        let scene = Self.scene {
            Self.small.at(Placement.scene(x: 100, y: 100)).matchedGeometryEffect(id: "card", in: Self.hero)
                .transition(.opacity)
        } then: {
            Self.large.at(Placement.scene(x: 500, y: 300)).matchedGeometryEffect(id: "card", in: Self.hero)
                .transition(.opacity)
        }
        let halfway = Self.boxes(scene, at: 1.5)
        #expect(halfway.map(\.center) == [Point(x: 300, y: 200), Point(x: 300, y: 200)])
        #expect(halfway.map(\.size) == [Size(width: 120, height: 60), Size(width: 120, height: 60)])
        #expect(halfway.map(\.opacity) == [0.5, 0.5])
    }

    /// The frame is the one seen in the scene, whatever holds either: here a stack scaled twice, and a stack's slot.
    @Test func framesAreMatchedAcrossWhatHoldsThem() {
        let scene = Self.scene {
            Stack(.horizontal) {
                Self.small
                Self.small.matchedGeometryEffect(id: "card", in: Self.hero)
            }
            .scale(2).at(Placement.scene(x: 200, y: 100))
        } then: {
            Stack(.vertical) {
                Self.large.matchedGeometryEffect(id: "card", in: Self.hero)
                Self.large
            }
            .scale(0.5).at(Placement.scene(x: 500, y: 300))
        }
        let before = Self.boxes(scene, at: 0.5)[1]
        let after = Self.boxes(scene, at: 1)
        #expect(after[0].center == before.center && after[0].size == before.size)
        // What's beside it in the stack stays where it was laid out.
        #expect(after[1] == Self.boxes(scene, at: 3)[1])
    }

    /// Text, as big as what it says, is scaled to fit the other's frame, keeping its proportions and its font: 50 by 20
    /// in a frame 100 by 10 is half as big.
    @Test func textFitsTheOthersFrame() {
        let scene = Self.scene {
            Box(size: Size(width: 100, height: 10)).fill(.white).at(Placement.scene(x: 100, y: 100))
                .matchedGeometryEffect(id: "title", in: Self.hero)
        } then: {
            Text("glass").font(.system(size: 40)).at(Placement.scene(x: 500, y: 300))
                .matchedGeometryEffect(id: "title", in: Self.hero)
        }
        let texts = [1.0, 1.5, 2].flatMap { moment in
            Composition(scene, measure: CompositionTests.measure).picture(at: .seconds(moment)).everyItem.compactMap {
                if case .text(let text) = $0 { text } else { nil }
            }
        }
        #expect(texts.map(\.scale) == [0.5, 0.75, 1])
        #expect(texts.map(\.font.size.points) == [40, 40, 40])
    }

    @Test func onlyWhatIsAskedForIsMatched() {
        func halfway(_ properties: MatchedGeometryProperties) -> Picture.Box? {
            let scene = Self.scene {
                Self.small.at(Placement.scene(x: 100, y: 100)).matchedGeometryEffect(id: "card", in: Self.hero)
            } then: {
                Self.large.at(Placement.scene(x: 500, y: 300))
                    .matchedGeometryEffect(id: "card", in: Self.hero, properties: properties)
            }
            return Self.boxes(scene, at: 1.5).first
        }
        #expect(halfway(.position)?.center == Point(x: 300, y: 200))
        #expect(halfway(.position)?.size == Size(width: 200, height: 100))
        #expect(halfway(.size)?.center == Point(x: 500, y: 300))
        #expect(halfway(.size)?.size == Size(width: 120, height: 60))
    }

    /// Another id, or the same in another namespace, is another thing.
    @Test func onlyTheSameIdInTheSameNamespaceMatches() {
        for (id, space) in [("other", Self.hero), ("card", Namespace("elsewhere"))] {
            let scene = Self.scene {
                Self.small.at(Placement.scene(x: 100, y: 100)).matchedGeometryEffect(id: "card", in: Self.hero)
            } then: {
                Self.large.at(Placement.scene(x: 500, y: 300)).matchedGeometryEffect(id: id, in: space)
            }
            #expect(Self.boxes(scene, at: 1).map(\.center) == [Point(x: 500, y: 300)])
        }
    }

    /// Between things that hold still, a match is tracks, which SVG writes as they are.
    @Test func aMatchStaysTracks() throws {
        let scene = Self.scene {
            Self.small.at(Placement.scene(x: 100, y: 100)).matchedGeometryEffect(id: "card", in: Self.hero)
        } then: {
            Self.large.at(Placement.scene(x: 500, y: 300)).matchedGeometryEffect(id: "card", in: Self.hero)
        }
        let run = try #require(Composition(scene, measure: CompositionTests.measure).layers.last)
        let box = try #require(run.sublayers.first)
        guard case .own(.track) = box.position, case .track = box.size else {
            Issue.record("sampled")
            return
        }
    }
}
