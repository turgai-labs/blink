import Blink
import BlinkLayout
import Testing

/// Elements of one id in one namespace take each other's frames as one run gives way to another, as SwiftUI's
/// `matchedGeometryEffect` has them.
struct MatchedGeometryTests {
    static var hero: Namespace { Namespace("hero") }
    static var small: Painted { Rectangle().size(Size(width: 40, height: 20)).fill(.white) }
    static var large: Painted { Rectangle().size(Size(width: 200, height: 100)).fill(.white) }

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
    static func boxes(_ scene: Scene, at seconds: Double) -> [Picture.Rectangle] {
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
            Rectangle().size(Size(width: 100, height: 10)).fill(.white).at(Placement.scene(x: 100, y: 100))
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
        func halfway(_ properties: MatchedGeometryProperties) -> Picture.Rectangle? {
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

    /// Corners go with the frame, from the other's radius to its own: no jump as one takes the other's place.
    @Test func cornersAreMatched() {
        let scene = Self.scene {
            RoundedRectangle(cornerRadius: 10).size(Size(width: 40, height: 20)).fill(.white)
                .at(Placement.scene(x: 100, y: 100)).matchedGeometryEffect(id: "card", in: Self.hero)
        } then: {
            RoundedRectangle(cornerRadius: 30).size(Size(width: 200, height: 100)).fill(.white)
                .at(Placement.scene(x: 500, y: 300)).matchedGeometryEffect(id: "card", in: Self.hero)
        }
        #expect([0.5, 1, 1.5, 2].map { Self.boxes(scene, at: $0).map(\.radius) } == [[10], [10], [20], [30]])
    }

    /// A circle becomes a card in another place: as wide and tall as the frame on the way, not scaled to fit it.
    @Test func aCircleBecomesACard() {
        let scene = Self.scene {
            Circle().fill(.white).frame(width: 40, height: 40).at(Placement.scene(x: 100, y: 100))
                .matchedGeometryEffect(id: "card", in: Self.hero)
        } then: {
            RoundedRectangle(cornerRadius: 10).fill(.white).frame(width: 200, height: 100)
                .at(Placement.scene(x: 500, y: 300)).matchedGeometryEffect(id: "card", in: Self.hero)
        }
        let frames = [0.5, 1, 2].compactMap { Self.boxes(scene, at: $0).first }
        #expect(frames.map(\.center) == [Point(x: 100, y: 100), Point(x: 100, y: 100), Point(x: 500, y: 300)])
        #expect(
            frames.map(\.size) == [
                Size(width: 40, height: 40), Size(width: 40, height: 40), Size(width: 200, height: 100),
            ])
        #expect(frames.map(\.radius) == [20, 20, 10])
        #expect(Self.boxes(scene, at: 1.5).first?.center == Point(x: 300, y: 200))
    }

    /// A path too: a star starts as the star it was, in the other's frame, and is a circle at the end.
    @Test func aStarBecomesACircle() {
        let scene = Self.scene {
            ShapeTests.star.fill(.white).frame(width: 50, height: 50).at(Placement.scene(x: 100, y: 100))
                .matchedGeometryEffect(id: "icon", in: Self.hero)
        } then: {
            Circle().fill(.white).frame(width: 100, height: 100).at(Placement.scene(x: 500, y: 300))
                .matchedGeometryEffect(id: "icon", in: Self.hero)
        }
        let paths = [0.5, 1, 1.5, 2].map { ShapeTests.drawn(scene, at: .seconds($0)) }.map {
            if case .path(let painted) = $0 { painted.path } else { nil as Layer.Path? }
        }
        #expect(paths[0] != nil && paths[0] == paths[1])
        #expect(paths[2] != nil && paths[2] != paths[1])
        #expect(paths[3] == nil && Self.boxes(scene, at: 2).first?.radius == 50)
    }

    /// Corners look the same in the scene, however each is scaled: 10 in one twice as big is 20 there.
    @Test func cornersAreMatchedAsTheScenesOwn() {
        let scene = Self.scene {
            RoundedRectangle(cornerRadius: 10).size(Size(width: 40, height: 40)).fill(.white)
                .matchedGeometryEffect(id: "card", in: Self.hero).scale(2).at(Placement.scene(x: 100, y: 100))
        } then: {
            RoundedRectangle(cornerRadius: 30).size(Size(width: 200, height: 100)).fill(.white)
                .matchedGeometryEffect(id: "card", in: Self.hero).scale(0.5).at(Placement.scene(x: 500, y: 300))
        }
        let (before, after) = (Self.boxes(scene, at: 0.5).first, Self.boxes(scene, at: 1).first)
        #expect(before?.radius == 20)
        #expect(after?.radius == 20)
        #expect(before?.size == after?.size)
    }

    /// Its colour only when asked for.
    @Test func coloursAreMatchedWhenAskedFor() {
        func starting(_ properties: MatchedGeometryProperties) -> Picture.Paint? {
            let scene = Self.scene {
                Rectangle().size(Size(width: 40, height: 20)).fill(.black).at(Placement.scene(x: 100, y: 100))
                    .matchedGeometryEffect(id: "card", in: Self.hero)
            } then: {
                Self.large.at(Placement.scene(x: 500, y: 300))
                    .matchedGeometryEffect(id: "card", in: Self.hero, properties: properties)
            }
            return Self.boxes(scene, at: 1).first?.paint
        }
        #expect(starting(.geometry) == .color(.white))
        #expect(starting([.geometry, .color]) == .color(.black))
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
        guard case .group(let held) = run.content, let box = held.first else {
            Issue.record("holds nothing")
            return
        }
        guard case .track = box.position.resolved(on: .scene, inputs: .none).animation, case .track = box.size
        else {
            Issue.record("sampled")
            return
        }
    }
}

/// Scenes in a group are runs too: what has the same id in a scene and the next is carried from one to the other, over
/// the transition the next comes in with.
struct MatchedAcrossScenesTests {
    static var hero: Namespace { Namespace("hero") }
    static func scene(_ size: Size, at point: Point, seconds: Int) -> Scene {
        Scene(size: Size(width: 800, height: 600), length: .seconds(seconds)) {
            Rectangle().size(size).fill(.white).at(Placement.scene(x: point.x, y: point.y))
                .matchedGeometryEffect(id: "card", in: Self.hero)
        }
    }
    /// A small box for two seconds, then a large one that fades in over the first's last second.
    static func group(_ transition: Transition? = .opacity) -> Scene {
        SceneGroup(size: Size(width: 800, height: 600)) {
            Self.scene(Size(width: 40, height: 20), at: Point(x: 100, y: 100), seconds: 2)
            let next = Self.scene(Size(width: 200, height: 100), at: Point(x: 500, y: 300), seconds: 3)
            if let transition { next.transition(transition, over: .seconds(1), .linear) } else { next }
        }
        .scene
    }
    /// The white boxes, and not the scenes' own black grounds.
    static func cards(_ scene: Scene, at seconds: Double) -> [Picture.Rectangle] {
        TransitionTests.boxes(scene, at: .seconds(seconds)).filter { $0.size.width.points < 800 }
    }

    @Test func whatIsMatchedIsCarriedFromASceneToTheNext() {
        let group = Self.group()
        #expect(Self.cards(group, at: 0.5).map(\.center) == [Point(x: 100, y: 100)])
        #expect(Self.cards(group, at: 0.5).map(\.size) == [Size(width: 40, height: 20)])
        // Halfway through the change, both are halfway between their frames, one fading out as the other fades in.
        let halfway = Self.cards(group, at: 1.5)
        #expect(halfway.map(\.center) == [Point(x: 300, y: 200), Point(x: 300, y: 200)])
        #expect(halfway.map(\.size) == [Size(width: 120, height: 60), Size(width: 120, height: 60)])
        #expect(halfway.map(\.opacity) == [0.5, 0.5])
        #expect(Self.cards(group, at: 2).map(\.center) == [Point(x: 500, y: 300)])
        #expect(Self.cards(group, at: 3).map(\.size) == [Size(width: 200, height: 100)])
    }

    /// A scene that cuts in takes no time to come: what's matched is in its own frame at once.
    @Test func aSceneThatCutsInCarriesNothing() {
        let group = Self.group(nil)
        #expect(Self.cards(group, at: 1.9).map(\.center) == [Point(x: 100, y: 100)])
        #expect(Self.cards(group, at: 2).map(\.center) == [Point(x: 500, y: 300)])
    }
}
