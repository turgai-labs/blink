import Blink
import BlinkLayout
import Testing

/// An element in a run comes in as the run starts and goes out once it's cut, as its transition says and over the run's
/// animation, as a SwiftUI view does when an animated change inserts and removes it.
struct TransitionTests {
    static func boxes(_ scene: Scene, at moment: Moment) -> [Picture.Rectangle] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).everyItem.compactMap {
            if case .rectangle(let rectangle) = $0 { rectangle } else { nil }
        }
    }

    /// A box at a point of the scene, in a run from 1 to 3 seconds, its transition animated over half a second,
    /// straight.
    static func scene(_ transition: Transition, animated: Bool = true, own: (Painted) -> some Element = { $0 }) -> Scene
    {
        Scene(size: Size(width: 400, height: 300), length: .seconds(4)) {
            let run = Run(from: Cue("in", at: .seconds(1)), until: Cue("out", at: .seconds(3))) {
                own(Rectangle().size(Size(width: 40, height: 20)).fill(.white)).at(Placement.scene(x: 100, y: 100))
                    .transition(transition)
            }
            if animated { run.animation(.linear, over: .seconds(0.5)) } else { run }
        }
    }

    @Test func anElementFadesInAndOut() {
        let scene = Self.scene(.opacity)
        let opacities = [1, 1.25, 2, 3, 3.25, 3.5].map { Self.boxes(scene, at: .seconds($0)).map(\.opacity) }
        #expect(opacities == [[], [0.5], [1], [1], [0.5], []])
    }

    /// `.move(edge:)` moves an element by its own size: a box 20 high comes in from 20 below where it's placed.
    @Test func anElementMovesByItsOwnSize() {
        let scene = Self.scene(.move(edge: .bottom))
        let centers = [1, 1.25, 2, 3.25].map { Self.boxes(scene, at: .seconds($0)).map(\.center) }
        #expect(
            centers == [
                [Point(x: 100, y: 120)], [Point(x: 100, y: 110)], [Point(x: 100, y: 100)], [Point(x: 100, y: 110)],
            ])
    }

    /// `.push(from:)` comes in from one edge and goes out past the opposite one; `.scale` grows and shrinks.
    @Test func aPushGoesOutTheOtherWayAndAScaleGrows() {
        let pushed = Self.scene(.push(from: .trailing))
        #expect(Self.boxes(pushed, at: .seconds(1)).map(\.center) == [Point(x: 140, y: 100)])
        #expect(Self.boxes(pushed, at: .seconds(3.25)).map(\.center) == [Point(x: 80, y: 100)])
        let grown = Self.scene(.scale(0.5))
        #expect(Self.boxes(grown, at: .seconds(1)).map(\.size) == [Size(width: 20, height: 10)])
        #expect(Self.boxes(grown, at: .seconds(2)).map(\.size) == [Size(width: 40, height: 20)])
    }

    /// Without an animation, as in SwiftUI, nothing transitions: the element is just there while the run is.
    @Test func aRunWithoutAnAnimationCuts() {
        let scene = Self.scene(.opacity, animated: false)
        #expect(Self.boxes(scene, at: .seconds(1)).map(\.opacity) == [1])
        #expect(Self.boxes(scene, at: .seconds(2.9)).map(\.opacity) == [1])
        #expect(Self.boxes(scene, at: .seconds(3)).isEmpty)
    }

    /// The element's own opacity is inside its transition, which a modifier given after it carries out.
    @Test func aTransitionWrapsWhatTheElementIs() {
        let scene = Self.scene(.opacity) { $0.opacity(0.5).padding(4) }
        #expect(Self.boxes(scene, at: .seconds(1.25)).map(\.opacity) == [0.25])
        #expect(Self.boxes(scene, at: .seconds(2)).map(\.center) == [Point(x: 100, y: 100)])
    }

    /// What doesn't go out is gone at the cut, whether or not something beside it stays to.
    @Test func whatDoesNotGoOutIsCut() {
        // Seen through, as what's all under something solid isn't in the picture at all.
        let seen = Color.white.with(alpha: 0.5)
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(4)) {
            Run(from: Cue("in", at: .seconds(1)), until: Cue("out", at: .seconds(3))) {
                Rectangle().size(Size(width: 10, height: 10)).fill(seen)
                Rectangle().size(Size(width: 20, height: 20)).fill(seen).transition(.opacity)
                Rectangle().size(Size(width: 30, height: 30)).fill(seen)
                    .transition(.asymmetric(insertion: .opacity, removal: .identity))
            }
            .animation(.linear, over: .seconds(0.5))
        }
        #expect(Self.boxes(scene, at: .seconds(2)).count == 3)
        #expect(Self.boxes(scene, at: .seconds(3.1)).map(\.size) == [Size(width: 20, height: 20)])
    }
}

/// A transition by a set distance, and a run whose elements go out another way than they come in.
struct TransitionLengthTests {
    /// `.offset` comes in from so far off its place, whatever its size: `.move` would go by the box's own 20.
    @Test func anElementComesFromASetDistance() {
        let scene = TransitionTests.scene(.offset(y: 8))
        let centers = [1, 1.25, 2, 3.25].map { TransitionTests.boxes(scene, at: .seconds($0)).map(\.center) }
        #expect(
            centers == [
                [Point(x: 100, y: 108)], [Point(x: 100, y: 104)], [Point(x: 100, y: 100)], [Point(x: 100, y: 104)],
            ])
    }

    @Test func aSetDistanceAndAnEdgeAreBothGone() {
        let scene = TransitionTests.scene(.offset(x: 6).combined(with: .move(edge: .bottom)).combined(with: .opacity))
        let first = TransitionTests.boxes(scene, at: .seconds(1.25))
        #expect(first.map(\.center) == [Point(x: 103, y: 110)])
        #expect(first.map(\.opacity) == [0.5])
    }

    /// In over a quarter of a second, out over a whole one: it's there a second longer than its run.
    @Test func elementsGoOutAnotherWayThanTheyComeIn() {
        let scene = Scene(size: Size(width: 400, height: 300), length: .seconds(6)) {
            Run(from: Cue("in", at: .seconds(1)), until: Cue("out", at: .seconds(3))) {
                Rectangle().size(Size(width: 40, height: 20)).fill(.white).at(Placement.scene(x: 100, y: 100))
                    .transition(.opacity)
            }
            .animation(insertion: .linear, over: .milliseconds(250), removal: .linear, over: .seconds(1))
        }
        let opacities = [1, 1.125, 1.25, 3, 3.5, 3.75, 4].map {
            TransitionTests.boxes(scene, at: .seconds($0)).map(\.opacity)
        }
        #expect(opacities == [[], [0.5], [1], [1], [0.5], [0.25], []])
    }
}

/// A run is a time and not a space: what it holds is where it would be with no run around it, however what holds the
/// run lines things up.
struct RunPlacesNothingTests {
    static func center(_ alignment: Anchor, inRuns runs: Int, framed: Bool = false) -> [Point] {
        let box = Rectangle().size(Size(width: 20, height: 20)).fill(.white)
        @ElementBuilder func held(_ runs: Int) -> Elements {
            switch runs {
            case 0: box
            case 1: Run(from: Moment.start) { box }
            default: Run(from: Moment.start) { Run(from: Moment.start) { box } }
            }
        }
        let scene = Scene(size: Size(width: 400, height: 200), length: .seconds(1)) {
            if framed {
                held(runs).frame(width: 400, height: 200, alignment: alignment)
            } else {
                Stack(.layered(alignment: alignment)) {
                    Rectangle().size(Size(width: 400, height: 200)).fill(.black)
                    held(runs)
                }
            }
        }
        return TransitionTests.boxes(scene, at: .start).filter { $0.size.width.points < 400 }.map(\.center)
    }

    @Test(arguments: [Anchor.topLeading, .center, .bottomTrailing, .top])
    func whatARunHoldsIsWhereItWouldBeWithoutIt(_ alignment: Anchor) {
        let direct = Self.center(alignment, inRuns: 0)
        #expect(Self.center(alignment, inRuns: 1) == direct)
        #expect(Self.center(alignment, inRuns: 2) == direct)
        #expect(direct == [Point(x: 10 + 380 * alignment.x, y: 10 + 180 * alignment.y)])
    }

    @Test func whatARunHoldsInAFrameIsLinedUpAsTheFrameSays() {
        #expect(Self.center(.bottomTrailing, inRuns: 1, framed: true) == [Point(x: 390, y: 190)])
    }
}
