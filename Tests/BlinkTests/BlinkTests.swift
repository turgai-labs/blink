import Blink
import BlinkLayout
import Testing

struct TrackTests {
    let track = Track<Double>(0).hold(for: 1).linear(to: 10, over: 2).spring(to: 20, over: 1)

    @Test func holdsThenMoves() {
        #expect(track.value(at: 0.5) == 0)
        #expect(track.value(at: 2) == 5)
        #expect(track.value(at: 3) == 10)
    }

    @Test func endsAtItsLastValue() {
        #expect(track.value(at: 4) == 20)
        #expect(track.value(at: 99) == 20)
    }

    @Test func holdsUntilACue() {
        let late = Track<Double>(1).hold(until: Cue("go", at: 5)).linear(to: 2, over: 1)
        #expect(late.value(at: 4.9) == 1)
        #expect(late.value(at: 5.5) == 1.5)
    }

    @Test func aBentMoveGoesThroughTheMiddleOfItsCurve() {
        let arc = Track(Point(0, 0)).move(to: Point(100, 0), through: Point(50, 100), over: 1)
        // A quadratic Bézier is halfway between the middle of its two legs at its middle: (50, 50) here.
        #expect(arc.value(at: 0.5) == Point(50, 50))
        #expect(arc.value(at: 1) == Point(100, 0))
    }

    @Test func aSmoothCourseHitsEachStop() {
        let course = Track<Double>(0).smooth(through: [.init(10, after: 1), .init(4, after: 2), .init(8, after: 1)])
        #expect(course.value(at: 1) == 10)
        #expect(course.value(at: 3) == 4)
        #expect(course.value(at: 4) == 8)
    }

    @Test func speedCarriesAcrossASmoothCoursesStops() {
        let course = Track<Double>(0).smooth(through: [.init(10, after: 1), .init(4, after: 2), .init(8, after: 1)])
        let (h, joint) = (0.0001, 1.0)
        func speed(_ from: Double, _ to: Double) -> Double {
            (course.value(at: Moment(seconds: to) ?? .start) - course.value(at: Moment(seconds: from) ?? .start))
                / (to - from)
        }
        // The same speed arriving at the stop as leaving it: no corner.
        #expect(abs(speed(joint - h, joint) - speed(joint, joint + h)) < 0.01)
        // A straight chain of moves turns a corner there instead.
        let chain = Track<Double>(0).linear(to: 10, over: 1).linear(to: 4, over: 2)
        let arriving = (chain.value(at: 1) - chain.value(at: Moment(seconds: 1 - h) ?? .start)) / h
        let leaving = (chain.value(at: Moment(seconds: 1 + h) ?? .start) - chain.value(at: 1)) / h
        #expect(abs(arriving - leaving) > 1)
    }

    @Test func springsOvershootThenSettle() {
        let values = (0...100).map { track.value(at: Moment(seconds: 3 + Double($0) / 100) ?? .start) }
        #expect(values.contains { $0 > 20 })
        #expect(values.last == 20)
    }
}

/// Laying scenes out, with text 10 points wide a character and 20 high, so every place can be worked out by hand.
struct CompositionTests {
    /// Lines break at each `\n` and wrap between words to the width given.
    static var measure: Measure {
        Measure { string, _, width in
            string.split(separator: "\n", omittingEmptySubsequences: false).flatMap { paragraph in
                let words = paragraph.split(separator: " ").map(String.init)
                let lines = words.reduce(into: [String]()) { lines, word in
                    if let last = lines.last, let width, Double(last.count + 1 + word.count) * 10 <= width.points {
                        lines[lines.count - 1] = last + " " + word
                    } else {
                        lines.append(word)
                    }
                }
                return (lines.isEmpty ? [""] : lines).map {
                    Measure.Line($0, size: Size(Distance(clamping: Double($0.count) * 10), 20))
                }
            }
        }
    }

    func items(_ scene: Scene, at moment: Moment = .start) -> [Picture.Item] {
        Composition(scene, measure: Self.measure).picture(at: moment).items
    }
    func boxes(_ scene: Scene, at moment: Moment = .start) -> [Picture.Box] {
        items(scene, at: moment).compactMap { if case .box(let box) = $0 { box } else { nil } }
    }
    func texts(_ scene: Scene, at moment: Moment = .start) -> [Picture.Text] {
        items(scene, at: moment).compactMap { if case .text(let text) = $0 { text } else { nil } }
    }

    @Test func aStackPlacesItsElementsSideBySideSpacedApartInTheMiddleOfTheScene() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Stack(.horizontal, spacing: 10) {
                Text("ab")
                Text("abcd")
            }
        }
        // The stack is 20 + 10 + 40 = 70 wide, from 465 to 535.
        #expect(texts(scene).map(\.center) == [Point(475, 250), Point(515, 250)])
        #expect(texts(scene).map(\.identity.description) == ["stack-0 › text-0 › line-0", "stack-0 › text-1 › line-0"])
    }

    @Test func aVerticalStackLinesItsElementsUpByItsAlignment() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Stack(.vertical(alignment: .leading), spacing: 10) {
                Text("ab")
                Text("abcd")
            }
        }
        // The stack is 40 wide and 20 + 10 + 20 = 50 high, from (480, 225); both lines start at its leading edge.
        #expect(texts(scene).map(\.center) == [Point(490, 235), Point(500, 265)])
    }

    @Test func aGroupIsLaidOutAsWhatItHoldsAndGivesEachOfThemWhatItsGiven() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Stack(.horizontal, spacing: 10) {
                Group {
                    Text("ab")
                    Text("abcd")
                }
                .opacity(0.5)
            }
        }
        // As if the group weren't there: two texts in the stack, each faded.
        #expect(texts(scene).map(\.center) == [Point(475, 250), Point(515, 250)])
        #expect(texts(scene).map(\.opacity) == [0.5, 0.5])
        #expect(texts(scene).map(\.identity.description) == ["stack-0 › text-0 › line-0", "stack-0 › text-1 › line-0"])
    }

    @Test func aLayeredStackPlacesWhatItHoldsByItsAlignment() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Stack(.layered(alignment: .topLeading)) {
                Box(size: Size(100, 50))
                Text("ab")
            }
        }
        // As big as its box, from (450, 225); the text at its top leading corner.
        #expect(texts(scene).map(\.center) == [Point(460, 235)])
    }

    @Test func aBackgroundFillsTheFrameItsPaddingMakes() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Text("ab").padding(5).background(Box().fill(.white))
        }
        #expect(boxes(scene).map(\.size) == [Size(30, 30)])
        #expect(boxes(scene).map(\.center) == [Point(500, 250)])
        #expect(texts(scene).map(\.center) == [Point(500, 250)])
    }

    @Test func aModifierAppliesToWhatComesBeforeIt() {
        let faded = Scene(size: Size(1000, 500), length: 1) {
            Text("ab").opacity(0.5).padding(5).background(Box())
        }
        #expect(boxes(faded).map(\.opacity) == [1])
        #expect(texts(faded).map(\.opacity) == [0.5])

        let all = Scene(size: Size(1000, 500), length: 1) {
            Text("ab").padding(5).background(Box()).opacity(0.5)
        }
        #expect(boxes(all).map(\.opacity) == [0.5])
        #expect(texts(all).map(\.opacity) == [0.5])

        let twice = Scene(size: Size(1000, 500), length: 1) {
            Text("ab").padding(5).padding(5).background(Box())
        }
        #expect(boxes(twice).map(\.size) == [Size(40, 40)])
    }

    @Test func anElementGoesWhereAnotherIsFromItsPlaceInAStackAlongATrack() {
        let scene = Scene(size: Size(1000, 500), length: 2) {
            Box(size: Size(10, 10)).at(Point(100, 100)).named("target")
            Stack(.horizontal) {
                Text("ab")
                    .at(Track(Placement.inLayout).hold(for: 1).linear(to: .place(of: "target"), over: 1))
            }
            .at(Point(500, 250))
        }
        #expect(texts(scene, at: 0).map(\.center) == [Point(500, 250)])
        #expect(texts(scene, at: 1.5).map(\.center) == [Point(300, 175)])
        #expect(texts(scene, at: 2).map(\.center) == [Point(100, 100)])

        // Nothing between them moves, so the course stays a track, which the web draws exactly.
        let stack = Composition(scene, measure: Self.measure).layers[1]
        guard case .group(let held) = stack.content, case .track = held[0].position else {
            Issue.record("the text's course isn't a track")
            return
        }
    }

    @Test func anElementFollowsAnotherThroughAMovingParent() {
        let scene = Scene(size: Size(1000, 500), length: 2) {
            Box(size: Size(10, 10)).at(Point(100, 100)).named("target")
            // The second placement wraps the text in a parent that moves, as SwiftUI's modifiers wrap.
            Text("ab")
                .at(.place(of: "target"))
                .at(Track(Point(500, 250)).linear(to: Point(700, 250), over: 2))
        }
        // The parent moves under the text, yet the text stays on the target.
        #expect(texts(scene, at: 0).map(\.center) == [Point(100, 100)])
        #expect(texts(scene, at: 1).map(\.center) == [Point(100, 100)])
    }

    @Test func aRunShowsFromItsStartUntilItsCutOnItsOwnTime() {
        let scene = Scene(length: 4) {
            Run(from: 1, end: .after(2)) {
                Box().size(Track(Size.zero).linear(to: Size(10, 10), over: 1))
            }
        }
        #expect(boxes(scene, at: 0.5).isEmpty)
        #expect(boxes(scene, at: 1.5).map(\.size) == [Size(5, 5)])
        #expect(boxes(scene, at: 3.5).isEmpty)
    }

    @Test func aLayeredStackMovesAndScalesWhatItHoldsAsOne() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Stack(.layered) {
                Box(size: Size(10, 20)).radius(4).at(Point(5, 0))
            }
            .at(Point(100, 100))
            .scale(2)
        }
        let box = boxes(scene).first
        // The stack is as big as its box, 10 by 20, with its top left at (95, 90) before scaling around its middle.
        #expect(box?.center == Point(100, 80))
        #expect(box?.size == Size(20, 40))
        #expect(box?.radius == 8)
    }

    @Test func aFrameHasItsOwnSizeAndPlacesWhatItHoldsByItsAlignment() {
        let centred = Scene(size: Size(1000, 500), length: 1) {
            Text("ab").frame(width: 100, height: 50).background(Box())
        }
        #expect(boxes(centred).map(\.size) == [Size(100, 50)])
        #expect(texts(centred).map(\.center) == [Point(500, 250)])

        // The frame runs from 450 to 550 across; the 20-wide text sits at its leading edge.
        let leading = Scene(size: Size(1000, 500), length: 1) {
            Text("ab").frame(width: 100, height: 50, alignment: .leading)
        }
        #expect(texts(leading).map(\.center) == [Point(460, 250)])
    }

    @Test func textWrapsToTheWidthItsOffered() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Text("aa bb cc").frame(width: 50)
        }
        // "aa bb" fills the 50 points; "cc" wraps. The text is 50 by 40, from (475, 230).
        #expect(texts(scene).map(\.string) == ["aa bb", "cc"])
        #expect(texts(scene).map(\.center) == [Point(500, 240), Point(485, 260)])
    }

    @Test func linesBreakAtNewlinesAndLineUpByTheTextsAlignment() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Text("abcd\nab").multilineTextAlignment(.center).lineSpacing(10)
        }
        // 40 wide and 20 + 10 + 20 = 50 high, from (480, 225); both lines centred across it.
        #expect(texts(scene).map(\.center) == [Point(500, 235), Point(500, 265)])
    }

    @Test func paddingOffersWhatItHoldsTheRoomInsideIt() {
        let scene = Scene(size: Size(1000, 500), length: 1) {
            Text("aa bb cc").padding(5).frame(width: 60).background(Box())
        }
        // The text is offered 60 less 10 of padding, so it wraps as at 50.
        #expect(texts(scene).map(\.string) == ["aa bb", "cc"])
        #expect(boxes(scene).map(\.size) == [Size(60, 50)])
    }

    @Test func textTakesTheFontAroundItAndAFontOfItsOwnWins() {
        let scene = Scene(length: 1) {
            Stack(.vertical) {
                Text("a")
                Text("b").font(.system(size: 30))
            }
            .font(.system(size: 20, weight: .bold))
            Text("c")
        }
        #expect(texts(scene).map(\.font) == [.system(size: 20, weight: .bold), .system(size: 30), .system(size: 17)])
    }

    @Test func theClosestFontWinsAndAWeightChangesOnlyTheWeight() {
        let scene = Scene(length: 1) {
            Group { Text("a") }.font(.system(size: 10)).font(.system(size: 30))
            Group { Text("b") }.font(.system(size: 20)).fontWeight(.bold)
        }
        #expect(texts(scene).map(\.font) == [.system(size: 10), .system(size: 20, weight: .bold)])
    }

    @Test func aBoxFillsTheFrameItsIn() {
        let scene = Scene(size: Size(1000, 500), length: 1) { Box().frame(width: 30, height: 20) }
        #expect(boxes(scene).map(\.size) == [Size(30, 20)])
    }

    struct Chip: Element {
        let word: String
        var body: some Element { Text(word).padding(5) }
    }

    @Test func aPartIsKnownByItsTypeAndPlace() {
        let scene = Scene(length: 1) {
            Chip(word: "a")
            Chip(word: "b")
        }
        // Padding makes the text a group: what it is sits inside it, and each line inside that.
        #expect(
            texts(scene).map(\.identity.description) == [
                "Chip-0 › text-0 › content › line-0", "Chip-1 › text-0 › content › line-0",
            ])
    }

    @Test func aRadiusNeverPassesHalfTheShorterSide() {
        let scene = Scene(length: 1) { Box(size: Size(100, 20)).radius(50) }
        #expect(boxes(scene).first?.radius == 10)
    }
}

struct SceneGroupTests {
    func boxes(_ scene: Scene, at moment: Moment) -> [Picture.Box] {
        Composition(scene, measure: CompositionTests.measure).picture(at: moment).items.compactMap {
            if case .box(let box) = $0 { box } else { nil }
        }
    }
    /// A scene with one 10-point box at a point, on a background of its own.
    func scene(_ length: Length, size: Size = Size(1000, 500), at point: Point = Point(100, 100)) -> Scene {
        Scene(size: size, length: length, background: .white) { Box(size: Size(10, 10)).at(point) }
    }

    @Test func scenesFollowEachOtherOverlappingByTheirTransitions() {
        let group = SceneGroup(size: Size(1000, 500)) {
            scene(4)
            scene(6).transition(.opacity, over: 1)
            scene(3)
        }
        #expect(group.scene.length == 12)
        // Each scene is its background and its box: one scene before the dissolve, two during it.
        #expect(boxes(group.scene, at: 2).count == 2)
        #expect(boxes(group.scene, at: 3.5).count == 4)
        #expect(boxes(group.scene, at: 10).count == 2)
    }

    @Test func aDissolveFadesTheSceneComingInOverTheOneGoingOut() {
        let group = SceneGroup(size: Size(1000, 500)) {
            scene(4)
            scene(6).transition(.opacity, over: 1, .linear)
        }
        let opacities = boxes(group.scene, at: 3.5).map(\.opacity)
        #expect(opacities == [1, 1, 0.5, 0.5])
    }

    @Test func aPushSlidesOneSceneInAndTheOtherOut() {
        let group = SceneGroup(size: Size(1000, 500)) {
            scene(4)
            scene(6).transition(.push(from: .trailing), over: 1, .linear)
        }
        // Halfway, the scene going out is half off to the left, the one coming in half on from the right.
        let centers = boxes(group.scene, at: 3.5).map(\.center)
        #expect(centers == [Point(0, 250), Point(-400, 100), Point(1000, 250), Point(600, 100)])
    }

    @Test func anElementBiggerThanItsSceneDoesntMoveTheScenesPoints() {
        let group = SceneGroup(size: Size(1000, 500)) {
            Scene(size: Size(1000, 500), length: 1) {
                Box(size: Size(3000, 3000))
                Box(size: Size(10, 10)).at(Point(100, 100))
            }
        }
        #expect(boxes(group.scene, at: 0.5).last?.center == Point(100, 100))
    }

    @Test func aRemovalGoesToTheLookItsTransitionWouldComeInFrom() {
        // Coming in from the right while the other goes out to the left is a push.
        #expect(
            Transition.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading))
                == .push(from: .trailing))
    }

    @Test func aSceneKeepsItsOwnPointsAndASmallerOneSitsInTheMiddle() {
        let group = SceneGroup(size: Size(1000, 500)) {
            scene(1)
            scene(1, size: Size(100, 100), at: Point(0, 0))
        }
        #expect(boxes(group.scene, at: 0.5).map(\.center) == [Point(500, 250), Point(100, 100)])
        #expect(boxes(group.scene, at: 1.5).map(\.center) == [Point(500, 250), Point(450, 200)])
    }
}

struct ColorTests {
    @Test func sRGBRoundTripsThroughDisplayP3() {
        let blue = Color(sRGB: 0x2864e8)
        let back = blue.sRGB
        #expect(abs(back.red - 0x28 / 255.0) < 0.0005)
        #expect(abs(back.green - 0x64 / 255.0) < 0.0005)
        #expect(abs(back.blue - 0xe8 / 255.0) < 0.0005)
    }

    @Test func vividP3ColoursFallOutsideSRGB() {
        #expect(Color(displayP3: 1, 0, 0).sRGB.red > 1)
    }
}

struct SeedTests {
    @Test func aSeedGivesTheSameNumbersEveryTime() {
        func numbers(_ seed: Seed) -> [Double] {
            var random = seed.generator
            return (0..<5).map { _ in Double.random(in: 0...1, using: &random) }
        }
        #expect(numbers(Seed(7)) == numbers(Seed(7)))
        #expect(numbers(Seed(7)) != numbers(Seed(8)))
    }

    @Test func aSeedStartsWithTheSplitMix64Sequence() {
        // SplitMix64's published first output for seed 0, so the numbers are the algorithm's, not merely repeatable.
        var random = Seed(0).generator
        #expect(random.next() == 0xE220_A839_7B1D_CDAF)
    }
}
